// SPDX-License-Identifier: GPL-3.0-or-later
// The rules of the race and the derby, without any cars
// (game/tests/test_contest_rules.gd).
#include <doctest/doctest.h>

#include "dhsim/rules/contests.hpp"

using namespace dh::game;
using Ids = std::vector<int>;

TEST_CASE("the race winner is the first to finish every lap") {
    RaceRules race(2);

    race.update(0.1, {true, true, true}, {1.9, 1.99, 0.5});
    race.update(0.1, {true, true, true}, {1.98, 2.01, 0.6});
    race.update(0.1, {true, true, true}, {2.3, 2.1, 0.7});

    CHECK(race.order() == Ids{1, 0, 2});
    CHECK_FALSE(race.finished());
    CHECK(race.progress(2) == doctest::Approx(0.35));
}

TEST_CASE("cars over the line on the same tick are placed by distance") {
    RaceRules race(1);

    race.update(0.1, {true, true}, {1.01, 1.02});

    CHECK(race.finishers() == Ids{1, 0});
}

TEST_CASE("the race ends when everyone is home or wrecked") {
    RaceRules race(1);

    race.update(0.1, {true, false}, {1.01, 0.4});

    CHECK(race.finished());
    CHECK(race.has_finished(0));
    CHECK_FALSE(race.has_finished(1));
}

TEST_CASE("race stragglers run out of time") {
    RaceRules race(1);
    race.update(0.1, {true, true}, {1.01, 0.4});

    race.update(RaceRules::kGraceSeconds, {true, true}, {1.5, 0.9});

    CHECK(race.finished());
    CHECK(race.finishers() == Ids{0});
    CHECK(race.time_left() == 0.0);
}

TEST_CASE("a race with everyone wrecked has no finisher") {
    RaceRules race;

    race.update(0.1, {false, false}, {0.6, 0.4});

    CHECK(race.finished());
    CHECK(race.finishers().empty());
}

TEST_CASE("nothing changes after the race is over") {
    RaceRules race(1);
    race.update(0.1, {true}, {1.1});

    race.update(0.1, {true}, {0.2});

    CHECK(race.progress(0) == 1.0);
}

TEST_CASE("the last car running wins the derby") {
    DerbyRules derby(3);

    derby.update(0.1, {true, false, true}, {5, 0, 5});
    CHECK_FALSE(derby.finished());
    derby.update(0.1, {false, false, true}, {0, 0, 5});

    CHECK(derby.finished());
    CHECK(derby.order() == Ids{2, 0, 1});
}

TEST_CASE("the final crash goes to the car in better shape") {
    DerbyRules derby(2);

    derby.update(0.1, {false, false}, {120, 80});

    CHECK(derby.finished());
    CHECK(derby.order().front() == 0);
}

TEST_CASE("the derby puts out a car that never hits anyone") {
    DerbyRules derby(3);
    derby.update(DerbyRules::kHitSeconds - 5.0, {true, true, true}, {9, 9, 9});
    const bool warned = derby.is_warned(0);
    derby.note_hit(1);
    derby.note_hit(2);

    const Ids timed_out = derby.update(6.0, {true, true, true}, {9, 9, 9});

    CHECK(warned);
    CHECK_FALSE(derby.is_warned(1));
    CHECK(timed_out == Ids{0});
    CHECK(derby.is_out(0));
    CHECK_FALSE(derby.finished());
}

TEST_CASE("alone in the derby you run until the car dies") {
    DerbyRules derby(1);

    derby.update(0.1, {true}, {9});
    CHECK_FALSE(derby.finished());
    derby.update(0.1, {false}, {0});

    CHECK(derby.finished());
}

TEST_CASE("cars that don't exist are ignored") {
    DerbyRules derby(1);
    RaceRules race;

    derby.note_hit(-1);
    derby.note_hit(99);

    CHECK(derby.progress(99) == 1.0);
    CHECK(race.progress(-1) == 0.0);
}
