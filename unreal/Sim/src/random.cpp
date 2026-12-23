// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/random.hpp"

#include <algorithm>
#include <cmath>

#include "dhsim/math.hpp"

namespace dh::game {
namespace {

std::uint64_t scramble(std::uint64_t v) {  // splitmix64
    v += 0x9E3779B97F4A7C15ULL;
    v = (v ^ (v >> 30)) * 0xBF58476D1CE4E5B9ULL;
    v = (v ^ (v >> 27)) * 0x94D049BB133111EBULL;
    return v ^ (v >> 31);
}

double fade(double t) {
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

int wrap_index(int i, int count) {
    const int r = i % count;
    return r < 0 ? r + count : r;
}

// Gradient noise on a grid of `cells` that repeats.
double cloud(double x, double y, int cells, std::uint64_t seed) {
    const int cx = static_cast<int>(std::floor(x));
    const int cy = static_cast<int>(std::floor(y));
    const double fx = x - cx;
    const double fy = y - cy;
    const auto corner = [&](int dx, int dy) {
        const auto ix = static_cast<std::uint64_t>(wrap_index(cx + dx, cells));
        const auto iy = static_cast<std::uint64_t>(wrap_index(cy + dy, cells));
        const double angle = static_cast<double>(scramble(seed ^ (ix * 73856093ULL + iy * 19349663ULL)) >> 11) * 0x1.0p-53 * 2.0 * kPi;
        return std::cos(angle) * (fx - dx) + std::sin(angle) * (fy - dy);
    };
    const double u = fade(fx);
    return mix(mix(corner(0, 0), corner(1, 0), u), mix(corner(0, 1), corner(1, 1), u), fade(fy));
}

}  // namespace

Random::Random(std::uint64_t seed) {
    next();
    state_ += seed;
    next();
}

std::uint32_t Random::next() {
    const std::uint64_t old = state_;
    state_ = old * 6364136223846793005ULL + 1442695040888963407ULL;
    const auto shifted = static_cast<std::uint32_t>(((old >> 18) ^ old) >> 27);
    const auto turn = static_cast<std::uint32_t>(old >> 59);
    return (shifted >> turn) | (shifted << ((32 - turn) & 31));
}

double Random::unit() {
    return static_cast<double>(next()) * 0x1.0p-32;
}

int Random::between_int(int low, int high) {
    if (high <= low) {
        return low;
    }
    const auto count = static_cast<std::uint64_t>(static_cast<std::int64_t>(high) - low + 1);
    return static_cast<int>(low + static_cast<std::int64_t>((next() * count) >> 32));
}

double SmoothNoise::octave(double x, std::uint64_t salt) const {
    const double cell = std::floor(x);
    const double t = x - cell;
    const auto slope = [&](double at) {
        const auto key = static_cast<std::uint64_t>(static_cast<std::int64_t>(at));
        return static_cast<double>(scramble(seed_ ^ salt ^ (key * 0x2545F4914F6CDD1DULL)) >> 11) * 0x1.0p-52 - 1.0;
    };
    return mix(slope(cell) * t, slope(cell + 1.0) * (t - 1.0), fade(t)) * 2.0;
}

double SmoothNoise::at(double x) const {
    double sum = 0.0;
    double weight = 1.0;
    double total = 0.0;
    double scale = 1.0;
    for (std::uint64_t i = 0; i < 3; ++i) {
        sum += weight * octave(x * scale + 0.37 * static_cast<double>(i), i * 7919);
        total += weight;
        weight *= 0.5;
        scale *= 2.0;
    }
    return std::clamp(1.7 * sum / total, -1.0, 1.0);
}

std::vector<float> tiling_noise(int size, int cells, int octaves, std::uint64_t seed) {
    std::vector<float> out(static_cast<std::size_t>(size) * static_cast<std::size_t>(size));
    float low = 1e9f;
    float high = -1e9f;
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            double sum = 0.0;
            double weight = 1.0;
            int grid = cells;
            for (int o = 0; o < octaves; ++o) {
                sum += weight * cloud(static_cast<double>(x) * grid / size, static_cast<double>(y) * grid / size, grid,
                                      seed + static_cast<std::uint64_t>(o));
                weight *= 0.5;
                grid *= 2;
            }
            const auto v = static_cast<float>(sum);
            out[static_cast<std::size_t>(y * size + x)] = v;
            low = std::min(low, v);
            high = std::max(high, v);
        }
    }
    for (float& v : out) {
        v = (v - low) / std::max(high - low, 1e-9f);
    }
    return out;
}

}  // namespace dh::game
