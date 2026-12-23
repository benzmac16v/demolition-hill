// SPDX-License-Identifier: GPL-3.0-or-later
// Rounds from start to finish: the grid, the countdown, what bots do and how
// each event ends (game/tests/test_contests.gd, test_game_loop.gd,
// test_trailer_physics.gd).
#include <doctest/doctest.h>

#include <set>

#include "helpers.hpp"
#include "round_helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

double closest_pair(const Round& round) {
    double closest = 1e9;
    for (int a = 0; a < round.car_count(); ++a) {
        for (int b = a + 1; b < round.car_count(); ++b) {
            closest = std::min(closest, round.car(a).position().distance_to(round.car(b).position()));
        }
    }
    return closest;
}

}  // namespace

TEST_CASE("the countdown holds everyone still, then lets go") {
    Round round(a_round(Contest::Hill, 3));

    play(round, 2.5);
    CHECK(round.phase() == Phase::Countdown);
    CHECK(round.rig()->truck().velocity().length() < 0.5);
    for (int id = 0; id < round.car_count(); ++id) {
        CHECK(round.car(id).velocity().length() < 0.5);
    }

    play(round, 3.0);
    CHECK(round.phase() == Phase::Racing);
    CHECK(round.rig()->truck().velocity().length() > 1.0);
}

TEST_CASE("the starting grid spaces cars apart") {
    CHECK(closest_pair(Round(a_round(Contest::Hill, 7))) > 2.8);
    CHECK(closest_pair(Round(a_round(Contest::Race, 15))) > 2.8);
    CHECK(closest_pair(Round(a_round(Contest::Derby, 15))) > 5.0);
}

TEST_CASE("the truck starts behind the grid, most of a lap ahead") {
    Round round(a_round(Contest::Hill, 15));
    const double truck = round.track().locate(round.rig()->front_bumper()).along;

    for (int id = 0; id < round.car_count(); ++id) {
        CAPTURE(id);
        const double ahead = round.track().locate(round.car(id).position()).along - truck;
        CHECK(ahead > 8.0);
        CHECK(ahead < 45.0);
        CHECK_FALSE(round.result().cars[static_cast<std::size_t>(id)].lapped);
    }
}

TEST_CASE("the grid order depends on the seed and nothing else") {
    std::set<int> places;
    for (std::uint32_t seed = 1; seed <= 6; ++seed) {
        const Round a(a_round(Contest::Hill, 3, seed));
        const Round b(a_round(Contest::Hill, 3, seed));
        CHECK(a.car(0).position().distance_to(b.car(0).position()) == 0.0);
        places.insert(static_cast<int>(a.car(0).position().x * 10.0 + a.car(0).position().z * 100.0));
    }

    CHECK(places.size() > 1);
}

TEST_CASE("a client puts everyone where the host does") {
    RoundConfig config = a_round(Contest::Hill, 7);
    config.mode = RoundConfig::Mode::Host;
    const Round host(config);
    config.mode = RoundConfig::Mode::Client;
    const Round client(config);

    for (int id = 0; id < host.car_count(); ++id) {
        CHECK(host.car(id).position().distance_to(client.car(id).position()) < 0.01);
    }
}

TEST_CASE("the race lines up behind the start line without a truck") {
    for (const Layout layout : {Layout::Oval, Layout::FigureEight, Layout::Road}) {
        RoundConfig config = a_round(Contest::Race, 7);
        config.layout = layout;
        Round round(config);

        CHECK(round.rig() == nullptr);
        for (int id = 0; id < round.car_count(); ++id) {
            CHECK(round.track().locate(round.car(id).position()).along / round.track().lap_length() > 0.85);
        }
    }
}

TEST_CASE("race bots get round the track") {
    Round round(a_round(Contest::Race, 4));

    play(round, 45.0);

    int round_once = 0;
    for (int id = 1; id <= 4; ++id) {
        round_once += round.result().cars[static_cast<std::size_t>(id)].progress * RaceRules::kLaps >= 1.0 ? 1 : 0;
    }
    CHECK(round_once >= 3);
}

TEST_CASE("a race among bots is won and everyone is placed") {
    RoundConfig config = a_round(Contest::Race, 5);
    config.autopilot = true;
    Round round(config);

    for (int i = 0; i < 400 && !round.result().finished; ++i) {
        play(round, 1.0);
    }

    REQUIRE(round.result().finished);
    CHECK(round.placed().size() >= 3);
    CHECK(round.result().winner == round.placed()[0]);
    CHECK(round.result().order.size() == 6);
    CHECK(round.standings().size() == 3);
}

TEST_CASE("the derby starts everyone facing the middle of the arena") {
    RoundConfig config = a_round(Contest::Derby, 15);
    config.layout = Layout::Road;  // not up to the caller
    Round round(config);

    CHECK(round.track().layout() == Layout::Arena);
    for (int id = 0; id < round.car_count(); ++id) {
        const Transform car = round.car(id).transform();
        const double ahead = round.track().locate(car.origin + car.rotation.forward() * 3.0).lateral;
        CHECK(ahead < round.track().locate(car.origin).lateral - 2.0);
    }
}

TEST_CASE("the last car running wins the derby") {
    Round round(a_round(Contest::Derby, 2));
    play(round, 4.0);

    wreck(round.car(2));
    play(round, 0.05);
    CHECK_FALSE(round.result().finished);
    wreck(round.car(0));
    play(round, 0.05);

    CHECK(round.result().finished);
    CHECK(round.result().winner == 1);
    CHECK(round.placed() == std::vector<int>{1, 0, 2});
}

TEST_CASE("derby bots hit each other") {
    Round round(a_round(Contest::Derby, 5));

    play(round, 30.0);

    int bruised = 0;
    for (int id = 1; id <= 5; ++id) {
        double worst = 100.0;
        for (const auto zone : {dh::damage::kFront, dh::damage::kRear, dh::damage::kLeft, dh::damage::kRight}) {
            worst = std::min(worst, round.car(id).damage().health(zone));
        }
        bruised += worst < 90.0 ? 1 : 0;
    }
    CHECK(bruised >= 4);
    CHECK_FALSE(round.take_impacts().empty());
}

TEST_CASE("a derby car that hides is waved off") {
    RoundConfig config = a_round(Contest::Derby, 0);
    config.cars.push_back({true, 7, "Elsewhere", {}});
    config.cars.push_back({true, 8, "Elsewhere 2", {}});
    Round round(config);

    play(round, 3.0 + DerbyRules::kHitSeconds + 1.0);

    CHECK_FALSE(round.car(0).alive());
    CHECK(round.take_wrecks().size() == 3);
    CHECK(round.result().finished);
}

TEST_CASE("a derby reset rights a car on its roof where it lies") {
    Round round(a_round(Contest::Derby, 0));
    play(round, 4.0);
    round.player().place({{2.0, 1.2, 3.0}, Quat::about({0.0, 0.0, -1.0}, kPi)});
    play(round, 3.0);
    REQUIRE(round.player().transform().rotation.up().y < 0.0);

    round.respawn(0);
    play(round, 2.0);

    CHECK(round.player().transform().rotation.up().y > 0.9);
    CHECK(round.player().position().flat().distance_to({2.0, 0.0, 3.0}) < 4.0);
}

TEST_CASE("a derby reset leaves a car on its wheels alone") {
    Round round(a_round(Contest::Derby, 0));
    play(round, 4.0);
    const Vec3 before = round.player().position();

    round.respawn(0);

    CHECK(round.player().position().distance_to(before) == 0.0);
}

TEST_CASE("respawning avoids an occupied spot") {
    Round round(a_round(Contest::Hill, 0));
    round.respawn(0);
    const Vec3 spot = round.car(0).position();
    RoundConfig config = a_round(Contest::Hill, 1);
    Round crowded(config);
    crowded.car(1).place({spot, {}});
    crowded.car(0).place(round.car(0).transform().moved({0.0, 4.0, 0.0}));
    crowded.world().step(kTickSeconds);

    crowded.respawn(0);

    CHECK(crowded.car(0).position().distance_to(crowded.car(1).position()) > 3.0);
    CHECK(crowded.take_jumps().size() == 1);
}

TEST_CASE("a car in the rig's way is put back behind the trailer") {
    Round round(a_round(Contest::Hill, 0));
    round.player().place(round.track().transform_at(10.0, 5.0).moved({0.0, 0.8, 0.0}));

    round.respawn(0);

    const double front = round.track().locate(round.rig()->front_bumper()).along;
    const double here = round.track().locate(round.player().position()).along;
    CHECK(wrap(front - here, round.track().lap_length()) > 26.0);
}

TEST_CASE("a wreck stays where it is") {
    Round round(a_round(Contest::Hill, 0));
    wreck(round.player());
    const Vec3 before = round.player().position();

    round.respawn(0);

    CHECK(round.player().position().distance_to(before) == 0.0);
}

TEST_CASE("the rig laps every circuit without folding up") {
    for (const Layout layout : {Layout::Oval, Layout::FigureEight, Layout::Road}) {
        for (const Paving paving : {Paving::Dirt, Paving::Paved, Paving::Snow}) {
            CAPTURE(static_cast<int>(layout));
            CAPTURE(static_cast<int>(paving));
            RoundConfig config = a_round(Contest::Hill, 0);
            config.layout = layout;
            config.paving = paving;
            Round round(config);
            round.player().place({{0.0, 0.8, 0.0}, {}});  // out of its way
            const double before = round.result().truck_laps;

            play(round, 60.0);

            CHECK(round.result().truck_laps - before > 0.6);
            CHECK(round.truck_driver()->recoveries() == 0);
        }
    }
}

TEST_CASE("bots finish a round of the hill") {
    // The idle player could never board, and the rules wait for the last car
    // alive to win, so it starts wrecked.
    Round round(a_round(Contest::Hill, 3, 11));
    wreck(round.player());

    for (int i = 0; i < 480 && !round.result().finished; ++i) {
        play(round, 1.0);
    }

    REQUIRE(round.result().finished);
    const bool bot_alive = round.car(1).alive() || round.car(2).alive() || round.car(3).alive();
    CHECK((round.result().winner > 0 || !bot_alive));
}

TEST_CASE("a host waits for its players, but not for ever") {
    RoundConfig config = a_round(Contest::Race, 0);
    config.mode = RoundConfig::Mode::Host;
    Round patient(config);
    Round ready(config);

    play(patient, 29.0);
    CHECK(patient.phase() == Phase::Waiting);
    play(patient, 2.0);
    CHECK(patient.phase() == Phase::Countdown);

    ready.set_everyone_ready(true);
    play(ready, 0.1);
    CHECK(ready.phase() == Phase::Countdown);
}

TEST_CASE("an empty or crowded entry list still makes a round") {
    RoundConfig config;
    CHECK(Round(config).car_count() == 1);

    CHECK(Round(a_round(Contest::Derby, 30)).car_count() == kMaxCars);
}

TEST_CASE("a jammed rig is straightened out where it stands, riders and all") {
    Round round(a_round(Contest::Hill, 0));
    round.player().place({{0.0, 0.8, 0.0}, {}});
    play(round, 5.0);
    Rig& rig = *round.rig();
    round.player().place(rig.trailer().transform() * Transform{{0.0, 1.0, 0.0}, {}});
    round.world().set_velocity(round.player().body(), rig.trailer().velocity(), {});
    play(round, 0.5);
    REQUIRE(rig.carries(round.player()));
    const double before = round.track().locate(rig.truck().position()).along;

    // Nothing can shift it for longer than the driver has patience.
    round.world().set_kinematic(rig.truck().body(), true);
    round.world().set_velocity(rig.truck().body(), {}, {});
    round.take_jumps();
    play(round, 7.0);

    CHECK(round.truck_driver()->recoveries() == 1);
    CHECK(round.take_jumps().size() == round.bodies().size());
    CHECK(std::fabs(to_degrees(rig.hitch_angle())) < 90.0);
    CHECK(std::fabs(wrapped_difference(round.track().locate(rig.truck().position()).along, before, round.track().lap_length())) < 5.0);
    CHECK(rig.is_over_deck(round.player().position()));
}
