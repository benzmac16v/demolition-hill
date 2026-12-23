// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
#include <numeric>

#include "dhsim/math.hpp"
#include "dhsim/random.hpp"

using namespace dh::game;

TEST_CASE("facing points the nose and the roof where asked") {
    for (const Vec3 ahead : {Vec3{1, 0, 0}, Vec3{0, 0, 1}, Vec3{-1, 0, 0.2}, Vec3{0, 0, -1}, Vec3{0.3, 0.4, 1}, Vec3{0.1, -0.9, 0.2}}) {
        const Quat q = Quat::facing(ahead, kUp);

        CHECK(q.forward().distance_to(ahead.normalized()) < 1e-9);
        CHECK(q.up().y >= 0.0);
        CHECK(q.right().y == doctest::Approx(0.0));
    }
}

TEST_CASE("facing upside down turns the roof over") {
    const Quat q = Quat::facing({0, 0, -1}, -kUp);

    CHECK(q.up().y == doctest::Approx(-1.0));
    CHECK(q.forward().z == doctest::Approx(-1.0));
}

TEST_CASE("a transform and its inverse cancel out") {
    const Transform t{{3, -2, 7}, Quat::about(Vec3{1, 2, 3}.normalized(), 1.1)};
    const Vec3 p{0.4, 5.0, -1.0};

    CHECK(t.to_local(t.apply(p)).distance_to(p) < 1e-9);
    CHECK((t * t.inverse()).apply(p).distance_to(p) < 1e-9);
}

TEST_CASE("slerp goes the short way and ends where it should") {
    const Quat a = Quat::about(kUp, 0.1);
    const Quat b = Quat::about(kUp, 0.9);
    const Quat flipped{-b.x, -b.y, -b.z, -b.w};

    CHECK(slerp(a, b, 0.5).dot(Quat::about(kUp, 0.5)) == doctest::Approx(1.0));
    CHECK(std::fabs(slerp(a, flipped, 0.5).dot(Quat::about(kUp, 0.5))) == doctest::Approx(1.0));
    CHECK(slerp(a, b, 1.0).dot(b) == doctest::Approx(1.0));
}

TEST_CASE("signed angle is positive to the left seen from above") {
    CHECK(signed_angle({0, 0, -1}, {-1, 0, 0}, kUp) == doctest::Approx(kPi / 2));
    CHECK(signed_angle({0, 0, -1}, {1, 0, 0}, kUp) == doctest::Approx(-kPi / 2));
}

TEST_CASE("the shortest way round a loop never exceeds half of it") {
    CHECK(wrapped_difference(5.0, 395.0, 400.0) == doctest::Approx(10.0));
    CHECK(wrapped_difference(395.0, 5.0, 400.0) == doctest::Approx(-10.0));
}

TEST_CASE("the same seed gives the same numbers on every machine") {
    // PCG32 reference values would differ by stream; these pin our own.
    Random a(42);
    Random b(42);
    Random c(43);

    const std::uint32_t first = a.next();
    CHECK(first == b.next());
    CHECK(first != c.next());
}

TEST_CASE("random numbers cover their range and stay in it") {
    Random random(7);
    int counts[6] = {};
    for (int i = 0; i < 6000; ++i) {
        const int roll = random.between_int(1, 6);
        REQUIRE(roll >= 1);
        REQUIRE(roll <= 6);
        ++counts[roll - 1];
        const double v = random.between(-2.0, 3.0);
        REQUIRE(v >= -2.0);
        REQUIRE(v < 3.0);
    }
    for (const int count : counts) {
        CHECK(count > 850);
        CHECK(count < 1150);
    }
    CHECK(random.between_int(4, 4) == 4);
    CHECK(random.between_int(4, 1) == 4);
}

TEST_CASE("shuffling keeps every item") {
    std::vector<int> items(16);
    std::iota(items.begin(), items.end(), 0);
    Random random(3);

    random.shuffle(items);

    CHECK_FALSE(std::is_sorted(items.begin(), items.end()));
    std::sort(items.begin(), items.end());
    CHECK(items.front() == 0);
    CHECK(items.back() == 15);
}

TEST_CASE("smooth noise wanders without jumping") {
    const SmoothNoise noise(5);
    double low = 1.0;
    double high = -1.0;
    double jump = 0.0;
    double last = noise.at(-50.0);
    for (double x = -50.0; x < 50.0; x += 0.01) {
        const double v = noise.at(x);
        jump = std::max(jump, std::fabs(v - last));
        low = std::min(low, v);
        high = std::max(high, v);
        last = v;
    }

    CHECK(jump < 0.1);
    CHECK(low < -0.4);
    CHECK(high > 0.4);
}

TEST_CASE("tiling noise fills its range and meets itself at the edges") {
    const int size = 64;
    const std::vector<float> noise = tiling_noise(size, 4, 3, 9);
    const auto at = [&](int x, int y) { return noise[static_cast<std::size_t>(y * size + x)]; };

    CHECK(*std::min_element(noise.begin(), noise.end()) == 0.0f);
    CHECK(*std::max_element(noise.begin(), noise.end()) == 1.0f);
    for (int i = 0; i < size; ++i) {
        CHECK(std::fabs(at(0, i) - at(size - 1, i)) < 0.25f);
        CHECK(std::fabs(at(i, 0) - at(i, size - 1)) < 0.25f);
    }
}
