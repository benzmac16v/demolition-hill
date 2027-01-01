// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <cmath>
#include <cstdint>
#include <vector>

#include "dh/track/ground_cover.hpp"

using namespace dh::track;

namespace {

constexpr double kReach = 9.5;

std::vector<std::uint8_t> bumps() {
    std::vector<std::uint8_t> pixels(static_cast<std::size_t>(GroundCover::kNoiseSize) * GroundCover::kNoiseSize);
    for (std::size_t i = 0; i < pixels.size(); ++i) {
        const double x = static_cast<double>(i % GroundCover::kNoiseSize) / 20.0;
        const double y = static_cast<double>(i / GroundCover::kNoiseSize) / 20.0;
        pixels[i] = static_cast<std::uint8_t>(127.0 + 60.0 * std::sin(x) * std::cos(y));
    }
    return pixels;
}

GroundCover round_the_oval() {
    GroundCover cover;
    const auto pixels = bumps();
    REQUIRE(cover.set_noise(pixels.data(), pixels.size()));
    cover.set_track(TrackPath(), kReach);
    return cover;
}

constexpr GroundCover::Area kField{-80.0, -110.0, 160.0, 220.0};

}  // namespace

TEST_CASE("ground cover keeps off the track and its walls") {
    const TrackPath path;
    for (const auto& bed : round_the_oval().grow(kField, 32.0, false)) {
        REQUIRE(bed.plants.size() % 16 == 0);
        for (std::size_t i = 0; i < bed.plants.size(); i += 16) {
            const Spot spot = path.locate(bed.x + bed.plants[i + 3], bed.z + bed.plants[i + 11]);
            REQUIRE(std::abs(spot.lateral) >= kReach);
        }
    }
}

TEST_CASE("ground cover comes out the same every time and grows every kind") {
    const GroundCover cover = round_the_oval();
    const auto once = cover.grow(kField, 32.0, false);
    const auto again = cover.grow(kField, 32.0, false);
    REQUIRE(once.size() == again.size());
    std::vector<std::size_t> counts(GroundCover::kKinds);
    for (std::size_t i = 0; i < once.size(); ++i) {
        CHECK(once[i].plants == again[i].plants);
        counts[once[i].kind] += once[i].plants.size() / 16;
    }
    for (const std::size_t count : counts) {
        CHECK(count > 0);
    }
}

TEST_CASE("ground cover in snow is a few stalks") {
    std::size_t stalks = 0;
    for (const auto& bed : round_the_oval().grow(kField, 48.0, true)) {
        CHECK(bed.kind == GroundCover::kNear);
        stalks += bed.plants.size() / 16;
    }
    CHECK(stalks > 100);
    CHECK(stalks < 20000);
}

TEST_CASE("ground cover thins out where it has been driven on") {
    GroundCover cover = round_the_oval();
    const auto before = cover.root(0.0, 0.0, 0.5);
    const std::vector<std::uint8_t> bare(20 * 20 * 3, 255);
    REQUIRE(cover.set_trodden(bare.data(), bare.size(), 20, 20, -5.0, -5.0, 0.5));
    const auto after = cover.root(0.0, 0.0, 0.5);
    REQUIRE(before);
    REQUIRE(after);
    CHECK(after->worn > before->worn + 1.0);
}

TEST_CASE("ground cover puts nothing tall where something lies") {
    GroundCover cover = round_the_oval();
    for (int x = -400; x < 400; ++x) {
        for (int z = -400; z < 400; ++z) {
            cover.cover(x, z);
        }
    }
    for (const auto& bed : cover.grow(kField, 32.0, false)) {
        CHECK(bed.kind != GroundCover::kDocks);
        CHECK(bed.kind != GroundCover::kNettles);
    }
}

TEST_CASE("ground cover turns down plans and noise of the wrong size") {
    GroundCover cover;
    const std::vector<std::uint8_t> few(12);
    CHECK_FALSE(cover.set_noise(few.data(), few.size()));
    CHECK_FALSE(cover.set_trodden(few.data(), few.size(), 20, 20, 0.0, 0.0, 0.5));
    CHECK_FALSE(cover.set_trodden(few.data(), few.size(), 2, 2, 0.0, 0.0, 0.0));
    CHECK(cover.grow(kField, 0.0, false).empty());
}
