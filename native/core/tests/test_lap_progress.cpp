// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <limits>

#include "dh/lap_progress.hpp"

namespace {

// Drives a tracker forward from `start` to `end` laps in small steps, the way
// a physics tick would.
dh::LapProgress driven_from_to(double start, double end, double step = 0.01) {
    dh::LapProgress progress;
    progress.reset(start);
    for (double t = start; t < end; t += step) {
        progress.update(t);
    }
    progress.update(end);
    return progress;
}

}  // namespace

TEST_SUITE("LapProgress") {
    TEST_CASE("update across the start line counts a completed lap") {
        // Arrange
        dh::LapProgress progress;
        progress.reset(0.95);

        // Act
        progress.update(0.05);

        // Assert
        CHECK(progress.total() == doctest::Approx(1.05));
        CHECK(progress.completed_laps() == 1);
    }

    TEST_CASE("update backwards across the start line takes the lap away") {
        dh::LapProgress progress;
        progress.reset(1.02);

        progress.update(0.98);

        CHECK(progress.total() == doctest::Approx(0.98));
        CHECK(progress.completed_laps() == 0);
    }

    TEST_CASE("many small forward steps accumulate whole laps") {
        const dh::LapProgress progress = driven_from_to(0.0, 3.25);

        CHECK(progress.total() == doctest::Approx(3.25));
        CHECK(progress.completed_laps() == 3);
    }

    TEST_CASE("start behind the line reports negative completed laps") {
        dh::LapProgress progress;
        progress.reset(-0.05);

        progress.update(0.97);

        CHECK(progress.total() == doctest::Approx(-0.03));
        CHECK(progress.completed_laps() == -1);
    }

    TEST_CASE("fraction of exactly one is the same point as zero") {
        dh::LapProgress progress;
        progress.reset(0.99);

        progress.update(1.0);

        CHECK(progress.total() == doctest::Approx(1.0));
    }

    TEST_CASE("non-finite update is rejected and state is unchanged") {
        dh::LapProgress progress;
        progress.reset(0.4);

        const bool nan_ok = progress.update(std::numeric_limits<double>::quiet_NaN());
        const bool inf_ok = progress.update(std::numeric_limits<double>::infinity());

        CHECK_FALSE(nan_ok);
        CHECK_FALSE(inf_ok);
        CHECK(progress.total() == doctest::Approx(0.4));
    }

    TEST_CASE("non-finite reset is rejected and state is unchanged") {
        dh::LapProgress progress;
        progress.reset(2.5);

        const bool ok = progress.reset(-std::numeric_limits<double>::infinity());

        CHECK_FALSE(ok);
        CHECK(progress.total() == doctest::Approx(2.5));
    }
}

TEST_SUITE("is_lapped") {
    TEST_CASE("car less than a lap behind the truck is on the lead lap") {
        CHECK_FALSE(dh::is_lapped(2.1, 3.05));
    }

    TEST_CASE("car exactly a lap behind the truck is lapped") {
        CHECK(dh::is_lapped(2.25, 3.25));
    }

    TEST_CASE("lapped car that passes the truck is back on the lead lap") {
        // Arrange: truck has lapped the car.
        const double truck = 4.30;
        CHECK(dh::is_lapped(3.20, truck));

        // Act: car catches and passes the truck's front bumper.
        const double car_after_pass = 3.31;

        // Assert
        CHECK_FALSE(dh::is_lapped(car_after_pass, truck));
    }

    TEST_CASE("car ahead of the truck is never lapped") {
        CHECK_FALSE(dh::is_lapped(5.0, 4.0));
    }

    TEST_CASE("cutting across to another part of the track gains nothing") {
        dh::LapProgress progress;
        progress.reset(1.2);

        // Turns off at a crossing onto the other half of the lap, drives on...
        for (double at = 0.7; at < 1.19; at += 0.01) progress.update(at);
        CHECK(progress.total() == doctest::Approx(1.2).epsilon(0.02));

        // ...and picks its lap up again where it left off.
        for (double at = 0.2; at < 0.5; at += 0.01) progress.update(at);
        CHECK(progress.total() == doctest::Approx(1.49));
    }
}
