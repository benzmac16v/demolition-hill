// SPDX-License-Identifier: GPL-3.0-or-later
// The scenarios of game/tests/test_vehicle_physics.gd: the real car on flat
// ground, on the same physics engine.
#include <doctest/doctest.h>

#include <limits>

#include "helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

struct Drive {
    std::unique_ptr<World> world = flat_world();
    Vehicle car;

    explicit Drive(double height = 0.8) : car(*world, sedan(), {{0.0, height, 0.0}, {}}) {}

    void wait(double seconds) { run(*world, {&car}, seconds); }
    void go(double seconds, double throttle, double brake, double steer) {
        car.set_input(throttle, brake, steer, false);
        wait(seconds);
    }
    // Degrees it travels sideways of its nose, + = to the right.
    double slide() const {
        const Vec3 v = car.transform().rotation.inverse().rotate(car.velocity());
        return to_degrees(std::atan2(v.x, -v.z));
    }
};

Drive rolling_car(double speed) {
    Drive d;
    d.wait(0.5);
    d.world->set_velocity(d.car.body(), {0.0, 0.0, -speed}, {});
    d.go(0.25, 0.25, 0.0, 0.0);
    return d;
}

// How tightly the path bends over a quarter of a second, 1/m.
double curvature(Drive& d, double throttle) {
    const Vec3 from = d.car.velocity().flat();
    d.go(0.25, throttle, 0.0, 1.0);
    const Vec3 to = d.car.velocity().flat();
    return std::fabs(signed_angle(from, to, kUp)) / (0.25 * to.length());
}

struct Skid {
    double widest = 0.0;
    double other_way = 0.0;
    double end = 0.0;
};

Skid throw_into_a_slide(bool correct) {
    Drive d = rolling_car(14.0);
    d.go(0.6, 0.4, 0.0, 0.4);
    d.world->set_velocity(d.car.body(), d.car.velocity(), {0.0, -1.2, 0.0});
    d.go(0.25, 0.4, 0.0, 0.4);
    Skid skid;
    for (int i = 0; i < ticks(4.0); ++i) {
        const double slide = d.slide();
        d.go(kTick, 0.15, 0.0, correct ? slide / 18.0 : 0.4);
        skid.widest = std::max(skid.widest, -slide);
        skid.other_way = std::max(skid.other_way, slide);
    }
    skid.end = std::fabs(d.slide());
    return skid;
}

}  // namespace

TEST_CASE("a car dropped on the ground settles on all four wheels") {
    Drive d(1.5);

    d.wait(3.0);

    CHECK(d.car.velocity().length() < 0.05);
    for (const Wheel& w : d.car.wheels()) {
        CHECK(w.in_contact);
        CHECK(w.surface == static_cast<int>(dh::vehicle::Surface::PackedDirt));
    }
    CHECK(d.car.position().y > 0.5);
    CHECK(d.car.position().y < 0.9);
}

TEST_CASE("full throttle accelerates forward in a straight line") {
    Drive d;
    d.wait(1.0);

    d.go(5.0, 1.0, 0.0, 0.0);

    CHECK(d.car.forward_speed() > 12.0);
    CHECK(d.car.position().z < -25.0);
    CHECK(std::fabs(d.car.position().x) < 1.5);
}

TEST_CASE("the brakes stop the car from speed") {
    Drive d;
    d.wait(1.0);
    d.go(4.0, 1.0, 0.0, 0.0);
    const double start = d.car.position().z;

    int taken = 0;
    while (std::fabs(d.car.forward_speed()) > 0.3 && taken < ticks(6.0)) {
        d.go(kTick, 0.0, 0.8, 0.0);
        ++taken;
    }

    CHECK(taken < ticks(6.0));
    CHECK(std::fabs(d.car.position().z - start) < 40.0);
}

TEST_CASE("a coasting car loses only what drag and rolling take") {
    Drive d;
    d.wait(1.0);
    d.world->set_velocity(d.car.body(), {0.0, 0.0, -14.0}, {});
    d.go(0.5, 0.0, 0.0, 0.0);
    const double before = d.car.velocity().length();

    d.go(2.0, 0.0, 0.0, 0.0);

    const double lost = (before - d.car.velocity().length()) / 2.0;
    CHECK(lost > 0.1);
    CHECK(lost < 0.9);
}

TEST_CASE("steering right turns the car right") {
    Drive d;
    d.wait(1.0);

    d.go(3.0, 0.5, 0.0, 1.0);

    CHECK(d.car.position().x > 2.0);
}

TEST_CASE("holding the brake at a standstill reverses") {
    Drive d;
    d.wait(1.0);

    d.go(3.0, 0.0, 1.0, 0.0);

    CHECK(d.car.sim().telemetry().gear == -1);
    CHECK(d.car.forward_speed() < -1.0);
}

TEST_CASE("the throttle wakes a sleeping car") {
    Drive d;
    d.wait(1.0);
    d.world->set_sleeping(d.car.body(), true);
    REQUIRE(d.world->is_sleeping(d.car.body()));

    d.go(2.0, 1.0, 0.0, 0.0);

    CHECK(d.car.forward_speed() > 3.0);
}

TEST_CASE("full throttle in a turn slides without spinning") {
    Drive d = rolling_car(10.0);
    d.go(1.0, 0.3, 0.0, 0.6);

    double widest = 0.0;
    for (int i = 0; i < ticks(2.0); ++i) {
        d.go(kTick, 1.0, 0.0, 0.6);
        widest = std::max(widest, std::fabs(d.slide()));
    }

    CHECK(widest > 15.0);
    CHECK(widest < 60.0);
}

TEST_CASE("lifting off in a turn tightens the line") {
    Drive d = rolling_car(14.0);
    d.go(1.2, 0.45, 0.0, 1.0);
    const double on_throttle = curvature(d, 0.45);

    d.go(0.5, 0.0, 0.0, 1.0);
    const double lifted = curvature(d, 0.0);

    CHECK(lifted > on_throttle * 1.1);
}

TEST_CASE("steering into a skid catches it") {
    const Skid caught = throw_into_a_slide(true);

    CHECK(caught.widest > 20.0);
    CHECK(caught.widest < 50.0);
    CHECK(caught.end < 8.0);
    CHECK(caught.other_way < 15.0);
}

TEST_CASE("ignoring a skid lets it grow") {
    CHECK(throw_into_a_slide(false).widest > 50.0);
}

TEST_CASE("a manual car stays in the gear asked for") {
    Drive d;
    d.wait(1.0);
    d.car.set_gear_request(2);

    d.go(5.0, 1.0, 0.0, 0.0);
    CHECK(d.car.sim().telemetry().gear == 2);
    CHECK(d.car.forward_speed() > 8.0);

    d.go(5.0, 0.0, 1.0, 0.0);
    CHECK(d.car.sim().telemetry().gear == 2);
    CHECK(std::fabs(d.car.forward_speed()) < 0.3);
}

TEST_CASE("a manual car reverses on the throttle") {
    Drive d;
    d.wait(1.0);
    d.car.set_gear_request(-1);

    d.go(2.0, 0.6, 0.0, 0.0);

    CHECK(d.car.forward_speed() < -2.0);
}

TEST_CASE("driver input out of range or not a number is limited") {
    Drive d;

    d.car.set_input(7.0, std::numeric_limits<double>::quiet_NaN(), -9.0, true);
    d.car.set_gear_request(55);

    CHECK(d.car.input().throttle == 1.0);
    CHECK(d.car.input().brake == 0.0);
    CHECK(d.car.input().steer == -1.0);
    CHECK(d.car.input().handbrake);
    CHECK(d.car.input().gear == dh::vehicle::kAutomatic);
}

TEST_CASE("a car moved by hand keeps its wheels on the ground and rolling") {
    Drive d;
    d.wait(1.0);
    const Transform start = d.car.transform();
    d.world->set_kinematic(d.car.body(), true);

    for (int i = 1; i <= 60; ++i) {
        d.world->move_kinematic(d.car.body(), start.moved({0.0, 0.0, -0.1 * i}), kTick);
        d.wait(kTick);
    }

    CHECK(d.car.position().z == doctest::Approx(start.origin.z - 6.0).epsilon(0.01));
    CHECK(d.car.forward_speed() == doctest::Approx(12.0).epsilon(0.02));
    CHECK(d.car.wheels()[0].in_contact);
    CHECK(d.car.wheels()[0].spin_angle != 0.0);
}

TEST_CASE("a wheel is drawn between its mount and full droop, on its axle") {
    Drive d;
    d.wait(2.0);

    const Transform front_left = d.car.wheel_transform(0);

    CHECK(front_left.origin.x < 0.0);
    CHECK(front_left.origin.z < 0.0);
    const double ground_gap = d.car.transform().apply(front_left.origin).y - d.car.desc().params.wheel_radius;
    CHECK(std::fabs(ground_gap) < 0.03);
}

// --- Against the Godot game ---------------------------------------------------
// Numbers printed by reference/godot_trace.gd under Godot 4.8. They needn't
// match exactly (wheels are swept a little differently), but close enough
// that nobody could tell which engine they were in.

TEST_CASE("the car drives the way it does in Godot") {
    struct Moment {
        double at, x, z, speed;
    };
    constexpr Moment kGodot[] = {{1.0, 0.0, 0.0, 0.034},       {3.0, 0.0, -8.394, 8.218},    {5.0, 0.003, -31.738, 14.946},
                                 {6.5, 5.427, -53.799, 15.126}, {8.0, 21.529, -65.837, 12.179}, {9.5, 31.103, -68.287, 0.988}};
    Drive d;
    int tick = 0;
    const auto script = [&](double now) {
        if (now < 1.0) {
            d.car.set_input(0.0, 0.0, 0.0, false);
        } else if (now < 5.0) {
            d.car.set_input(1.0, 0.0, 0.0, false);
        } else if (now < 8.0) {
            d.car.set_input(0.5, 0.0, 0.5, false);
        } else {
            d.car.set_input(0.0, 0.8, 0.0, false);
        }
    };

    for (const Moment& m : kGodot) {
        for (; tick <= ticks(m.at); ++tick) {
            script(tick * kTick);
            d.wait(kTick);
        }
        CAPTURE(m.at);
        CHECK(Vec3{d.car.position().x, 0.0, d.car.position().z}.distance_to({m.x, 0.0, m.z}) < 0.25);
        CHECK(d.car.velocity().length() == doctest::Approx(m.speed).epsilon(0.02));
    }
}

TEST_CASE("a crash hurts as much as it does in Godot") {
    struct Crash {
        double turned, impulse, damage, front, right, engine;
    };
    for (const Crash& godot : {Crash{0.0, 33250.0, 123.0, 40.0, 100.0, 79.0}, Crash{30.0, 20658.0, 70.16, 100.0, 41.1, 91.2}}) {
        CAPTURE(godot.turned);
        auto world = flat_world();
        StaticDesc wall;
        wall.parts = {box_part({60.0, 1.45, 0.7}, {0.0, 0.4, -20.0})};
        wall.friction = 0.25;
        wall.bounce = 0.15;
        world->add_static(wall);
        Vehicle car(*world, sedan(), {{0.0, 0.62, 0.0}, Quat::about(kUp, to_radians(godot.turned))});
        world->set_velocity(car.body(), {0.0, 0.0, -15.0}, {});

        run(*world, {&car}, 2.0);

        const std::vector<Impact> hits = car.take_impacts();
        REQUIRE(hits.size() == 1);
        CHECK(hits[0].impulse == doctest::Approx(godot.impulse).epsilon(0.05));
        CHECK(hits[0].damage == doctest::Approx(godot.damage).epsilon(0.05));
        CHECK(hits[0].normal.length() == doctest::Approx(1.0));
        CHECK(std::fabs(car.damage().health(dh::damage::kFront) - godot.front) < 3.0);
        CHECK(std::fabs(car.damage().health(dh::damage::kRight) - godot.right) < 3.0);
        CHECK(std::fabs(car.damage().health(dh::damage::kEngine) - godot.engine) < 3.0);
        CHECK(car.take_impacts().empty());
    }
}

TEST_CASE("a car dies once, coasts, and can be repaired") {
    Drive d;
    d.wait(1.0);

    d.car.apply_impact({0.0, 0.0, -2.7}, 1.0e6);
    d.car.apply_impact({0.0, 0.0, -2.7}, 1.0e6);
    d.car.apply_impact({0.0, 0.0, -2.7}, 1.0e6);
    d.car.apply_impact({0.0, 0.0, -2.7}, 1.0e6);
    d.car.apply_impact({0.0, 0.0, -2.7}, 1.0e6);
    REQUIRE_FALSE(d.car.alive());
    CHECK(d.car.take_destroyed());
    CHECK_FALSE(d.car.take_destroyed());
    d.go(2.0, 1.0, 0.0, 0.0);
    CHECK(d.car.forward_speed() < 0.5);

    d.car.reset_damage();
    d.go(2.0, 1.0, 0.0, 0.0);
    CHECK(d.car.alive());
    CHECK(d.car.forward_speed() > 3.0);
}

TEST_CASE("damage survives being packed for the network") {
    Drive host;
    Drive client;
    host.car.apply_impact({0.0, 0.0, -2.7}, 20000.0);

    client.car.set_damage_state(host.car.damage_state());

    CHECK(client.car.damage_state() == host.car.damage_state());
    CHECK(client.car.damage().health(dh::damage::kFront) < 100.0);
}
