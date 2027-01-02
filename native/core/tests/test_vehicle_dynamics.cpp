// SPDX-License-Identifier: GPL-3.0-or-later
// Tests that run the wheel integrator and vehicle sim over time.
#include <doctest/doctest.h>

#include <cmath>

#include "dh/vehicle/surface.hpp"
#include "dh/vehicle/vehicle_sim.hpp"
#include "dh/vehicle/wheel.hpp"

using namespace dh::vehicle;

namespace {

constexpr double kDt = 1.0 / 240.0;

WheelLoad loaded_wheel(double ground_vx) {
    WheelLoad w;
    w.normal_load = 4600.0;
    w.ground = {0.72, 0.8, 1.6, 0.0, 0.0};
    w.ground_vx = ground_vx;
    return w;
}

}  // namespace

TEST_SUITE("wheel spin integrator") {
    const TireParams tire;

    TEST_CASE("free wheel on a moving car converges to rolling speed without oscillating") {
        // Arrange: wheel stopped, ground moving at 5 m/s (slow speed is where explicit integration explodes).
        const WheelLoad w = loaded_wheel(5.0);
        double omega = 0.0;
        WheelResult r;

        // Act
        double previous_error = 1e9;
        bool monotonic = true;
        for (int i = 0; i < 240; ++i) {
            step_wheel_group(tire, &w, 1, omega, 0.0, kDt, &r);
            const double error = std::fabs(omega * w.radius - 5.0);
            monotonic = monotonic && error <= previous_error + 1e-9;
            previous_error = error;
        }

        // Assert
        CHECK(omega * w.radius == doctest::Approx(5.0).epsilon(0.01));
        CHECK(monotonic);
    }

    TEST_CASE("integrator stays stable at a standstill with drive torque") {
        const WheelLoad w = loaded_wheel(0.0);
        double omega = 0.0;
        WheelResult r;

        for (int i = 0; i < 480; ++i) step_wheel_group(tire, &w, 1, omega, 400.0, kDt, &r);

        CHECK(std::isfinite(omega));
        CHECK(omega > 0.0);
        CHECK(r.forces.fx > 0.0);
        CHECK(r.forces.fx <= 0.72 * 4600.0 * 1.001);
    }

    TEST_CASE("enough brake torque locks the wheel at exactly zero") {
        WheelLoad w = loaded_wheel(10.0);
        w.brake_torque = 5000.0;
        double omega = 10.0 / w.radius;
        WheelResult r;

        for (int i = 0; i < 60; ++i) step_wheel_group(tire, &w, 1, omega, 0.0, kDt, &r);

        CHECK(omega == 0.0);
        CHECK(r.forces.fx < 0.0);
    }

    TEST_CASE("brake holds a parked wheel against small torque") {
        WheelLoad w = loaded_wheel(0.0);
        w.brake_torque = 1000.0;
        double omega = 0.0;
        WheelResult r;

        step_wheel_group(tire, &w, 1, omega, 200.0, kDt, &r);

        CHECK(omega == 0.0);
    }

    TEST_CASE("airborne wheel spins up freely under drive torque") {
        WheelLoad w = loaded_wheel(0.0);
        w.normal_load = 0.0;
        double omega = 0.0;
        WheelResult r;

        step_wheel_group(tire, &w, 1, omega, 160.0, kDt, &r);

        CHECK(omega == doctest::Approx(160.0 / w.inertia * kDt));
        CHECK(r.forces.fx == 0.0);
    }

    TEST_CASE("locked axle keeps both wheels at the same speed with uneven grip") {
        WheelLoad wheels[2] = {loaded_wheel(5.0), loaded_wheel(5.0)};
        wheels[1].normal_load = 500.0;  // inside wheel nearly unloaded
        double omega = 5.0 / wheels[0].radius;
        WheelResult results[2];

        step_wheel_group(tire, wheels, 2, omega, 1500.0, kDt, results);

        CHECK(results[0].omega == results[1].omega);
        CHECK(results[0].forces.fx > results[1].forces.fx);
    }
}

TEST_SUITE("vehicle sim") {
    std::array<WheelContact, kWheelCount> resting(double compression, double vx = 0.0) {
        std::array<WheelContact, kWheelCount> contacts{};
        for (auto& c : contacts) {
            c.in_contact = true;
            c.compression = compression;
            c.ground_vx = vx;
        }
        return contacts;
    }

    TEST_CASE("static compression supports the car's weight") {
        // Arrange
        VehicleSim sim;
        const double weight = 1900.0 * 9.81;
        const double compression = weight / 4.0 / sim.params().suspension.spring_rate;

        // Act
        sim.step(1.0 / 120.0, {}, 0.0, resting(compression));

        // Assert
        double total = 0.0;
        for (const auto& w : sim.wheels()) total += w.suspension_force;
        CHECK(total == doctest::Approx(weight).epsilon(0.001));
    }

    TEST_CASE("full throttle from a standstill drives the rear wheels forward") {
        VehicleSim sim;
        DriverInput in;
        in.throttle = 1.0;

        for (int i = 0; i < 30; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));

        CHECK(sim.wheels()[kRearLeft].fx > 1000.0);
        CHECK(sim.wheels()[kRearRight].fx > 1000.0);
        CHECK(sim.wheels()[kFrontLeft].fx == doctest::Approx(0.0).epsilon(1e-6));
        CHECK(sim.telemetry().gear == 1);
    }

    TEST_CASE("handbrake locks only the rear wheels") {
        VehicleSim sim;
        DriverInput in;
        in.handbrake = true;
        auto contacts = resting(0.1, 15.0);

        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, in, 15.0, contacts);

        CHECK(sim.wheels()[kRearLeft].omega == 0.0);
        CHECK(sim.wheels()[kFrontLeft].omega > 30.0);
    }

    TEST_CASE("airborne car produces no tire or suspension force") {
        VehicleSim sim;
        DriverInput in;
        in.throttle = 1.0;

        sim.step(1.0 / 120.0, in, 10.0, {});

        for (const auto& w : sim.wheels()) {
            CHECK(w.suspension_force == 0.0);
            CHECK(w.fx == 0.0);
            CHECK(w.fy == 0.0);
        }
    }

    TEST_CASE("steering input turns the front wheels only") {
        VehicleSim sim;
        DriverInput in;
        in.steer = 1.0;

        for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));

        CHECK(sim.wheels()[kFrontLeft].steer_angle > 0.3);
        CHECK(sim.wheels()[kFrontRight].steer_angle > sim.wheels()[kFrontLeft].steer_angle);
        CHECK(sim.wheels()[kRearLeft].steer_angle == 0.0);
    }

    TEST_CASE("slowing wheels under full throttle downshift despite the converter holding revs") {
        // Arrange: get to top gear at speed (e.g. chasing the truck).
        VehicleSim sim;
        DriverInput cruise;
        cruise.throttle = 0.3;
        for (int i = 0; i < 1200; ++i) sim.step(1.0 / 120.0, cruise, 30.0, resting(0.1, 30.0));
        REQUIRE(sim.telemetry().gear == 3);

        // Act: wheels now roll slowly relative to the ground (climbing onto
        // the moving trailer) with the throttle floored.
        DriverInput floored;
        floored.throttle = 1.0;
        for (int i = 0; i < 240; ++i) sim.step(1.0 / 120.0, floored, 1.0, resting(0.1, 1.0));

        // Assert
        CHECK(sim.telemetry().gear == 1);
    }

    TEST_CASE("parked car creeping sideways builds a static force that opposes the creep") {
        // Arrange: a stopped car whose contact patches drift slowly sideways
        // (e.g. riding a trailer through a corner).
        VehicleSim sim;
        auto contacts = resting(0.1);
        for (auto& c : contacts) c.ground_vy = 0.05;

        // Act: 0.2 s of creep (1 cm of patch deflection).
        for (int i = 0; i < 24; ++i) sim.step(1.0 / 120.0, {}, 0.0, contacts);

        // Assert: well above what the slip-only model gives at 5 cm/s, and opposing.
        const double load = sim.wheels()[kRearLeft].suspension_force;
        CHECK(sim.wheels()[kRearLeft].fy < -0.1 * load);
    }

    TEST_CASE("static lateral friction never exceeds the friction limit") {
        // Arrange
        VehicleSim sim;
        auto contacts = resting(0.1);
        for (auto& c : contacts) c.ground_vy = 0.2;

        // Act: creep long enough to saturate the bristle spring.
        for (int i = 0; i < 600; ++i) sim.step(1.0 / 120.0, {}, 0.0, contacts);

        // Assert
        const auto& w = sim.wheels()[kRearLeft];
        CHECK(std::fabs(w.fy) <= contacts[0].ground.mu * w.ground_load * 1.01);
    }

    TEST_CASE("a held wheel doesn't creep lengthwise, a rolling one is free") {
        const auto held_with = [&](bool handbrake) {
            VehicleSim sim;
            DriverInput in;
            in.handbrake = handbrake;
            in.gear = 0;
            for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 0.01, resting(0.1, 0.01));
            return sim.wheels()[kRearLeft].fx;
        };

        CHECK(held_with(true) < -1000.0);
        CHECK(std::fabs(held_with(false)) < 200.0);
    }

    TEST_CASE("held both ways at once a tire still has only so much grip") {
        VehicleSim sim;
        DriverInput in;
        in.handbrake = true;
        in.gear = 0;
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));
        auto pulled = resting(0.1, 0.2);
        for (auto& c : pulled) c.ground_vy = 0.2;

        for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 0.2, pulled);

        const WheelOutput& w = sim.wheels()[kRearLeft];
        CHECK(std::hypot(w.fx, w.fy) <= pulled[0].ground.mu * w.ground_load * 1.01);
        CHECK(std::fabs(w.fy) > 500.0);
    }

    TEST_CASE("spinning wheels don't hold a car on a side slope") {
        const auto hold = [&](double throttle) {
            VehicleSim sim;
            DriverInput in;
            in.throttle = throttle;
            in.help = false;
            in.gear = throttle > 0.0 ? 1 : 0;
            auto contacts = resting(0.1);
            for (auto& c : contacts) {
                c.ground_vy = 0.02;
                c.ground = surface_grip(static_cast<int>(Surface::PackedSnow));
            }
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 0.0, contacts);
            return std::fabs(sim.wheels()[kRearRight].fy);
        };

        CHECK(hold(1.0) < 0.2 * hold(0.0));
    }

    TEST_CASE("side force builds over the distance rolled, not at once") {
        // Arrange: rolling straight at 15 m/s, then the patch starts sliding sideways.
        VehicleSim sim;
        auto contacts = resting(0.1, 15.0);
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
        for (auto& c : contacts) c.ground_vy = 1.0;

        // Act
        sim.step(1.0 / 120.0, {}, 15.0, contacts);
        const double first = std::fabs(sim.wheels()[kFrontLeft].fy);
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
        const double settled = std::fabs(sim.wheels()[kFrontLeft].fy);

        // Assert: one tick is 12.5 cm of travel, a quarter of the relaxation length.
        CHECK(first > 0.05 * settled);
        CHECK(first < 0.5 * settled);
    }

    TEST_CASE("roll centres move weight between the tires without touching the springs") {
        // Arrange: sliding to the right, so the ground pushes the car left.
        VehicleParams linked;
        linked.front_roll_center = linked.rear_roll_center = 0.3;
        VehicleSim sim(linked);
        auto contacts = resting(0.1, 15.0);
        for (auto& c : contacts) c.ground_vy = 1.0;

        // Act
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);

        // Assert
        const auto& w = sim.wheels();
        CHECK(w[kFrontLeft].suspension_force == doctest::Approx(w[kFrontRight].suspension_force));
        const bool pushed_left = w[kFrontLeft].fy > 0.0;
        const std::size_t outside = pushed_left ? kFrontRight : kFrontLeft;
        const std::size_t inside = pushed_left ? kFrontLeft : kFrontRight;
        CHECK(w[outside].ground_load > w[inside].ground_load + 200.0);
        CHECK(w[outside].ground_load + w[inside].ground_load ==
              doctest::Approx(w[outside].suspension_force + w[inside].suspension_force));
    }

    // A car sliding to the right, its left side `lifted` off its springs.
    WheelOutput outside_rear(VehicleSim& sim, double inside, bool inside_down) {
        std::array<WheelContact, kWheelCount> contacts = resting(0.18, 15.0);
        for (const std::size_t i : {std::size_t{kFrontLeft}, std::size_t{kRearLeft}}) {
            contacts[i].in_contact = inside_down;
            contacts[i].compression = inside;
        }
        for (WheelContact& c : contacts) c.ground_vy = -6.0;
        for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
        return sim.wheels()[kRearRight];
    }

    TEST_CASE("side force is held up at the links only as far as they shift the weight") {
        VehicleParams params;
        params.rear_roll_center = 0.3;
        VehicleSim flat(params), nearly_up(params), up(params);

        CHECK(outside_rear(flat, 0.18, true).side_force_height == doctest::Approx(0.3));
        const double partly = outside_rear(nearly_up, 0.01, true).side_force_height;
        CHECK(partly > 0.0);
        CHECK(partly < 0.2);
        CHECK(outside_rear(up, 0.0, false).side_force_height < 1e-3);
    }

    TEST_CASE("the anti-roll bar still pushes the outside wheel when the inside one lifts") {
        VehicleParams params;
        params.rear_roll_center = params.front_roll_center = 0.0;
        VehicleParams barless = params;
        barless.front_anti_roll = barless.rear_anti_roll = 0.0;
        VehicleSim touching(params), up(params), without(barless);

        const double just_touching = outside_rear(touching, 0.001, true).suspension_force;
        const double lifted = outside_rear(up, 0.0, false).suspension_force;

        CHECK(lifted == doctest::Approx(just_touching).epsilon(0.02));
        CHECK(lifted > outside_rear(without, 0.0, false).suspension_force + 500.0);
    }

    TEST_CASE("a live axle's shaft leans the body right and lightens the right rear wheel") {
        DriverInput floored;
        floored.throttle = 1.0;
        floored.help = false;
        VehicleParams front_driven;
        front_driven.front_drive = 1.0;
        VehicleSim rear(VehicleParams{}), front(front_driven);

        for (int i = 0; i < 60; ++i) {
            rear.step(1.0 / 120.0, floored, 0.0, resting(0.1));
            front.step(1.0 / 120.0, floored, 0.0, resting(0.1));
        }

        const double twist = rear.telemetry().shaft_twist;
        CHECK(twist > 500.0);
        CHECK(rear.wheels()[kRearLeft].ground_load - rear.wheels()[kRearRight].ground_load ==
              doctest::Approx(2.0 * twist / rear.params().track_width));
        CHECK(front.telemetry().shaft_twist == 0.0);
    }

    TEST_CASE("static lateral friction is inactive when rolling at speed") {
        // Arrange: identical cars, one with the static model disabled.
        VehicleParams off;
        off.static_stiffness = 0.0;
        VehicleSim with_static;
        VehicleSim without_static(off);
        auto contacts = resting(0.1, 15.0);
        for (auto& c : contacts) c.ground_vy = 0.3;

        // Act
        for (int i = 0; i < 120; ++i) {
            with_static.step(1.0 / 120.0, {}, 15.0, contacts);
            without_static.step(1.0 / 120.0, {}, 15.0, contacts);
        }

        // Assert
        CHECK(with_static.wheels()[kFrontLeft].fy == doctest::Approx(without_static.wheels()[kFrontLeft].fy));
    }

    TEST_CASE("a dead engine produces no drive torque") {
        // Arrange
        VehicleSim sim;
        HandlingModifiers dead;
        dead.engine_power = 0.0;
        sim.set_modifiers(dead);
        DriverInput floored;
        floored.throttle = 1.0;

        // Act
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, floored, 0.0, resting(0.1));

        // Assert
        CHECK(sim.telemetry().drive_torque == 0.0);
    }

    TEST_CASE("a bent wheel points its own way, the others stay in line") {
        // Arrange
        VehicleSim sim;
        HandlingModifiers bent;
        bent.toe = {-0.07, 0.0, 0.0, 0.03};
        sim.set_modifiers(bent);

        // Act
        for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, {}, 5.0, resting(0.1, 5.0));

        // Assert
        CHECK(sim.wheels()[kFrontLeft].steer_angle == doctest::Approx(-0.07).epsilon(0.02));
        CHECK(std::fabs(sim.wheels()[kFrontRight].steer_angle) < 0.002);
        CHECK(std::fabs(sim.wheels()[kRearLeft].steer_angle) < 0.002);
        CHECK(sim.wheels()[kRearRight].steer_angle == doctest::Approx(0.03).epsilon(0.02));
    }

    TEST_CASE("a flat tire carries less, drags more and turns lazily") {
        const auto front_left = [&](double flat, double sideways) {
            VehicleSim sim;
            HandlingModifiers down;
            down.flat[kFrontLeft] = flat;
            sim.set_modifiers(down);
            auto contacts = resting(0.12, 15.0);
            for (auto& c : contacts) c.ground_vy = sideways;
            DriverInput coasting;
            coasting.gear = 0;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, coasting, 15.0, contacts);
            return sim.wheels()[kFrontLeft];
        };

        CHECK(front_left(1.0, 0.0).ground_load < 0.9 * front_left(0.0, 0.0).ground_load);
        CHECK(front_left(1.0, 0.0).fx < front_left(0.0, 0.0).fx - 0.02 * front_left(1.0, 0.0).ground_load);
        CHECK(std::fabs(front_left(1.0, 0.4).fy) < 0.6 * std::fabs(front_left(0.0, 0.4).fy));
    }

    TEST_CASE("bodywork that rubs on a wheel slows the car") {
        const auto drag = [&](double rub) {
            VehicleSim sim;
            HandlingModifiers bent;
            bent.rub[kFrontRight] = rub;
            sim.set_modifiers(bent);
            DriverInput coasting;
            coasting.gear = 0;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, coasting, 15.0, resting(0.12, 15.0));
            return -sim.wheels()[kFrontRight].fx;
        };

        CHECK(drag(250.0) - drag(0.0) == doctest::Approx(250.0 / VehicleParams{}.wheel_radius).epsilon(0.05));
    }

    TEST_CASE("drive torque rises evenly with the pedal from a standstill") {
        const auto torque_at = [&](double pedal) {
            VehicleSim sim;
            DriverInput in;
            in.throttle = pedal;
            sim.step(1.0 / 120.0, in, 0.0, resting(0.1));
            return sim.telemetry().drive_torque;
        };

        const double full = torque_at(1.0);

        CHECK(torque_at(0.25) == doctest::Approx(0.25 * full).epsilon(0.02));
        CHECK(torque_at(0.5) == doctest::Approx(0.5 * full).epsilon(0.02));
        CHECK(torque_at(0.75) == doctest::Approx(0.75 * full).epsilon(0.02));
    }

    TEST_CASE("the wheelspin limit keeps the drive wheels near road speed") {
        const auto spin_with = [&](double limit) {
            VehicleParams p;
            p.wheelspin_limit = limit;
            VehicleSim sim(p);
            DriverInput in;
            in.throttle = 1.0;
            auto contacts = resting(0.05, 8.0);  // light on its springs
            for (auto& c : contacts) c.ground = surface_grip(static_cast<int>(Surface::Mud));
            for (int i = 0; i < 240; ++i) sim.step(1.0 / 120.0, in, 8.0, contacts);
            // The two together: the shaft lightens the right one, which spins more.
            const double both = 0.5 * (sim.wheels()[kRearLeft].omega + sim.wheels()[kRearRight].omega);
            return both * p.wheel_radius - 8.0;
        };

        CHECK(spin_with(0.0) > 8.0);
        CHECK(spin_with(0.2) > 0.5);  // it can still break loose
        CHECK(spin_with(0.2) < 4.7);
    }

    TEST_CASE("steering into a skid gets the extra lock, steering out of it doesn't") {
        // Regression: the slide was read with its sign swapped, so only the
        // wrong way round got the lock.
        const auto wheels_at = [&](double steer, double vy) {
            VehicleSim sim;
            DriverInput in;
            in.steer = steer;
            auto contacts = resting(0.1, 15.0);
            for (auto& c : contacts) c.ground_vy = vy;  // + to the left
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 15.0, contacts);
            return std::fabs(sim.wheels()[kFrontLeft].steer_angle);
        };

        CHECK(wheels_at(1.0, -8.0) > 1.5 * wheels_at(-1.0, -8.0));
        CHECK(wheels_at(-1.0, 8.0) > 1.5 * wheels_at(1.0, 8.0));
    }

    TEST_CASE("the side of a rut turns the front wheels down into it, but only so far") {
        const auto led = [&](double falls_right) {
            VehicleSim sim;
            auto contacts = resting(0.1, 12.0);
            for (auto& c : contacts) c.falls_right = falls_right;
            for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 12.0, contacts);
            return sim.wheels()[kFrontRight].steer_angle;
        };

        CHECK(led(0.1) > 0.005);
        CHECK(led(-0.1) == doctest::Approx(-led(0.1)));
        CHECK(led(3.0) == doctest::Approx(VehicleParams{}.rut_tug_most).epsilon(0.02));
    }

    TEST_CASE("a tire knows when it's past its best") {
        const auto slide_at = [&](double vy) {
            VehicleSim sim;
            auto contacts = resting(0.1, 15.0);
            for (auto& c : contacts) c.ground_vy = vy;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
            return sim.wheels()[kRearLeft].slide;
        };

        CHECK(slide_at(0.0) < 0.1);
        CHECK(slide_at(1.0) < 1.0);
        CHECK(slide_at(8.0) > 1.5);
    }

    TEST_CASE("torque goes to the axles that are driven") {
        const auto pull = [&](double front_drive) {
            VehicleParams p;
            p.front_drive = front_drive;
            VehicleSim sim(p);
            DriverInput in;
            in.throttle = 1.0;
            for (int i = 0; i < 30; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));
            const auto& w = sim.wheels();
            return std::array<double, 2>{0.5 * (w[kFrontLeft].fx + w[kFrontRight].fx), 0.5 * (w[kRearLeft].fx + w[kRearRight].fx)};
        };

        CHECK(pull(1.0)[0] > 1000.0);
        CHECK(std::fabs(pull(1.0)[1]) < 1.0);
        CHECK(pull(0.5)[0] == doctest::Approx(pull(0.5)[1]).epsilon(0.01));
    }

    TEST_CASE("a bashed corner's spring pushes less") {
        VehicleSim sim;
        HandlingModifiers mods;
        mods.structure[kFrontLeft] = 0.5;
        sim.set_modifiers(mods);

        sim.step(1.0 / 120.0, {}, 0.0, resting(0.1));

        CHECK(sim.wheels()[kFrontLeft].suspension_force ==
              doctest::Approx(0.5 * sim.wheels()[kFrontRight].suspension_force));
    }

    TEST_CASE("a snapped spring lets its corner down onto the stop") {
        VehicleSim sim;
        HandlingModifiers mods;
        mods.standing = 0.15;
        mods.structure[kFrontLeft] = mods.structure[kFrontRight] = 0.4;
        mods.broken[kFrontLeft] = true;
        sim.set_modifiers(mods);
        // At its old height it holds up next to nothing...
        sim.step(1.0 / 120.0, {}, 0.0, resting(0.15));
        CHECK(sim.wheels()[kFrontLeft].suspension_force < 0.35 * sim.wheels()[kFrontRight].suspension_force);
        // ...but the stop still catches it.
        sim.step(1.0 / 120.0, {}, 0.0, resting(0.28));
        CHECK(sim.wheels()[kFrontLeft].suspension_force > 10000.0);
    }

    TEST_CASE("the body twists under a crosswise load, more once it's bashed") {
        const auto twisted = [&](double body) {
            VehicleSim sim{VehicleParams{}};
            HandlingModifiers bashed;
            bashed.body = body;
            sim.set_modifiers(bashed);
            auto contacts = resting(0.12, 0.0);
            contacts[kFrontLeft].compression += 0.04;  // a bump under one front wheel
            contacts[kRearRight].compression += 0.04;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, {}, 0.0, contacts);
            return sim.body_twist() * 180.0 / 3.14159;
        };
        const double sound = twisted(1.0);
        const double wreck = twisted(0.1);
        CHECK(sound > 0.1);
        CHECK(sound < 1.0);
        CHECK(wreck > 3.0 * sound);
        CHECK(wreck < 8.1);
    }

    TEST_CASE("leaning past normal costs grip and rolls harder") {
        // The same load on every wheel, so that only the lean differs.
        const auto side_grip = [&](double lean_rad, double& drag) {
            VehicleParams p;
            p.front_anti_roll = p.rear_anti_roll = 0.0;
            p.suspension.spring_rate = 0.0;
            p.suspension.bump_stop_rate = 0.0;
            p.suspension.bump_damping = 5000.0;  // stands in for the springs
            VehicleSim sim(p);
            auto contacts = resting(0.1, 15.0);
            for (std::size_t i = 0; i < contacts.size(); ++i) {
                contacts[i].compression += (i % 2 == 0 ? -0.5 : 0.5) * lean_rad * p.track_width;
                contacts[i].compression_velocity = 1.0;
                contacts[i].ground_vy = 5.0;
            }
            for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
            const double side = -sim.wheels()[kFrontLeft].fy;
            for (auto& c : contacts) c.ground_vy = 0.0;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, {}, 15.0, contacts);
            drag = -sim.wheels()[kFrontLeft].fx;
            return side;
        };
        double level_drag = 0.0, normal_drag = 0.0, tipped_drag = 0.0;
        const double level = side_grip(0.0, level_drag);
        const double normal = side_grip(0.05, normal_drag);
        const double tipped = side_grip(0.12, tipped_drag);

        CHECK(normal == doctest::Approx(level).epsilon(0.001));
        CHECK(tipped < 0.93 * level);
        CHECK(tipped > 0.6 * level);
        CHECK(tipped_drag > 1.3 * level_drag);
    }

    TEST_CASE("springs follow the weight on their axle") {
        VehicleParams p;
        p.front_weight = 0.6;
        VehicleSim sim(p);

        sim.step(1.0 / 120.0, {}, 0.0, resting(0.1));

        CHECK(sim.wheels()[kFrontLeft].suspension_force ==
              doctest::Approx(1.5 * sim.wheels()[kRearLeft].suspension_force));
    }

    TEST_CASE("side force bends the front wheels out of the turn") {
        const auto wheel_angle = [&](double give) {
            VehicleParams p;
            p.front_give = give;
            VehicleSim sim(p);
            DriverInput in;
            in.steer = 0.3;
            auto contacts = resting(0.1, 15.0);
            for (auto& c : contacts) c.ground_vy = 1.0;  // turning right, sliding left: pushed right
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 15.0, contacts);
            return sim.wheels()[kFrontLeft].steer_angle;
        };

        CHECK(wheel_angle(0.03) < wheel_angle(0.0) - 0.005);
    }

    TEST_CASE("a helped driver keeps the brakes from locking, one on their own doesn't") {
        const auto rolling = [&](bool help) {
            VehicleSim sim;
            DriverInput in;
            in.brake = 1.0;
            in.help = help;
            auto contacts = resting(0.05, 15.0);  // light: the brakes are far too strong
            double omega = 0.0;
            for (int i = 0; i < 240; ++i) {
                sim.step(1.0 / 120.0, in, 15.0, contacts);
                omega += i >= 120 ? sim.wheels()[kFrontLeft].omega / 120.0 : 0.0;
            }
            return omega * sim.params().wheel_radius / 15.0;
        };

        CHECK(rolling(false) == doctest::Approx(0.0));
        CHECK(rolling(true) > 0.5);
    }

    TEST_CASE("locked wheels push up a wedge on gravel, but no tire is an anchor in mud or snow") {
        const auto locked = [&](Surface surface, Tires tires) {  // share of the load
            VehicleSim sim;
            DriverInput in;
            in.brake = 1.0;
            in.help = false;
            auto contacts = resting(0.05, 10.0);
            for (auto& c : contacts) {
                c.ground = surface_grip(static_cast<int>(surface), tires);
            }
            for (int i = 0; i < 240; ++i) {
                sim.step(1.0 / 120.0, in, 10.0, contacts);
            }
            return -sim.wheels()[kFrontLeft].fx / sim.wheels()[kFrontLeft].ground_load;
        };
        const auto grips = [](Surface surface, Tires tires) { return surface_grip(static_cast<int>(surface), tires).mu; };

        CHECK(locked(Surface::LooseDirt, Tires::AllTerrain) > 1.1 * grips(Surface::LooseDirt, Tires::AllTerrain));
        CHECK(locked(Surface::Asphalt, Tires::AllTerrain) < grips(Surface::Asphalt, Tires::AllTerrain));
        for (const Surface surface : {Surface::Mud, Surface::LooseSnow}) {
            for (const Tires tires : {Tires::AllTerrain, Tires::Mud, Tires::Snow}) {
                CHECK(locked(surface, tires) < 1.3 * grips(surface, tires));
            }
        }
    }

    TEST_CASE("engine braking fades out as the throttle opens") {
        const auto torque_at = [&](double pedal) {
            VehicleSim sim;
            DriverInput in;
            for (int i = 0; i < 240; ++i) sim.step(1.0 / 120.0, in, 12.0, resting(0.1, 12.0));
            in.throttle = pedal;
            sim.step(1.0 / 120.0, in, 12.0, resting(0.1, 12.0));
            return sim.telemetry().drive_torque;
        };

        CHECK(torque_at(0.0) < 0.0);
        CHECK(torque_at(0.05) > torque_at(0.0));
        CHECK(torque_at(0.16) > 0.0);
    }

    TEST_CASE("engine braking stops the wheels of a light car in a low gear, whichever way they turn") {
        for (const double speed : {3.0, -3.0}) {
            VehicleParams params;
            params.wheel_inertia = 0.3;
            params.gearbox.forward_ratios = {5.0, 1.0};
            VehicleSim sim(params);
            const DriverInput nothing;
            std::array<WheelContact, kWheelCount> rolling{};
            for (WheelContact& c : rolling) {
                c.in_contact = true;
                c.compression = 0.1;
                c.ground = {0.72, 0.8, 1.6, 0.0, 0.0};
                c.ground_vx = speed;
            }
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, nothing, speed, rolling);
            // Now off the ground, with nothing but the engine to slow them.
            for (WheelContact& c : rolling) c.in_contact = false;
            for (int i = 0; i < 240; ++i) sim.step(1.0 / 120.0, nothing, 0.0, rolling);
            CHECK(std::fabs(sim.telemetry().engine_rpm) < 1000.0);
        }
    }

    TEST_CASE("unpowered vehicle produces no drive torque") {
        VehicleParams params;
        params.powered = false;
        VehicleSim sim(params);
        DriverInput in;
        in.throttle = 1.0;

        for (int i = 0; i < 30; ++i) sim.step(1.0 / 120.0, in, 0.0, resting(0.1));

        CHECK(sim.telemetry().drive_torque == 0.0);
        CHECK(sim.wheels()[kRearLeft].omega == 0.0);
    }

    TEST_CASE("in Drive with the feet off the pedals a car creeps, up to walking pace") {
        const auto push_at = [&](double speed, const DriverInput& in, double engine) {
            VehicleSim sim;
            HandlingModifiers mods;
            mods.engine_power = engine;
            sim.set_modifiers(mods);
            for (int i = 0; i < 25; ++i) sim.step(1.0 / 120.0, in, speed, resting(0.1, speed));
            return sim.telemetry().drive_torque;
        };
        DriverInput braked, pulled;
        braked.brake = 0.5;
        pulled.handbrake = true;

        CHECK(push_at(0.0, {}, 1.0) > 200.0);
        CHECK(push_at(2.5, {}, 1.0) <= 0.0);
        CHECK(push_at(0.0, braked, 1.0) == 0.0);
        CHECK(push_at(0.0, pulled, 1.0) == 0.0);
        CHECK(push_at(0.0, {}, 0.0) == 0.0);
    }

    TEST_CASE("brakes fade with one hard stop after another, and come back") {
        VehicleSim sim;
        DriverInput in;
        in.brake = 1.0;
        const auto hold = [&](double brake, double seconds) {
            in.brake = brake;
            for (int i = 0; i < static_cast<int>(seconds * 120.0); ++i) sim.step(1.0 / 120.0, in, 25.0, resting(0.1, 25.0));
            return sim.telemetry().brake_heat[0];
        };

        const double once = hold(1.0, 2.0);
        const double often = hold(1.0, 40.0);
        const double rested = hold(0.0, 60.0);

        CHECK(once < 300.0);
        CHECK(often > 400.0);
        CHECK(rested < 0.6 * often);
    }

    TEST_CASE("a limited-slip axle holds its wheels together up to a point") {
        const auto spread = [&](Differential kind) {
            VehicleParams p;
            p.differential = kind;
            VehicleSim sim(p);
            DriverInput in;
            in.throttle = 1.0;
            in.help = false;
            auto contacts = resting(0.12, 3.0);
            contacts[kRearRight].ground = surface_grip(static_cast<int>(Surface::Ice));
            for (int i = 0; i < 240; ++i) sim.step(1.0 / 120.0, in, 3.0, contacts);
            return std::pair{sim.wheels()[kRearRight].omega - sim.wheels()[kRearLeft].omega, sim.wheels()[kRearLeft].fx};
        };
        const auto open = spread(Differential::Open), clutched = spread(Differential::LimitedSlip), welded = spread(Differential::Locked);

        CHECK(open.first > 20.0);
        CHECK(clutched.first > 1.0);
        CHECK(clutched.second > open.second + 500.0);
        CHECK(welded.first == 0.0);
    }

    TEST_CASE("the engine holds back wheels that spin once the converter has caught up") {
        const auto spun_up = [&](double inertia) {
            VehicleParams p;
            p.engine.inertia = inertia;
            VehicleSim sim(p);
            DriverInput in;
            in.throttle = 1.0;
            in.help = false;
            auto contacts = resting(0.12, 5.0);
            for (auto& c : contacts) c.ground = surface_grip(static_cast<int>(Surface::Ice));
            for (int i = 0; i < 20; ++i) sim.step(1.0 / 120.0, in, 5.0, contacts);
            return sim.wheels()[kRearRight].omega;
        };

        CHECK(spun_up(0.25) < 0.9 * spun_up(0.0));
    }

    TEST_CASE("the handbrake takes a moment to pull") {
        VehicleSim sim;
        DriverInput in;
        in.handbrake = true;
        for (int i = 0; i < 60; ++i) sim.step(1.0 / 120.0, {}, 15.0, resting(0.12, 15.0));

        sim.step(1.0 / 120.0, in, 15.0, resting(0.12, 15.0));

        CHECK(sim.wheels()[kRearLeft].omega > 0.9 * sim.wheels()[kFrontLeft].omega);
    }

    TEST_CASE("driving help lets back tires that slide sideways spin as fast again") {
        // m/s the back tires outrun the road, floored on ice, as they slide sideways at `side` m/s.
        const auto spin = [&](double side, double front_drive) {
            VehicleParams p;
            p.wheelspin_limit = 0.2;
            p.front_drive = front_drive;
            VehicleSim sim(p);
            DriverInput in;
            in.throttle = 1.0;
            auto contacts = resting(0.12, 12.0);
            for (auto& c : contacts) c.ground = surface_grip(static_cast<int>(Surface::Ice));
            contacts[kRearLeft].ground_vy = contacts[kRearRight].ground_vy = side;
            for (int i = 0; i < 360; ++i) sim.step(1.0 / 120.0, in, 12.0, contacts);
            const std::size_t driven = front_drive > 0.5 ? kFrontLeft : kRearLeft;
            return sim.wheels()[driven].omega * p.wheel_radius - 12.0;
        };

        const double straight = spin(0.0, 0.0), sliding = spin(6.0, 0.0);

        CHECK(straight < 6.0);
        CHECK(sliding > straight + 4.0);
        CHECK(sliding < straight + 8.0);
        // Front wheels that pull are steered with: theirs get no more.
        CHECK(spin(6.0, 1.0) == doctest::Approx(spin(0.0, 1.0)).epsilon(0.05));
    }

    TEST_CASE("the handbrake stops the back wheels without stopping the engine first") {
        // Ticks for them to lock in first gear at 25 m/s, well above the converter's stall speed.
        const auto ticks_to_lock = [&](double inertia) {
            VehicleParams p;
            p.engine.inertia = inertia;
            VehicleSim sim(p);
            DriverInput in;
            in.gear = 1;
            for (int i = 0; i < 120; ++i) sim.step(1.0 / 120.0, in, 25.0, resting(0.12, 25.0));
            in.handbrake = true;
            for (int i = 1; i <= 120; ++i) {
                sim.step(1.0 / 120.0, in, 25.0, resting(0.12, 25.0));
                if (sim.wheels()[kRearLeft].omega == 0.0) return i;
            }
            return 1000;
        };

        const int light = ticks_to_lock(0.0), heavy = ticks_to_lock(1.0);

        CHECK(light < 40);
        // While it's being pulled the engine still hangs on: 0.05 s more, not 0.3.
        CHECK(heavy <= light + 8);
    }

    TEST_CASE("drag grows with the square of speed") {
        VehicleSim sim;

        CHECK(sim.drag_force(20.0) == doctest::Approx(4.0 * sim.drag_force(10.0)));
    }

    TEST_CASE("non-positive time step leaves state unchanged") {
        VehicleSim sim;
        DriverInput in;
        in.throttle = 1.0;

        sim.step(0.0, in, 0.0, resting(0.1));

        CHECK(sim.wheels()[kRearLeft].omega == 0.0);
    }
}
