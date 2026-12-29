// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <utility>
#include <limits>

#include "dh/vehicle/drivetrain.hpp"
#include "dh/vehicle/steering.hpp"
#include "dh/vehicle/surface.hpp"
#include "dh/vehicle/suspension.hpp"
#include "dh/vehicle/tire.hpp"

using namespace dh::vehicle;

TEST_SUITE("tire") {
    const TireParams tire;
    constexpr double kLoad = 4600.0;

    SurfaceGrip ground(double mu, double slip_scale) {
        return {mu, 0.8, slip_scale, 0.0, 0.0};
    }

    SurfaceGrip named(Surface s) {
        return surface_grip(static_cast<int>(s));
    }

    // Share of peak grip left with the wheel spinning far past the peak.
    double kept_when_spinning(Surface s) {
        const double load_share = kLoad * named(s).mu;
        return tire_forces(tire, kLoad, named(s), 3.0, 0.0).fx / load_share;
    }

    TEST_CASE("zero slip produces no force") {
        const TireForces f = tire_forces(tire, kLoad, ground(1.0, 1.0), 0.0, 0.0);

        CHECK(f.fx == 0.0);
        CHECK(f.fy == 0.0);
    }

    TEST_CASE("positive slip ratio pushes the car forward") {
        const TireForces f = tire_forces(tire, kLoad, ground(1.0, 1.0), 0.05, 0.0);

        CHECK(f.fx > 0.0);
    }

    TEST_CASE("lateral force opposes the slip angle") {
        const TireForces left = tire_forces(tire, kLoad, ground(1.0, 1.0), 0.0, 0.05);
        const TireForces right = tire_forces(tire, kLoad, ground(1.0, 1.0), 0.0, -0.05);

        CHECK(left.fy < 0.0);
        CHECK(right.fy > 0.0);
    }

    TEST_CASE("force peaks at the peak slip ratio at mu times load") {
        const double peak = tire_forces(tire, kLoad, ground(1.0, 1.0), tire.peak_slip_ratio, 0.0).fx;
        const double beyond = tire_forces(tire, kLoad, ground(1.0, 1.0), tire.peak_slip_ratio * 4.0, 0.0).fx;

        CHECK(peak == doctest::Approx(kLoad).epsilon(0.001));
        CHECK(beyond < peak);
        CHECK(beyond >= 0.8 * kLoad * 0.999);
    }

    TEST_CASE("combined slip never exceeds the friction circle") {
        const TireForces f = tire_forces(tire, kLoad, ground(0.8, 1.0), 0.3, 0.3);

        CHECK(std::hypot(f.fx, f.fy) <= 0.8 * kLoad + 1e-6);
    }

    TEST_CASE("hard braking reduces available lateral grip") {
        const double cornering_only = std::fabs(tire_forces(tire, kLoad, ground(1.0, 1.0), 0.0, 0.1).fy);
        const double while_braking = std::fabs(tire_forces(tire, kLoad, ground(1.0, 1.0), -0.5, 0.1).fy);

        CHECK(while_braking < cornering_only * 0.5);
    }

    TEST_CASE("no load or no friction gives no force") {
        CHECK(tire_forces(tire, 0.0, ground(1.0, 1.0), 0.1, 0.1).fx == 0.0);
        CHECK(tire_forces(tire, kLoad, ground(0.0, 1.0), 0.1, 0.1).fy == 0.0);
    }

    TEST_CASE("extra load gives less than proportional grip") {
        const double nominal = tire_forces(tire, kLoad, ground(1.0, 1.0), tire.peak_slip_ratio, 0.0).fx;
        const double doubled = tire_forces(tire, 2.0 * kLoad, ground(1.0, 1.0), tire.peak_slip_ratio, 0.0).fx;

        CHECK(doubled > nominal);
        CHECK(doubled < 2.0 * nominal);
    }

    TEST_CASE("loose surface slip scale moves the grip peak to larger slip") {
        const double at_tarmac_peak = tire_forces(tire, kLoad, ground(1.0, 1.6), tire.peak_slip_ratio, 0.0).fx;

        CHECK(at_tarmac_peak < kLoad * 0.99);
    }

    TEST_CASE("loose dirt keeps pulling when the wheel spins, pavement lets go") {
        CHECK(kept_when_spinning(Surface::LooseDirt) > 0.93);
        CHECK(kept_when_spinning(Surface::Concrete) < 0.90);
    }

    // Hopkins 2009 (Virginia Tech), figs 4.12-4.13: a P215/60R16 on a road
    // rig, read off the plots. Loads and forces in pounds.
    double cornering_slope(Surface s, double pounds) {
        TireParams t;
        t.model = TireModel::Measured;
        constexpr double kDegree = 3.14159265 / 180.0;
        return -tire_forces(t, pounds * 4.448, named(s), 0.0, kDegree).fy / 4.448;
    }

    TEST_CASE("measured tire turns in as softly on loose ground as the test rig found") {
        CHECK(cornering_slope(Surface::PackedDirt, 1290.0) == doctest::Approx(180.0).epsilon(0.35));
        CHECK(cornering_slope(Surface::LooseDirt, 1260.0) == doctest::Approx(171.0).epsilon(0.35));
        CHECK(cornering_slope(Surface::LooseDirt, 1100.0) < 0.75 * cornering_slope(Surface::Asphalt, 1100.0));
    }

    TEST_CASE("measured tire peaks at the ground's grip and slides at its sliding share") {
        TireParams t;
        t.model = TireModel::Measured;
        const SurfaceGrip g = named(Surface::Asphalt);
        double peak = 0.0;
        for (double slip = 0.0; slip < 1.0; slip += 0.002) {
            peak = std::max(peak, tire_forces(t, kLoad, g, slip, 0.0).fx);
        }
        CHECK(peak == doctest::Approx(g.mu * kLoad).epsilon(0.01));
        CHECK(tire_forces(t, kLoad, g, 5.0, 0.0).fx == doctest::Approx(g.mu * g.sliding * kLoad).epsilon(0.01));
    }

    TEST_CASE("measured tire never exceeds the friction circle and never pushes along the slip") {
        TireParams t;
        t.model = TireModel::Measured;
        const SurfaceGrip g = named(Surface::Asphalt);
        for (double sr = -1.5; sr <= 1.5; sr += 0.1) {
            for (double sa = -1.4; sa <= 1.4; sa += 0.1) {
                const TireForces f = tire_forces(t, kLoad, g, sr, sa);
                CHECK(std::hypot(f.fx, f.fy) <= g.mu * kLoad * 1.0001);
                CHECK(f.fx * sr >= -1e-9);
                CHECK(f.fy * sa <= 1e-9);
            }
        }
    }

    TEST_CASE("sliding sideways through loose dirt plows up more than friction alone") {
        const SurfaceGrip loose = named(Surface::LooseDirt);

        const double broadside = std::fabs(tire_forces(tire, kLoad, loose, 0.0, 1.5).fy);
        const double small_angle = std::fabs(tire_forces(tire, kLoad, loose, 0.0, 0.05).fy);

        CHECK(broadside > loose.mu * kLoad);
        CHECK(small_angle < 0.5 * loose.mu * kLoad);
    }
}

TEST_SUITE("suspension") {
    const SuspensionParams p;

    TEST_CASE("fully extended suspension produces no force") {
        CHECK(suspension_force(p, 0.0, 0.0) == 0.0);
        CHECK(suspension_force(p, -0.1, 1.0) == 0.0);
    }

    TEST_CASE("static compression supports a quarter of the car") {
        const double compression = 4600.0 / p.spring_rate;

        CHECK(suspension_force(p, compression, 0.0) == doctest::Approx(4600.0));
    }

    TEST_CASE("damping resists compression and extension asymmetrically") {
        const double base = suspension_force(p, 0.1, 0.0);
        const double bump = suspension_force(p, 0.1, 0.5) - base;
        const double rebound = base - suspension_force(p, 0.1, -0.5);

        CHECK(bump == doctest::Approx(p.bump_damping * 0.5));
        CHECK(rebound == doctest::Approx(p.rebound_damping * 0.5));
    }

    TEST_CASE("bump stop stiffens past full travel") {
        const double at_travel = suspension_force(p, p.travel, 0.0);
        const double past = suspension_force(p, p.travel + 0.01, 0.0);

        CHECK(past - at_travel > p.spring_rate * 0.01 * 5.0);
    }

    TEST_CASE("fast rebound never pulls the car down") {
        CHECK(suspension_force(p, 0.01, -10.0) == 0.0);
    }

    TEST_CASE("anti-roll bar moves load to the more compressed side") {
        CHECK(anti_roll_transfer(10000.0, 40000.0, 0.15, 0.05) == doctest::Approx(1000.0));
        CHECK(anti_roll_transfer(10000.0, 40000.0, 0.05, 0.15) == doctest::Approx(-1000.0));
    }

    TEST_CASE("anti-roll bar pushes no harder than the lifted wheel's spring lets it") {
        // The bar and the hanging wheel's spring give in line: 10 and 40 kN/m make 8.
        CHECK(anti_roll_transfer(10000.0, 40000.0, 0.2, 0.0) == doctest::Approx(1600.0));
        CHECK(anti_roll_transfer(10000.0, 40000.0, 0.0, 0.2) == doctest::Approx(-1600.0));
        CHECK(anti_roll_transfer(0.0, 40000.0, 0.2, 0.0) == 0.0);
    }

    TEST_CASE("bump stop gives back only part of the push that went in") {
        SuspensionParams undamped = p;
        undamped.bump_damping = undamped.rebound_damping = 0.0;
        const double deep = p.travel + 0.05;
        const double spring = p.spring_rate * deep;

        const double going_in = suspension_force(undamped, deep, 1.0) - spring;
        const double coming_out = suspension_force(undamped, deep, -1.0) - spring;

        CHECK(coming_out == doctest::Approx(p.bump_stop_return * going_in));
    }
}

TEST_SUITE("engine") {
    const EngineParams engine;

    TEST_CASE("torque interpolates between curve points") {
        CHECK(engine_torque(engine, 1950.0) == doctest::Approx(425.0));
    }

    TEST_CASE("torque clamps outside the curve") {
        CHECK(engine_torque(engine, 100.0) == doctest::Approx(300.0));
        CHECK(engine_torque(engine, 9000.0) == doctest::Approx(280.0));
    }

    TEST_CASE("converter multiplies torque at stall and not when coupled") {
        CHECK(converter_multiplier(engine, 0.0) == doctest::Approx(engine.converter_multiplier));
        CHECK(converter_multiplier(engine, engine.stall_rpm * 1.5) == doctest::Approx(1.0));
    }
}

TEST_SUITE("engines of their own") {
    TEST_CASE("the default engine is what its own numbers make") {
        const EngineParams stock;
        EngineParams made;
        set_engine(made, 700.0, 5000.0, {300.0, 400.0, 450.0, 420.0, 340.0, 280.0});
        CHECK(made.stall_rpm == doctest::Approx(stock.stall_rpm));
        for (double rpm = 700.0; rpm <= 5000.0; rpm += 100.0) {
            CHECK(engine_torque(made, rpm) == doctest::Approx(engine_torque(stock, rpm)).epsilon(0.001));
        }
        GearboxParams box;
        match_shift_points(box, 5000.0);
        CHECK(box.upshift_rpm == doctest::Approx(GearboxParams{}.upshift_rpm));
        CHECK(box.downshift_rpm == doctest::Approx(GearboxParams{}.downshift_rpm));
    }

    TEST_CASE("a high-revving engine is shifted later") {
        GearboxParams params;
        match_shift_points(params, 7000.0);
        Gearbox box(params);
        DriverInput floored;
        floored.throttle = 1.0;
        box.update(1.0 / 120.0, floored, 10.0, 5800.0);
        CHECK(box.gear() == 1);
        box.update(1.0 / 120.0, floored, 10.0, 6100.0);
        CHECK(box.gear() == 2);
    }
}

TEST_SUITE("gearbox") {
    constexpr double kDt = 1.0 / 120.0;

    DriverInput pedals(double throttle, double brake) {
        DriverInput in;
        in.throttle = throttle;
        in.brake = brake;
        return in;
    }

    TEST_CASE("upshifts above the shift point at full throttle") {
        Gearbox box;

        box.update(kDt, pedals(1.0, 0.0), 10.0, 4500.0);

        CHECK(box.gear() == 2);
        CHECK(box.shifting());
    }

    TEST_CASE("light throttle upshifts earlier") {
        Gearbox box;

        box.update(kDt, pedals(0.0, 0.0), 10.0, 3000.0);

        CHECK(box.gear() == 2);
    }

    TEST_CASE("downshifts when revs drop") {
        Gearbox box;
        box.update(kDt, pedals(1.0, 0.0), 10.0, 4500.0);
        for (int i = 0; i < 60; ++i) box.update(kDt, pedals(1.0, 0.0), 10.0, 3000.0);

        box.update(kDt, pedals(1.0, 0.0), 5.0, 1200.0);

        CHECK(box.gear() == 1);
    }

    TEST_CASE("the automatic doesn't hunt between two gears, whatever the speed") {
        // Regression: at light throttle it shifted up at 2400 rpm, landed under
        // the downshift point, and went straight back.
        for (double road = 200.0; road < 4000.0; road += 50.0) {  // rpm in top
            for (const double throttle : {0.0, 0.3, 0.6, 1.0}) {
                Gearbox box;
                int changes = 0;
                int last = 1;
                for (int i = 0; i < 1200; ++i) {
                    const double rpm = road * box.overall_ratio() / GearboxParams{}.final_drive;
                    box.update(kDt, pedals(throttle, 0.0), 10.0, rpm);
                    if (i > 300 && box.gear() != last) ++changes;
                    last = box.gear();
                }
                CHECK(changes == 0);
            }
        }
    }

    TEST_CASE("floored at low revs, it kicks down a gear") {
        Gearbox box;
        box.update(kDt, pedals(0.0, 0.0), 6.0, 1200.0);
        for (int i = 0; i < 60; ++i) box.update(kDt, pedals(0.2, 0.0), 6.0, 800.0);
        REQUIRE(box.gear() == 2);

        box.update(kDt, pedals(1.0, 0.0), 6.0, 1300.0);

        CHECK(box.gear() == 1);
    }

    TEST_CASE("floored at 40 mph it stays in second") {
        // Chrysler's 1966-77 manual: into first only below 27 to 32 mph.
        Gearbox box;
        box.update(kDt, pedals(0.0, 0.0), 6.0, 1200.0);
        for (int i = 0; i < 60; ++i) box.update(kDt, pedals(0.3, 0.0), 17.0, 1700.0);
        REQUIRE(box.gear() == 2);

        for (int i = 0; i < 60; ++i) box.update(kDt, pedals(1.0, 0.0), 17.9, 1950.0);

        CHECK(box.gear() == 2);
    }

    TEST_CASE("lifting off keeps a high gear down to walking pace") {
        Gearbox box;
        const double final_drive = GearboxParams{}.final_drive;
        const auto coast = [&](double top_rpm) {
            for (int i = 0; i < 240; ++i) box.update(kDt, pedals(0.0, 0.0), 5.0, top_rpm * box.overall_ratio() / final_drive);
            return box.gear();
        };

        CHECK(coast(1500.0) == 3);
        CHECK(coast(550.0) == 3);
        CHECK(coast(150.0) == 1);
    }

    TEST_CASE("an automatic hands over between gears under power, a manual doesn't") {
        Gearbox automatic, manual;
        automatic.update(kDt, pedals(1.0, 0.0), 20.0, 4400.0);
        double least = 1.0;
        const double first = automatic.felt_ratio();
        for (int i = 0; i < 20; ++i) {
            automatic.update(kDt, pedals(1.0, 0.0), 20.0, 2600.0);
            least = std::min(least, automatic.pull_through());
        }
        DriverInput second = pedals(1.0, 0.0);
        second.gear = 2;
        manual.update_manual(kDt, second, 10.0, 200.0, 5000.0);

        CHECK(least == doctest::Approx(0.6).epsilon(0.02));
        CHECK(automatic.felt_ratio() < first);
        CHECK(automatic.felt_ratio() > automatic.overall_ratio());
        CHECK(manual.pull_through() == 0.0);
    }

    TEST_CASE("first gear in Drive freewheels, a manual's doesn't") {
        Gearbox automatic, manual;
        manual.update_manual(kDt, {}, 0.0, 0.0, 5000.0);
        for (int i = 0; i < 60; ++i) {
            automatic.update(kDt, pedals(0.0, 0.0), 2.0, 300.0);
            DriverInput first;
            first.gear = 1;
            manual.update_manual(kDt, first, 2.0, 50.0, 5000.0);
        }

        CHECK(automatic.braking_through() == 0.0);
        CHECK(manual.braking_through() == 1.0);
    }

    TEST_CASE("wheels that spin past the shift point for a while shift up") {
        Gearbox box;
        for (int i = 0; i < 40; ++i) box.update(kDt, pedals(1.0, 0.0), 2.0, 500.0, true, 4800.0);
        CHECK(box.gear() == 1);

        for (int i = 0; i < 40; ++i) box.update(kDt, pedals(1.0, 0.0), 2.0, 500.0, true, 4800.0);

        CHECK(box.gear() == 2);
    }

    TEST_CASE("holding brake at a standstill engages reverse after a delay") {
        Gearbox box;
        PedalCommand cmd;

        for (int i = 0; i < 40; ++i) cmd = box.update(kDt, pedals(0.0, 1.0), 0.0, 700.0);

        CHECK(box.gear() == -1);
        CHECK(cmd.drive == doctest::Approx(1.0));
        CHECK(cmd.brake == doctest::Approx(0.0));
        CHECK(box.overall_ratio() < 0.0);
    }

    TEST_CASE("brake held while parked on a moving trailer does not engage reverse") {
        Gearbox box;

        for (int i = 0; i < 120; ++i) box.update(kDt, pedals(0.0, 1.0), 0.0, 700.0, false);

        CHECK(box.gear() == 1);
    }

    TEST_CASE("brake while moving does not engage reverse") {
        Gearbox box;

        for (int i = 0; i < 120; ++i) box.update(kDt, pedals(0.0, 1.0), 8.0, 1500.0);

        CHECK(box.gear() > 0);
    }

    TEST_CASE("the press that stops the car takes longer to select reverse than a fresh one") {
        Gearbox held, fresh;
        for (int i = 0; i < 60; ++i) held.update(kDt, pedals(0.0, 1.0), 4.0, 700.0);

        for (int i = 0; i < 40; ++i) {
            held.update(kDt, pedals(0.0, 1.0), 0.0, 0.0);
            fresh.update(kDt, pedals(0.0, 1.0), 0.0, 0.0);
        }
        CHECK(fresh.gear() == -1);
        CHECK(held.gear() > 0);

        for (int i = 0; i < 40; ++i) held.update(kDt, pedals(0.0, 1.0), 0.0, 0.0);
        CHECK(held.gear() == -1);
    }

    TEST_CASE("shoved backward in reverse, a floored throttle drives out of it") {
        for (const auto& [speed, gear] : {std::pair{-1.5, 1}, std::pair{-6.0, -1}}) {
            Gearbox box;
            for (int i = 0; i < 40; ++i) box.update(kDt, pedals(0.0, 1.0), 0.0, 0.0);
            REQUIRE(box.gear() == -1);

            for (int i = 0; i < 10; ++i) box.update(kDt, pedals(1.0, 0.0), speed, 500.0);

            CHECK(box.gear() == gear);
        }
    }

    TEST_CASE("throttle at a standstill in reverse returns to drive") {
        Gearbox box;
        for (int i = 0; i < 40; ++i) box.update(kDt, pedals(0.0, 1.0), 0.0, 700.0);

        const PedalCommand cmd = box.update(kDt, pedals(1.0, 0.0), 0.0, 700.0);

        CHECK(box.gear() == 1);
        CHECK(cmd.drive == doctest::Approx(1.0));
    }

    // A manual driver asking for `gear` for a quarter of a second. Wheel rpm
    // per m/s for a 0.36 m wheel.
    PedalCommand ask(Gearbox& box, int gear, double speed, double throttle = 0.0, double brake = 0.0) {
        DriverInput in = pedals(throttle, brake);
        in.gear = gear;
        PedalCommand cmd;
        for (int i = 0; i < 30; ++i) cmd = box.update_manual(kDt, in, speed, speed * 26.5, 5000.0);
        return cmd;
    }

    TEST_CASE("manual holds its gear whatever the revs") {
        Gearbox box;

        ask(box, 1, 25.0, 1.0);
        CHECK(box.gear() == 1);

        ask(box, 3, 10.0);
        ask(box, 3, 0.5, 1.0);
        CHECK(box.gear() == 3);
    }

    TEST_CASE("manual refuses a downshift that would over-rev, until slow enough") {
        Gearbox box;
        ask(box, 3, 35.0);

        ask(box, 1, 35.0);
        CHECK(box.gear() == 3);

        ask(box, 1, 15.0);
        CHECK(box.gear() == 1);
    }

    TEST_CASE("manual brake never selects reverse and neutral has no drive") {
        Gearbox box;

        const PedalCommand held = ask(box, 1, 0.0, 0.0, 1.0);
        CHECK(box.gear() == 1);
        CHECK(held.brake == doctest::Approx(1.0));

        ask(box, 0, 0.0, 1.0);
        CHECK(box.overall_ratio() == 0.0);
    }

    TEST_CASE("manual reverse drives backward on the throttle, and not at speed") {
        Gearbox box;

        ask(box, -1, 12.0);
        CHECK(box.gear() == 1);

        const PedalCommand cmd = ask(box, -1, 0.0, 0.8);
        CHECK(box.gear() == -1);
        CHECK(cmd.drive == doctest::Approx(0.8));
        CHECK(box.overall_ratio() < 0.0);
    }

    TEST_CASE("manual ignores a gear that doesn't exist") {
        Gearbox box;

        ask(box, 7, 5.0);
        ask(box, -4, 0.0);

        CHECK(box.gear() == 1);
    }

    TEST_CASE("switching back to automatic from neutral finds a gear") {
        Gearbox box;
        ask(box, 0, 0.0);

        box.update(kDt, pedals(1.0, 0.0), 0.0, 700.0);

        CHECK(box.gear() == 1);
    }

    TEST_CASE("sanitize clamps controls and zeroes non-finite input") {
        DriverInput in;
        in.throttle = 3.0;
        in.brake = std::numeric_limits<double>::quiet_NaN();
        in.steer = -7.0;

        const DriverInput out = sanitize(in);

        CHECK(out.throttle == 1.0);
        CHECK(out.brake == 0.0);
        CHECK(out.steer == -1.0);
    }
}

TEST_SUITE("steering") {
    constexpr double kDt = 1.0 / 120.0;

    TEST_CASE("steering is rate limited") {
        Steering steering;

        const double angle = steering.update(kDt, 1.0, 0.0);

        CHECK(angle > 0.0);
        CHECK(angle < steering.max_angle_at(0.0) * 0.1);
    }

    TEST_CASE("full lock is reached after holding input") {
        Steering steering;
        double angle = 0.0;

        for (int i = 0; i < 120; ++i) angle = steering.update(kDt, 1.0, 0.0);

        CHECK(angle == doctest::Approx(steering.max_angle_at(0.0)));
    }

    TEST_CASE("max angle shrinks with speed") {
        Steering steering;

        CHECK(steering.max_angle_at(16.0) == doctest::Approx(steering.max_angle_at(0.0) * 0.5));
    }

    TEST_CASE("steering into a skid gives enough lock to point along the slide") {
        Steering steering;
        const double slide = 0.45;
        double angle = 0.0;

        for (int i = 0; i < 60; ++i) angle = steering.update(kDt, 1.0, 20.0, slide);

        CHECK(angle > slide);
        CHECK(angle > steering.max_angle_at(20.0) * 1.3);
    }

    TEST_CASE("steering out of a skid gets no extra lock") {
        Steering steering;
        double angle = 0.0;

        for (int i = 0; i < 60; ++i) angle = steering.update(kDt, -1.0, 20.0, 0.45);

        CHECK(angle == doctest::Approx(-steering.max_angle_at(20.0)));
    }

    TEST_CASE("extra lock fades out smoothly as the slide ends") {
        Steering steering;
        double before = 0.0;
        for (int i = 0; i < 60; ++i) before = steering.update(kDt, 1.0, 20.0, 0.45);

        double biggest_jump = 0.0;
        for (double slide = 0.45; slide > -0.1; slide -= 0.005) {
            const double angle = steering.update(kDt, 1.0, 20.0, slide);
            biggest_jump = std::max(biggest_jump, std::fabs(angle - before));
            before = angle;
        }

        CHECK(biggest_jump < 0.01);
    }

    TEST_CASE("the wheel swaps sides faster when catching a skid") {
        Steering calm;
        Steering skidding;
        for (int i = 0; i < 60; ++i) {
            calm.update(kDt, -1.0, 15.0);
            skidding.update(kDt, -1.0, 15.0);
        }

        double normal = 0.0;
        double catching = 0.0;
        for (int i = 0; i < 40; ++i) {
            normal = calm.update(kDt, 1.0, 15.0);
            catching = skidding.update(kDt, 1.0, 15.0, 0.3);
        }

        CHECK(normal <= 0.01);
        CHECK(catching > 0.2);  // as fast as hands go
    }

    TEST_CASE("catching a skid stops at the car's own steering stops") {
        Steering steering;
        double angle = 0.0;

        for (int i = 0; i < 240; ++i) angle = steering.update(kDt, 1.0, 20.0, 1.2, 1.2);

        CHECK(angle == doctest::Approx(steering.max_angle_at(0.0)));
    }

    TEST_CASE("hands turn the wheels no faster than hands can") {
        const SteeringParams params;
        Steering steering;
        double before = 0.0;
        double fastest = 0.0;

        for (int i = 0; i < 60; ++i) {
            const double angle = steering.update(kDt, 1.0, 0.0);
            fastest = std::max(fastest, (angle - before) / kDt);
            before = angle;
        }

        CHECK(fastest == doctest::Approx(params.hand_speed));
    }

    TEST_CASE("let go of in a slide the wheels trail the way the front axle goes") {
        const SteeringParams params;
        Steering steering;
        double angle = 0.0;

        for (int i = 0; i < 60; ++i) angle = steering.update(kDt, 0.0, 15.0, 0.3, 0.4);

        CHECK(angle == doctest::Approx(params.caster_share * 0.4));
    }

    TEST_CASE("let go of without a slide, or at a crawl, the wheels straighten") {
        for (const auto& [speed, slide] : {std::pair{25.0, 0.04}, std::pair{2.5, 0.3}}) {
            Steering steering;
            double angle = 0.0;
            for (int i = 0; i < 60; ++i) steering.update(kDt, 1.0, speed);

            for (int i = 0; i < 120; ++i) angle = steering.update(kDt, 0.0, speed, slide, slide);

            CHECK(std::fabs(angle) < 1e-9);
        }
    }

    TEST_CASE("inner wheel turns more than the outer wheel") {
        const WheelAngles right = ackermann_angles(0.4, 3.0, 1.6, 1.0);
        const WheelAngles left = ackermann_angles(-0.4, 3.0, 1.6, 1.0);

        CHECK(right.right > right.left);
        CHECK(right.left > 0.0);
        CHECK(-left.left > -left.right);
    }

    TEST_CASE("zero ackermann gives parallel steer") {
        const WheelAngles a = ackermann_angles(0.3, 3.0, 1.6, 0.0);

        CHECK(a.left == doctest::Approx(0.3));
        CHECK(a.right == doctest::Approx(0.3));
    }
}

TEST_SUITE("surface") {
    TEST_CASE("concrete grips better than loose dirt, which grips better than mud") {
        CHECK(surface_grip(static_cast<int>(Surface::Concrete)).mu > surface_grip(static_cast<int>(Surface::LooseDirt)).mu);
        CHECK(surface_grip(static_cast<int>(Surface::LooseDirt)).mu > surface_grip(static_cast<int>(Surface::Mud)).mu);
    }

    TEST_CASE("blend moves every grip value from one surface to the other") {
        const SurfaceGrip a = surface_grip(static_cast<int>(Surface::PackedDirt));
        const SurfaceGrip b = surface_grip(static_cast<int>(Surface::Mud));

        const SurfaceGrip half = blend_grip(a, b, 0.5);

        CHECK(half.mu == doctest::Approx(0.5 * (a.mu + b.mu)));
        CHECK(half.rolling_resistance == doctest::Approx(0.5 * (a.rolling_resistance + b.rolling_resistance)));
        CHECK(blend_grip(a, b, 7.0).mu == doctest::Approx(b.mu));
    }

    TEST_CASE("each set of tires is the best on its own ground") {
        const std::pair<Surface, Tires> best[] = {{Surface::PackedDirt, Tires::Dirt}, {Surface::LooseDirt, Tires::Dirt},
            {Surface::Mud, Tires::Mud}, {Surface::Asphalt, Tires::Slicks}, {Surface::WetAsphalt, Tires::Rain},
            {Surface::PackedSnow, Tires::Snow}, {Surface::LooseSnow, Tires::Snow}, {Surface::Ice, Tires::Snow}};
        for (const auto& [surface, right] : best) {
            for (int t = 0; t < static_cast<int>(Tires::Count); ++t) {
                if (static_cast<Tires>(t) != right) {
                    const int on = static_cast<int>(surface);
                    CHECK(tire_change(right, on).mu > tire_change(static_cast<Tires>(t), on).mu);
                }
            }
        }
    }

    TEST_CASE("tires change nothing on the trailer, and unknown ones are all-terrains") {
        for (int t = 0; t < static_cast<int>(Tires::Count); ++t) {
            CHECK(tire_change(static_cast<Tires>(t), static_cast<int>(Surface::Steel)).mu == doctest::Approx(1.0));
            CHECK(tire_change(static_cast<Tires>(t), static_cast<int>(Surface::Wood)).mu == doctest::Approx(1.0));
        }
        CHECK(tire_change(static_cast<Tires>(77), static_cast<int>(Surface::Mud)).mu == doctest::Approx(1.0));
    }

    TEST_CASE("wet grip follows Bosch's table for new and worn tread") {
        const double water[] = {0.2, 1.0, 2.0};
        const double speeds[] = {50.0, 90.0, 130.0};
        const double tread_new[3][3] = {{0.65, 0.55, 0.50}, {0.60, 0.30, 0.05}, {0.55, 0.20, 0.0}};
        const double tread_worn[3][3] = {{0.50, 0.40, 0.25}, {0.20, 0.10, 0.05}, {0.20, 0.10, 0.0}};
        SurfaceGrip road = surface_grip(static_cast<int>(Surface::WetAsphalt));
        SurfaceGrip bald = road;
        bald.mu *= 0.71;
        bald.drain = 64.0 / 3.6;
        for (int v = 0; v < 3; ++v) {
            for (int d = 0; d < 3; ++d) {
                road.water = bald.water = water[d];
                CHECK(std::fabs(road.mu * water_grip(road, speeds[v] / 3.6) - tread_new[v][d]) < 0.17);
                CHECK(std::fabs(bald.mu * water_grip(bald, speeds[v] / 3.6) - tread_worn[v][d]) < 0.17);
            }
        }
    }

    TEST_CASE("slicks aquaplane first, rain tires last, and nothing does in the dry") {
        const auto left = [](Tires t, Surface s) { return water_grip(surface_grip(static_cast<int>(s), t), 20.0); };
        CHECK(left(Tires::Slicks, Surface::WetAsphalt) < left(Tires::AllTerrain, Surface::WetAsphalt) - 0.1);
        CHECK(left(Tires::Rain, Surface::WetAsphalt) > left(Tires::AllTerrain, Surface::WetAsphalt) + 0.1);
        CHECK(left(Tires::Slicks, Surface::Asphalt) == doctest::Approx(1.0));
    }

    TEST_CASE("tires keep to the measured ratios") {
        const auto mu = [](Tires t, Surface s) { return surface_grip(static_cast<int>(s), t).mu; };
        // Swedish tests: studs up to double the grip of ice, a little on snow.
        const double ice = mu(Tires::Snow, Surface::Ice) / mu(Tires::AllTerrain, Surface::Ice);
        CHECK(ice > 1.2);
        CHECK(ice < 2.1);
        CHECK(mu(Tires::Snow, Surface::PackedSnow) / mu(Tires::AllTerrain, Surface::PackedSnow) < 1.25);
        // Smooth or worn tread beats new tread in the dry by a sixth (Bosch).
        CHECK(mu(Tires::Slicks, Surface::Asphalt) == doctest::Approx(1.0).epsilon(0.02));
        // Mud tires pull more than twice as hard as smooth ones in mud.
        CHECK(mu(Tires::Mud, Surface::Mud) > 2.0 * mu(Tires::Slicks, Surface::Mud));
        for (int t = 0; t < static_cast<int>(Tires::Count); ++t) {
            for (int s = 0; s < static_cast<int>(Surface::Count); ++s) {
                const SurfaceGrip g = surface_grip(s, static_cast<Tires>(t));
                CHECK(g.mu > 0.05);
                CHECK(g.sliding <= 1.0);
                CHECK(g.bite > 0.1);
            }
        }
    }

    TEST_CASE("unknown surface falls back to loose dirt") {
        CHECK(surface_grip(999).mu == doctest::Approx(surface_grip(0).mu));
        CHECK(surface_grip(-1).mu == doctest::Approx(surface_grip(0).mu));
    }
}

TEST_SUITE("ground map") {
    int surface_at(const GroundMap& oval, double x, double z) {
        return oval.sample(x, z).surface;
    }

    TEST_CASE("packed groove runs between loose dirt, with grass inside and gravel outside") {
        const GroundMap oval;
        const double groove = 32.0 + oval.groove_center;

        CHECK(surface_at(oval, groove, 0.0) == static_cast<int>(Surface::PackedDirt));
        CHECK(surface_at(oval, -groove, 10.0) == static_cast<int>(Surface::PackedDirt));
        CHECK(surface_at(oval, 0.0, 50.0 + groove) == static_cast<int>(Surface::PackedDirt));
        CHECK(surface_at(oval, 32.0 + 8.5, 0.0) == static_cast<int>(Surface::LooseDirt));
        CHECK(surface_at(oval, 0.0, 0.0) == static_cast<int>(Surface::Grass));
        CHECK(surface_at(oval, 60.0, 0.0) == static_cast<int>(Surface::LooseDirt));
    }

    TEST_CASE("paved track is asphalt from wall to wall and grippier than clay") {
        GroundMap oval;
        const double clay = oval.sample(30.0, 0.0).grip.mu;
        oval.kind = paved_ground();

        CHECK(surface_at(oval, 24.0, 0.0) == static_cast<int>(Surface::Asphalt));
        CHECK(surface_at(oval, 40.0, 0.0) == static_cast<int>(Surface::Asphalt));
        CHECK(surface_at(oval, 0.0, 0.0) == static_cast<int>(Surface::Grass));
        CHECK(oval.sample(30.0, 0.0).grip.mu > clay + 0.1);
    }

    TEST_CASE("rain takes grip off asphalt but leaves more than snow") {
        GroundMap oval;
        oval.kind = paved_ground();
        const double dry = oval.sample(30.0, 0.0).grip.mu;
        oval.damp_columns = oval.damp_rows = 1;
        oval.damp = {1.0f};
        const GroundSample wet = oval.sample(30.0, 0.0);

        CHECK(wet.surface == static_cast<int>(Surface::WetAsphalt));
        CHECK(wet.grip.mu < dry - 0.15);
        CHECK(wet.grip.mu > surface_grip(static_cast<int>(Surface::PackedSnow)).mu);
    }

    TEST_CASE("snow is slicker than clay but ice patches are the slickest") {
        GroundMap oval;
        const double clay = oval.sample(30.0, 0.0).grip.mu;
        oval.kind = snow_ground();
        const double snow = oval.sample(30.0, 0.0).grip.mu;
        oval.damp_columns = oval.damp_rows = 1;
        oval.damp = {1.0f};

        CHECK(snow < clay - 0.1);
        CHECK(oval.sample(30.0, 0.0).grip.mu < snow - 0.1);
        CHECK(oval.sample(30.0, 0.0).surface == static_cast<int>(Surface::Ice));
        CHECK(oval.sample(0.0, 0.0).surface == static_cast<int>(Surface::LooseSnow));
    }

    TEST_CASE("grip fades out of the groove without a step") {
        const GroundMap oval;
        double previous = oval.sample(30.0, 0.0).grip.mu;

        for (double x = 30.0; x <= 40.9; x += 0.05) {
            const double mu = oval.sample(x, 0.0).grip.mu;
            CHECK(std::fabs(mu - previous) < 0.01);
            previous = mu;
        }

        CHECK(previous < oval.sample(30.0, 0.0).grip.mu - 0.05);
    }

    TEST_CASE("lap distance matches at the joins and the start line") {
        const GroundMap oval;
        const double turn = 3.14159265358979 * 32.0;

        const dh::track::Spot far_turn = oval.path.locate(0.0, -50.0 - 32.0);
        CHECK(far_turn.along == doctest::Approx(100.0 + 0.5 * turn));
        CHECK(far_turn.lateral == doctest::Approx(0.0));
        const dh::track::Spot join = oval.path.locate(-34.0, 50.0);
        CHECK(join.along == doctest::Approx(200.0 + turn));
        CHECK(join.lateral == doctest::Approx(2.0));
    }

    TEST_CASE("a damp patch is slicker and only where it's painted") {
        GroundMap oval;
        oval.damp_columns = 2;
        oval.damp_rows = 8;
        oval.damp.assign(16, 0.0f);
        oval.damp[2] = oval.damp[3] = 1.0f;  // second eighth of the lap: middle of it is z = -25.4
        const double groove = 32.0 + oval.groove_center;

        const GroundSample wet = oval.sample(groove, 50.0 - 1.5 * 401.06 / 8.0);
        const GroundSample dry = oval.sample(-groove, 0.0);

        CHECK(wet.surface == static_cast<int>(Surface::Mud));
        CHECK(wet.grip.mu < dry.grip.mu - 0.1);
        CHECK(dry.surface == static_cast<int>(Surface::PackedDirt));
    }
}
