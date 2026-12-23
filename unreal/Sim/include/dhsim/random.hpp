// SPDX-License-Identifier: GPL-3.0-or-later
// Seeded randomness that gives the same numbers on every platform, so that a
// host and its clients agree on the starting grid. (std:: distributions don't
// promise that.)
#pragma once

#include <cstdint>
#include <utility>
#include <vector>

namespace dh::game {

// PCG32 (O'Neill), written from the published algorithm.
class Random {
public:
    explicit Random(std::uint64_t seed = 1);

    std::uint32_t next();
    double unit();  // [0, 1)
    double between(double low, double high) { return low + (high - low) * unit(); }
    int between_int(int low, int high);  // both ends included
    double side() { return unit() < 0.5 ? 1.0 : -1.0; }

    template <typename T>
    void shuffle(std::vector<T>& items) {
        for (std::size_t i = items.size(); i > 1; --i) {
            std::swap(items[i - 1], items[static_cast<std::size_t>(between_int(0, static_cast<int>(i) - 1))]);
        }
    }

private:
    std::uint64_t state_ = 0;
};

// Smooth noise, about -1 to 1, that wanders with `x` (one bump per unit).
class SmoothNoise {
public:
    explicit SmoothNoise(std::uint64_t seed) : seed_(seed) {}
    double at(double x) const;

private:
    double octave(double x, std::uint64_t salt) const;
    std::uint64_t seed_;
};

// A square of cloudy noise, 0 to 1, that tiles. Row by row.
std::vector<float> tiling_noise(int size, int cells, int octaves, std::uint64_t seed);

}  // namespace dh::game
