// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <vector>

#include "dh/rules/hill_rules.hpp"

using dh::rules::CarStatus;
using dh::rules::HillRules;

namespace {

// A car described relative to the truck: `lag` laps behind the truck's front
// bumper. A car riding the trailer has a small lag (~0.03) that stays fixed.
struct Car {
    int id;
    double lag;
    bool on_trailer;
    bool alive = true;
};

Car riding(int id, double lag = 0.03) { return {id, lag, true}; }
Car chasing(int id, double lag = 0.2) { return {id, lag, false}; }
Car dead(int id, double lag = 0.2, bool on_trailer = false) { return {id, lag, on_trailer, false}; }

// Advances the truck from `from` to `to` laps in exact 0.01-lap ticks.
void run_truck(HillRules& rules, double from, double to, const std::vector<Car>& cars) {
    const int steps = static_cast<int>((to - from) / 0.01 + 0.5);
    for (int i = 0; i <= steps; ++i) {
        const double t = steps == 0 ? from : from + (to - from) * i / steps;
        std::vector<CarStatus> status;
        for (const Car& c : cars) {
            status.push_back({c.id, c.alive, t - c.lag, c.on_trailer});
        }
        rules.update(t, status);
    }
}

}  // namespace

TEST_SUITE("HillRules") {
    TEST_CASE("riding the trailer for a full truck lap wins") {
        // Arrange
        HillRules rules;

        // Act: car 1 boards at truck 0.20 and rides until truck 1.20.
        run_truck(rules, 0.20, 1.20, {riding(1)});

        // Assert
        CHECK(rules.finished());
        CHECK(rules.winner() == 1);
        CHECK(rules.second() == -1);
    }

    TEST_CASE("hold progress tracks the truck's distance since boarding") {
        HillRules rules;

        run_truck(rules, 0.20, 0.70, {riding(1)});

        CHECK(rules.hold_progress(1) == doctest::Approx(0.5));
        CHECK_FALSE(rules.finished());
    }

    TEST_CASE("getting knocked off resets the hold") {
        HillRules rules;
        run_truck(rules, 0.0, 0.8, {riding(1)});

        run_truck(rules, 0.81, 0.85, {chasing(1)});
        run_truck(rules, 0.86, 1.5, {riding(1)});

        CHECK_FALSE(rules.finished());
        CHECK(rules.hold_progress(1) == doctest::Approx(0.64));
    }

    TEST_CASE("second car on the deck when the winner finishes takes second") {
        HillRules rules;
        run_truck(rules, 0.0, 0.4, {riding(1), chasing(2)});

        run_truck(rules, 0.41, 1.0, {riding(1), riding(2, 0.05)});

        CHECK(rules.finished());
        CHECK(rules.winner() == 1);
        CHECK(rules.second() == 2);
    }

    TEST_CASE("second car that fell off before the finish gets no placing") {
        HillRules rules;
        run_truck(rules, 0.0, 0.5, {riding(1), riding(2, 0.05)});

        run_truck(rules, 0.51, 1.0, {riding(1), chasing(2)});

        CHECK(rules.winner() == 1);
        CHECK(rules.second() == -1);
    }

    TEST_CASE("lapped car on the deck does not score") {
        HillRules rules;

        // Exactly one lap down while physically sitting on the deck.
        run_truck(rules, 2.0, 3.5, {riding(1, 1.0)});

        CHECK_FALSE(rules.finished());
        CHECK_FALSE(rules.is_holding(1));
    }

    TEST_CASE("unlapped car scores again once back on the lead lap") {
        HillRules rules;
        run_truck(rules, 2.0, 2.5, {riding(1, 1.0)});

        run_truck(rules, 2.51, 3.6, {riding(1, 0.03)});

        CHECK(rules.winner() == 1);
    }

    TEST_CASE("dead car does not score even on the deck") {
        HillRules rules;

        run_truck(rules, 0.0, 1.5, {dead(1, 0.03, true), chasing(2)});

        CHECK_FALSE(rules.finished());
        CHECK(rules.hold_progress(1) == 0.0);
    }

    TEST_CASE("round ends with no winner when every car is dead") {
        HillRules rules;

        run_truck(rules, 0.3, 0.3, {dead(1), dead(2)});

        CHECK(rules.finished());
        CHECK(rules.winner() == -1);
    }

    TEST_CASE("last survivor must still ride the trailer to win") {
        HillRules rules;

        run_truck(rules, 0.0, 3.0, {chasing(1), dead(2)});

        CHECK_FALSE(rules.finished());
    }

    TEST_CASE("results are frozen once the round is finished") {
        HillRules rules;
        run_truck(rules, 0.0, 1.0, {riding(1), chasing(2)});

        run_truck(rules, 1.01, 2.5, {chasing(1), riding(2)});

        CHECK(rules.winner() == 1);
        CHECK(rules.hold_progress(1) == 1.0);
    }

    TEST_CASE("reset starts a fresh round") {
        HillRules rules;
        run_truck(rules, 0.0, 1.0, {riding(1)});

        rules.reset();

        CHECK_FALSE(rules.finished());
        CHECK(rules.winner() == -1);
        CHECK(rules.hold_progress(1) == 0.0);
    }

    TEST_CASE("update with no cars changes nothing") {
        HillRules rules;

        rules.update(0.5, {});

        CHECK_FALSE(rules.finished());
    }

    TEST_CASE("a shortened ride wins sooner and counts what was already ridden") {
        HillRules rules;
        run_truck(rules, 0.0, 0.4, {riding(1)});

        rules.shorten(0.5);
        CHECK(rules.hold_progress(1) == doctest::Approx(0.8));
        rules.shorten(0.9);  // never longer again
        run_truck(rules, 0.41, 0.51, {riding(1)});

        CHECK(rules.finished());
        CHECK(rules.winner() == 1);
    }

    TEST_CASE("when time is called the longest ride wins") {
        HillRules rules;
        run_truck(rules, 0.0, 0.2, {riding(1), chasing(2)});
        run_truck(rules, 0.21, 0.4, {riding(1), riding(2)});

        rules.call_time();

        CHECK(rules.finished());
        CHECK(rules.winner() == 1);
        CHECK(rules.second() == 2);
    }

    TEST_CASE("when time is called on an empty trailer nobody wins") {
        HillRules rules;
        run_truck(rules, 0.0, 0.3, {chasing(1)});

        rules.call_time();

        CHECK(rules.finished());
        CHECK(rules.winner() == -1);
    }

    TEST_CASE("reset undoes a shortened ride") {
        HillRules rules;
        rules.shorten(0.2);
        rules.reset();

        run_truck(rules, 0.0, 0.5, {riding(1)});

        CHECK_FALSE(rules.finished());
    }
}
