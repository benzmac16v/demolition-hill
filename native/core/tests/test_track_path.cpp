// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>

#include "dh/track/track_path.hpp"

using namespace dh::track;

namespace {

constexpr double kPi = 3.14159265358979323846;

// Two loops joined by straights that cross at 90 degrees at the origin.
TrackPath figure_eight(double bank = 0.0) {
    const double r = 30.0;
    const double loop = 1.5 * kPi * r;
    const double h = std::sqrt(0.5) * r;
    TrackPath path;
    REQUIRE(path.set({-h, h}, -kPi / 4.0, {{2 * r, 0.0}, {loop, 1 / r}, {2 * r, 0.0}, {loop, -1 / r}}, 16.0, bank));
    return path;
}

TrackPath banked_oval() {
    TrackPath path;
    const double turn = kPi * 32.0;
    REQUIRE(path.set({32.0, 50.0}, 0.0, {{100.0, 0.0}, {turn, 1 / 32.0}, {100.0, 0.0}, {turn, 1 / 32.0}}, 18.0, 0.17));
    return path;
}

}  // namespace

TEST_SUITE("track path") {
    TEST_CASE("a path that doesn't close is refused and changes nothing") {
        TrackPath path;
        const double before = path.lap();

        CHECK_FALSE(path.set({0, 0}, 0.0, {{100.0, 0.0}, {50.0, 0.1}}, 18.0, 0.0));
        CHECK_FALSE(path.set({0, 0}, 0.0, {}, 18.0, 0.0));

        CHECK(path.lap() == doctest::Approx(before));
    }

    TEST_CASE("locate undoes point all the way round, left turns and right") {
        const TrackPath path = figure_eight();
        double worst = 0.0;

        for (double d = 0.5; d < path.lap(); d += 3.7) {
            for (const double lateral : {-7.0, 0.0, 7.0}) {
                const Point p = path.point(d, lateral);
                const Spot s = path.locate(p.x, p.z, d);
                worst = std::max(worst, std::fabs(std::remainder(s.along - d, path.lap())) + std::fabs(s.lateral - lateral));
            }
        }

        CHECK(worst < 1e-6);
    }

    TEST_CASE("positive lateral is on the driver's right") {
        const TrackPath path = figure_eight();

        for (double d = 1.0; d < path.lap(); d += 11.0) {
            const Point here = path.point(d, 0.0);
            const Point right = path.point(d, 1.0);
            const Point f = path.direction(d);

            CHECK((right.x - here.x) * -f.z + (right.z - here.z) * f.x == doctest::Approx(1.0));
        }
    }

    TEST_CASE("a car keeps its stretch through the crossing and leaves it once well away") {
        const TrackPath path = figure_eight();
        double along = 5.0;

        for (double d = 5.0; d < 55.0; d += 0.5) {
            const Point p = path.point(d, 5.0);
            along = path.locate(p.x, p.z, along).along;
            CHECK(along == doctest::Approx(d));
        }

        const Point elsewhere = path.point(0.8 * path.lap(), 0.0);
        CHECK(path.locate(elsewhere.x, elsewhere.z, along).along == doctest::Approx(0.8 * path.lap()));
    }

    TEST_CASE("only a crossing has another stretch close by") {
        const TrackPath path = figure_eight();
        Spot other;

        CHECK(path.other_stretch(0.0, 0.0, 30.0, other) == doctest::Approx(0.0).epsilon(1e-6));
        const Point loop = path.point(120.0, 0.0);
        CHECK(path.other_stretch(loop.x, loop.z, 120.0, other) > 20.0);
    }

    TEST_CASE("encloses both loops but not the outside") {
        const TrackPath path = figure_eight();
        const double centre = 30.0 * std::sqrt(2.0);

        CHECK(path.encloses(centre, 0.0) != path.encloses(0.0, centre));
        CHECK_FALSE(path.encloses(200.0, 0.0));
        CHECK(TrackPath().encloses(0.0, 0.0));
    }

    TEST_CASE("banking raises the outside of the turns and leaves the straights level") {
        const TrackPath path = banked_oval();
        const double mid_turn = 100.0 + 0.5 * kPi * 32.0;

        CHECK(path.height(50.0, 9.0) == doctest::Approx(0.0));
        CHECK(path.height(mid_turn, -9.0) == doctest::Approx(0.0));
        CHECK(path.height(mid_turn, 9.0) == doctest::Approx(18.0 * std::tan(0.17)));
        CHECK(path.height(mid_turn, 9.9) == doctest::Approx(path.height(mid_turn, 9.0)));  // the wall's footing
        CHECK(path.height(mid_turn, 20.0) == doctest::Approx(0.0));
    }

    TEST_CASE("banking comes in without a bump") {
        const TrackPath path = banked_oval();
        double steepest_change = 0.0;
        const double step = 1.0;

        for (double d = 0.0; d < path.lap(); d += step) {
            const double bend = path.height(d - step, 9.0) - 2.0 * path.height(d, 9.0) + path.height(d + step, 9.0);
            steepest_change = std::max(steepest_change, std::fabs(bend));
        }

        CHECK(steepest_change < 0.05);
    }

    TEST_CASE("right turns bank the other way") {
        const TrackPath path = figure_eight(0.1);
        const double right_turn = path.lap() - 60.0;

        CHECK(path.curvature(right_turn) < 0.0);
        CHECK(path.height(right_turn, -8.0) > 1.0);
        CHECK(path.height(right_turn, 8.0) == doctest::Approx(0.0));
    }

    TEST_CASE("speed limit is the turn's in a turn, higher up the straight, higher with banking") {
        const TrackPath flat;
        const TrackPath banked = banked_oval();
        const double turn = 120.0;

        CHECK(flat.speed_limit(turn, 0.0, 0.5, 4.0) == doctest::Approx(std::sqrt(0.5 * 9.81 * 32.0)));
        CHECK(flat.speed_limit(60.0, 0.0, 0.5, 4.0) > flat.speed_limit(90.0, 0.0, 0.5, 4.0));
        CHECK(flat.speed_limit(turn, 6.0, 0.5, 4.0) > flat.speed_limit(turn, 0.0, 0.5, 4.0));
        CHECK(banked.speed_limit(turn, 0.0, 0.5, 4.0) > flat.speed_limit(turn, 0.0, 0.5, 4.0) * 1.08);
    }

    TEST_CASE("distance to the next turn wraps round the lap") {
        const TrackPath path;

        CHECK(path.distance_to_turn(40.0) == doctest::Approx(60.0));
        CHECK(path.distance_to_turn(150.0) == doctest::Approx(0.0));
        CHECK(path.distance_to_turn(-10.0) == doctest::Approx(0.0));
    }
}
