// SPDX-License-Identifier: GPL-3.0-or-later
// The scenarios of game/tests/test_trailer_physics.gd that need no bot.
#include <doctest/doctest.h>

#include "dhsim/vehicle/rig.hpp"
#include "helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

struct Yard {
    std::unique_ptr<World> world = flat_world();
    Rig rig{*world, {}, 0.1};

    Vehicle on_deck(double z) {
        const Transform deck = rig.trailer().transform();
        return Vehicle(*world, sedan(), deck * Transform{{0.0, rig.size().deck_top() + 0.75, z}, {}});
    }
    void park(double seconds, const std::vector<Vehicle*>& cars = {}) {
        for (int i = 0; i < ticks(seconds); ++i) {
            rig.truck().set_input(0.0, 1.0, 0.0, true);
            rig.tick(kTick);
            for (Vehicle* car : cars) {
                car->tick(kTick);
            }
            world->step(kTick);
        }
    }
    double hitch_gap() const {
        return rig.truck().transform().apply(kTruckHitch).distance_to(rig.trailer().transform().apply(rig.size().hitch()));
    }
};

}  // namespace

TEST_CASE("the rig settles hitched, straight, and with the trailer on four wheels") {
    Yard yard;

    yard.park(2.0);

    CHECK(yard.hitch_gap() < 0.15);
    for (const Wheel& w : yard.rig.trailer().wheels()) {
        CHECK(w.in_contact);
    }
    CHECK(std::fabs(yard.rig.hitch_angle()) < 3.0);
}

TEST_CASE("a fully loaded trailer keeps its ramp off the ground") {
    Yard yard;
    Vehicle front = yard.on_deck(-2.8);
    Vehicle back = yard.on_deck(2.6);

    yard.park(3.0, {&front, &back});

    const Transform t = yard.rig.trailer().transform();
    const TrailerSize& size = yard.rig.size();
    CHECK(t.apply({0.0, size.deck_top() - size.ramp_drop, size.deck_length * 0.5 + size.ramp_length}).y > 0.0);
    CHECK(yard.rig.carries(front));
    CHECK(yard.rig.carries(back));
}

TEST_CASE("wheels on the deck feel steel") {
    Yard yard;
    Vehicle car = yard.on_deck(0.0);

    yard.park(2.0, {&car});

    CHECK(car.wheels()[0].on == yard.rig.trailer().body());
    CHECK(car.wheels()[0].surface == static_cast<int>(dh::vehicle::Surface::Steel));
}

TEST_CASE("a car beside the trailer is not aboard") {
    Yard yard;
    Vehicle car(*yard.world, sedan(), {{5.0, 0.8, 12.0}, {}});

    yard.park(1.0, {&car});

    CHECK_FALSE(yard.rig.carries(car));
}

TEST_CASE("resetting the rig carries its riders along") {
    Yard yard;
    Vehicle rider = yard.on_deck(-2.8);
    yard.park(2.0, {&rider});
    REQUIRE(yard.rig.carries(rider));
    const Transform target{{40.0, 0.0, 0.0}, Quat::about(kUp, kPi * 0.5)};

    yard.rig.reset_to(target, {&rider});
    yard.park(2.0, {&rider});

    CHECK(yard.rig.truck().position().distance_to(target.origin) < 2.0);
    CHECK(yard.rig.carries(rider));
}

TEST_CASE("braking on a parked trailer holds instead of reversing") {
    Yard yard;
    Vehicle car = yard.on_deck(2.6);
    car.set_input(0.0, 1.0, 0.0, false);

    yard.park(4.0, {&car});

    CHECK(car.sim().telemetry().gear >= 0);
    CHECK(std::fabs(yard.rig.trailer().transform().to_local(car.position()).z - 2.6) < 0.3);
}

TEST_CASE("a rig towed round a bend follows the truck") {
    Yard yard;
    yard.park(1.0);

    for (int i = 0; i < ticks(8.0); ++i) {
        const double speed = yard.rig.truck().forward_speed();
        yard.rig.truck().set_input(std::clamp(0.3 + (7.0 - speed) * 0.3, 0.0, 1.0), 0.0, 0.4, false);
        yard.rig.tick(kTick);
        yard.world->step(kTick);
    }

    CHECK(yard.hitch_gap() < 0.15);
    CHECK(std::fabs(yard.rig.hitch_angle()) > 3.0);
    CHECK(std::fabs(yard.rig.hitch_angle()) < 60.0);
    CHECK(yard.rig.trailer().transform().rotation.up().y > 0.95);
}
