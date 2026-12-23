// SPDX-License-Identifier: GPL-3.0-or-later
// What the computer drivers make of the track and the cars around them
// (game/tests/test_traffic.gd, test_chaser_driver.gd, test_truck_behavior.gd).
#include <doctest/doctest.h>

#include "helpers.hpp"
#include "round_helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

// Two cars on a straight: car 0 is "us", car 1 is up the road and to the right.
struct Meeting {
    Round round{a_round(Contest::Hill, 1)};
    Traffic traffic{round.car(0), round.track(), round.bodies(), round.rig()};

    Meeting(double ahead, double right, double other_speed, double my_speed = 12.0) {
        put(0, 220.0, 0.0, my_speed);
        put(1, 220.0 + ahead, right, other_speed);
        for (int id = 0; id < 2; ++id) {
            round.car(id).tick(kTick);  // measures its own speed
        }
        traffic.update(1.0);
    }
    void put(int id, double along, double lateral, double speed) {
        const Transform spot = round.track().transform_at(along, lateral).moved({0.0, 0.7, 0.0});
        round.car(id).place(spot);
        round.world().set_velocity(round.car(id).body(), spot.rotation.forward() * speed, {});
    }
};

// A bot of our own behind the real rig, past the countdown, with the player
// out of the way. The round's rules don't know about it.
struct Chase {
    Round round{a_round(Contest::Hill, 0)};
    Vehicle car{round.world(), sedan(), {{0.0, 3.0, 20.0}, {}}};
    std::vector<Vehicle*> vehicles = round.bodies();
    Chaser chaser{car, round.track(), vehicles, *round.rig()};

    Chase(double behind, double lateral, double turned = 0.0) {
        round.player().place({{0.0, 0.8, 0.0}, {}});
        play(round, 4.0);
        chaser.no_progress_seconds = 1000.0;
        const double truck = round.track().locate(round.rig()->front_bumper()).along;
        Transform spot = round.track().transform_at(truck - behind, lateral).moved({0.0, 0.6, 0.0});
        spot.rotation = Quat::about(kUp, turned) * spot.rotation;
        round.track().place(car.body(), truck - behind);
        car.place(spot);
        car.reset_dynamics();
    }
    void tick() {
        chaser.tick(kTick);
        car.tick(kTick);
        round.tick();
    }
    // Metres past the truck's front bumper, negative behind it.
    double lead() {
        return wrapped_difference(round.track().locate(car.position()).along,
                                  round.track().locate(round.rig()->front_bumper()).along, round.track().lap_length());
    }
};

struct Tour {
    double low = 1e9, high = -1e9, rise = 0.0, fall = 0.0, lateral = 0.0, mean = 0.0;
    int events = 0;
    double gap = 0.0;
};

Tour simulate(std::uint64_t seed, Personality personality) {
    TruckBehavior b(seed, personality);
    Tour t;
    const int steps = ticks(8.0 * 60.0);
    double previous = b.target_speed();
    for (int i = 0; i < steps; ++i) {
        b.step(kTick);
        t.low = std::min(t.low, b.target_speed());
        t.high = std::max(t.high, b.target_speed());
        t.rise = std::max(t.rise, (b.target_speed() - previous) / kTick);
        t.fall = std::max(t.fall, (previous - b.target_speed()) / kTick);
        t.lateral = std::max(t.lateral, std::fabs(b.lateral_offset()));
        t.mean += b.target_speed() / steps;
        previous = b.target_speed();
    }
    t.events = b.events_started();
    t.gap = b.shortest_gap();
    return t;
}

constexpr Personality kPersonalities[] = {Personality::Calm, Personality::Twitchy, Personality::LeadFoot};

}  // namespace

TEST_CASE("a bot follows instead of hitting the car in front") {
    const Meeting m(9.0, 0.0, 6.0);

    const double speed = m.traffic.limit_speed(20.0);

    CHECK(speed < 11.0);
    CHECK(speed >= 6.0);
}

TEST_CASE("a bot ignores the speed of a car in another lane") {
    CHECK(Meeting(9.0, 4.0, 6.0).traffic.limit_speed(20.0) == 20.0);
}

TEST_CASE("a bot picks a lane round a wreck") {
    CHECK(std::fabs(Meeting(20.0, 0.0, 0.0).traffic.pick_lane(0.0)) >= 2.4);
}

TEST_CASE("a bot keeps its lane on an empty track") {
    CHECK(std::fabs(Meeting(150.0, 0.0, 0.0).traffic.pick_lane(0.0)) < 0.1);
}

TEST_CASE("a bot keeps well clear of the rig's line") {
    CHECK(std::fabs(Meeting(150.0, 0.0, 0.0).traffic.pick_lane(0.0, 0.0)) >= 4.0);
}

TEST_CASE("a bot doesn't turn into a car alongside") {
    const Meeting m(0.5, 2.5, 12.0);

    CHECK(m.traffic.guard_steer(0.5) < 0.1);
    CHECK(m.traffic.guard_steer(-0.5) == -0.5);
}

TEST_CASE("a car the bot means to hit is left out") {
    Meeting m(9.0, 0.0, 6.0);

    m.traffic.ignore(&m.round.car(1));
    m.traffic.update(1.0);

    CHECK(m.traffic.limit_speed(20.0) == 20.0);
}

TEST_CASE("a spun bot turns round to face the race") {
    Chase chase(90.0, 0.0, kPi);

    for (int i = 0; i < ticks(14.0); ++i) {
        chase.tick();
    }

    CHECK(std::fabs(chase.chaser.wrong_way()) < 45.0);
    CHECK(chase.car.forward_speed() > 4.0);
}

TEST_CASE("a lapped bot passes the truck instead of boarding") {
    Chase chase(40.0, 4.0);
    chase.chaser.lapped = true;
    bool boarded = false;

    for (int i = 0; i < ticks(35.0) && chase.lead() <= 3.0; ++i) {
        chase.tick();
        boarded = boarded || chase.round.rig()->carries(chase.car);
    }

    CHECK_FALSE(boarded);
    CHECK(chase.lead() > 3.0);
}

TEST_CASE("a bot drives up the ramp onto the moving trailer") {
    Chase chase(45.0, 0.0);
    bool boarded = false;

    for (int i = 0; i < ticks(60.0) && !boarded; ++i) {
        chase.tick();
        boarded = chase.round.rig()->carries(chase.car);
    }

    CHECK(boarded);
}

TEST_CASE("the truck's speed stays within bounds for every personality") {
    for (const Personality p : kPersonalities) {
        for (const std::uint64_t seed : {1U, 2U, 3U}) {
            const Tour t = simulate(seed, p);
            CHECK(t.low >= 11.0 * TruckBehavior::kMinSpeedFactor - 1e-6);
            CHECK(t.high <= 11.0 * TruckBehavior::kMaxSpeedFactor + 1e-6);
        }
    }
}

TEST_CASE("the truck's speed changes gently") {
    for (const Personality p : kPersonalities) {
        const Tour t = simulate(4, p);
        CHECK(t.rise <= TruckBehavior::kMaxAccel + 1e-6);
        CHECK(t.fall <= TruckBehavior::kMaxDecel + 1e-6);
    }
}

TEST_CASE("the truck is inconsistent but averages near its base speed") {
    for (const Personality p : kPersonalities) {
        const Tour t = simulate(5, p);
        CHECK(t.high - t.low > 1.5);
        CHECK(std::fabs(t.mean - 11.0) < 1.5);
        CHECK(t.lateral <= 3.5 + 1e-6);
    }
}

TEST_CASE("truck events happen but never back to back") {
    for (const Personality p : kPersonalities) {
        const Tour t = simulate(7, p);
        CHECK(t.events >= 5);
        CHECK(t.gap >= TruckBehavior::event_gap(p) * TruckBehavior::kMinGapShare - kTick);
    }
}

TEST_CASE("the same seed drives the truck the same way") {
    TruckBehavior a(42, Personality::Twitchy);
    TruckBehavior b(42, Personality::Twitchy);

    for (int i = 0; i < 6000; ++i) {
        a.step(kTick);
        b.step(kTick);
    }

    CHECK(a.target_speed() == b.target_speed());
    CHECK(a.lateral_offset() == b.lateral_offset());
}
