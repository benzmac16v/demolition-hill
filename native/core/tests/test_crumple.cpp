// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>

#include "dh/damage/crumple.hpp"

using namespace dh::damage;

namespace {

struct Crash {
    double seconds = 0.0;
    double peak_g = 0.0;
    double rebound = 0.0;  // m/s
    double crush = 0.0;    // m
};

// A 1900 kg car driven square into a rigid wall at `speed`.
Crash into_wall(Crumple& car, double speed) {
    constexpr double kDt = 1.0 / 120.0;
    constexpr double kMass = 1900.0;
    Crash out;
    double x = 0.0;
    double v = speed;
    for (int i = 0; i < 240; ++i) {
        double force = 0.0;
        for (int node = 0; node < kNodesPerFace; ++node) {
            force += car.press(node, x, v);
        }
        if (force > 0.0) {
            out.seconds += kDt;
        }
        out.peak_g = std::max(out.peak_g, force / kMass / 9.81);
        v -= force / kMass * kDt;
        x += v * kDt;
    }
    out.rebound = -v;
    out.crush = car.dent(2);
    return out;
}

}  // namespace

TEST_CASE("a hard crash into a wall takes time and stays under 45 g") {
    Crumple car;
    const Crash crash = into_wall(car, 14.0);
    CHECK(crash.seconds > 0.06);
    CHECK(crash.seconds < 0.2);
    CHECK(crash.peak_g > 15.0);
    CHECK(crash.peak_g < 45.0);
}

TEST_CASE("a crushed car hardly bounces") {
    Crumple car;
    const Crash crash = into_wall(car, 12.0);
    CHECK(crash.rebound > 0.0);
    CHECK(crash.rebound < 12.0 * 0.25);
}

TEST_CASE("a harder crash crushes further, and the metal stays crushed") {
    Crumple soft, hard;
    into_wall(soft, 6.0);
    into_wall(hard, 12.0);
    CHECK(soft.dent(2) > 0.05);
    CHECK(hard.dent(2) > soft.dent(2) + 0.1);
}

TEST_CASE("a gentle push flexes the metal without denting it") {
    Crumple car;
    const double force = car.press(2, 0.01, 0.0);
    CHECK(force > 0.0);
    CHECK(car.dent(2) == doctest::Approx(0.0));
    CHECK(car.press(2, 0.0, 0.0) == doctest::Approx(0.0));
}

TEST_CASE("crushed metal pushes back from where it now is") {
    Crumple car;
    car.press(2, 0.4, 5.0);
    CHECK(car.press(2, 0.3, 0.0) == doctest::Approx(0.0));
    CHECK(car.press(2, 0.4, 0.0) > 0.0);
}

TEST_CASE("metal that may not yield keeps its shape") {
    Crumple car;
    CHECK(car.press(2, 0.4, 5.0, false) > 0.0);
    CHECK(car.dent(2) == doctest::Approx(0.0));
}

TEST_CASE("bad numbers never dent the car") {
    Crumple car;
    CHECK(car.press(0, std::numeric_limits<double>::quiet_NaN(), 1.0) == 0.0);
    CHECK(car.press(0, 0.2, std::numeric_limits<double>::infinity()) == 0.0);
    car.ensure_crushed(9, 1.0);
    car.ensure_crushed(kFaceFront, std::numeric_limits<double>::quiet_NaN());
    CHECK(car.dent(0) == doctest::Approx(0.0));
}

TEST_CASE("ensure_crushed catches a face up and never repairs it") {
    Crumple car;
    car.ensure_crushed(kFaceRear, 0.5);
    CHECK(car.crushed_share(kFaceRear) == doctest::Approx(0.5));
    car.ensure_crushed(kFaceRear, 0.1);
    CHECK(car.crushed_share(kFaceRear) == doctest::Approx(0.5));
    CHECK(car.crushed_share(kFaceFront) == doctest::Approx(0.0));
    car.reset();
    CHECK(car.crushed_share(kFaceRear) == doctest::Approx(0.0));
}

TEST_CASE("doors fold deeper than the metal beside the wheels") {
    Crumple car;
    const int door = car.nearest_node(kFaceLeft, 0.0);
    const int wheel = car.nearest_node(kFaceLeft, 1.4);
    car.press(door, 1.0, 5.0);
    car.press(wheel, 1.0, 5.0);
    CHECK(car.dent(door) > car.dent(wheel) + 0.1);
    CHECK(car.crushed_share(kFaceLeft) == doctest::Approx(1.0));

    Crumple copy;
    copy.ensure_crushed(kFaceLeft, 0.5);
    CHECK(copy.dent(door) == doctest::Approx(0.5 * (copy.depth(door) - copy.params().spring_back)));
    CHECK(copy.crushed_share(kFaceLeft) == doctest::Approx(0.5));
}

TEST_CASE("nodes ring the outline and find themselves again") {
    Crumple car;
    for (int node = 0; node < kCrumpleNodes; ++node) {
        double x = 0.0, z = 0.0;
        car.node_outline(node, x, z);
        CHECK(std::fabs(x) <= car.params().half_width);
        CHECK(std::fabs(z) <= car.params().half_length);
        const int face = Crumple::face_of(node);
        const bool end = face == kFaceFront || face == kFaceRear;
        CHECK(car.nearest_node(face, end ? x : z) == node);
    }
}

TEST_CASE("a segment enters the outline at the face it crosses") {
    Crumple car;
    const OutlineHit side = enter_outline(car, 3.0, 0.5, 0.0, 0.5);
    REQUIRE(side.hit);
    CHECK(side.face == kFaceRight);
    CHECK(side.along == doctest::Approx(0.5));
    CHECK(side.fraction == doctest::Approx(2.0 / 3.0));
    CHECK(enter_outline(car, 0.0, -4.0, 0.0, -1.0).face == kFaceFront);
}

TEST_CASE("a segment that misses, or starts inside, doesn't enter") {
    Crumple car;
    CHECK_FALSE(enter_outline(car, 3.0, 0.0, 1.5, 0.0).hit);
    CHECK_FALSE(enter_outline(car, 3.0, 3.0, 3.0, -3.0).hit);
    CHECK_FALSE(enter_outline(car, 0.0, 0.0, 3.0, 0.0).hit);
}

TEST_CASE("a dent lets a segment further in") {
    Crumple car;
    const double before = enter_outline(car, 0.0, -4.0, 0.0, -1.0).fraction;
    car.ensure_crushed(kFaceFront, 1.0);
    const double after = enter_outline(car, 0.0, -4.0, 0.0, -1.0).fraction;
    CHECK(after == doctest::Approx(before + (0.6 - 0.04) / 3.0));
}
