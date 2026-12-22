// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>

#include "dh/audio/engine_synth.hpp"

namespace {

constexpr double kRate = 44100.0;
constexpr double kPi = 3.14159265358979323846;

// Renders `seconds` of steady running after a one-second settle.
std::vector<float> steady(dh::EngineVoice voice, double rpm, double throttle, double seconds) {
    dh::EngineSynth synth(voice, kRate);
    synth.set_rpm(rpm);
    synth.set_throttle(throttle);
    std::vector<float> settle(static_cast<std::size_t>(kRate));
    synth.render(settle.data(), static_cast<int>(settle.size()));
    std::vector<float> out(static_cast<std::size_t>(kRate * seconds));
    synth.render(out.data(), static_cast<int>(out.size()));
    return out;
}

double rms(const std::vector<float>& x) {
    double sum = 0.0;
    for (float v : x) {
        sum += static_cast<double>(v) * v;
    }
    return std::sqrt(sum / static_cast<double>(x.size()));
}

// Power at one frequency (Goertzel), normalised by length.
double power_at(const std::vector<float>& x, double hz) {
    const double coeff = 2.0 * std::cos(2.0 * kPi * hz / kRate);
    double s1 = 0.0, s2 = 0.0;
    for (float v : x) {
        const double s0 = v + coeff * s1 - s2;
        s2 = s1;
        s1 = s0;
    }
    const double p = s1 * s1 + s2 * s2 - coeff * s1 * s2;
    return p / (static_cast<double>(x.size()) * static_cast<double>(x.size()));
}

// Average power in a narrow band, so jitter-smeared peaks still count.
double band_power(const std::vector<float>& x, double hz) {
    double sum = 0.0;
    for (int i = -2; i <= 2; ++i) {
        sum += power_at(x, hz * (1.0 + 0.01 * i));
    }
    return sum / 5.0;
}

}  // namespace

TEST_SUITE("EngineSynth") {
    TEST_CASE("full-throttle pull to redline stays finite and within full scale") {
        // Arrange
        dh::EngineVoice voice;
        voice.muffler_hz = 2600.0;
        voice.rasp = 1.0;
        dh::EngineSynth synth(voice, kRate);
        std::vector<float> block(512);
        bool bounded = true;

        // Act
        for (int i = 0; i < 400; ++i) {
            synth.set_rpm(700.0 + 4300.0 * i / 400.0);
            synth.set_throttle(1.0);
            synth.render(block.data(), static_cast<int>(block.size()));
            for (float v : block) {
                bounded = bounded && std::isfinite(v) && std::fabs(v) <= 1.0f;
            }
        }

        // Assert
        CHECK(bounded);
    }

    TEST_CASE("same voice renders identically and a different seed does not") {
        // Arrange
        dh::EngineVoice a;
        dh::EngineVoice b;
        b.seed = 2;

        // Act
        const auto first = steady(a, 900.0, 0.2, 0.5);
        const auto again = steady(a, 900.0, 0.2, 0.5);
        const auto other = steady(b, 900.0, 0.2, 0.5);

        // Assert
        CHECK(first == again);
        CHECK(first != other);
    }

    TEST_CASE("a stopped engine is silent") {
        // Arrange / Act
        const auto out = steady(dh::EngineVoice{}, 0.0, 0.0, 0.5);

        // Assert
        CHECK(rms(out) < 1e-4);
    }

    TEST_CASE("full throttle is louder than the overrun at the same rpm") {
        // Arrange / Act
        const auto on = steady(dh::EngineVoice{}, 3000.0, 1.0, 1.0);
        const auto off = steady(dh::EngineVoice{}, 3000.0, 0.0, 1.0);

        // Assert
        CHECK(rms(on) > rms(off) * 1.8);
    }

    TEST_CASE("energy sits at the firing frequency, not between engine orders") {
        // Arrange: a V8 at 1500 rpm fires 100 times a second.
        const auto out = steady(dh::EngineVoice{}, 1500.0, 0.5, 2.0);

        // Act
        const double firing = band_power(out, 100.0);
        const double between = band_power(out, 106.25);  // engine order 4.25: no V8 content

        // Assert
        CHECK(firing > between * 4.0);
    }

    TEST_CASE("the bank arrival offset adds half-order rumble") {
        // Arrange: same engine with and without the bank offset.
        dh::EngineVoice even;
        even.bank_offset_ms = 0.0;
        dh::EngineVoice offset;
        offset.bank_offset_ms = 1.2;

        // Act: the half orders either side of the firing frequency (engine
        // orders 3.5 and 4.5), relative to firing (order 4).
        const auto e = steady(even, 1500.0, 0.6, 3.0);
        const auto o = steady(offset, 1500.0, 0.6, 3.0);
        auto sidebands = [](const std::vector<float>& x) {
            return (band_power(x, 87.5) + band_power(x, 112.5)) / band_power(x, 100.0);
        };
        const double even_ratio = sidebands(e);
        const double offset_ratio = sidebands(o);

        // Assert
        CHECK(offset_ratio > even_ratio * 1.5);
    }

    TEST_CASE("a brighter voice carries more treble") {
        // Arrange
        dh::EngineVoice dull;
        dull.brightness_hz = 2500.0;
        dh::EngineVoice bright;
        bright.brightness_hz = 9000.0;

        // Act: share of the signal left after differencing is a treble measure.
        auto treble = [](const std::vector<float>& x) {
            std::vector<float> d(x.size() - 1);
            for (std::size_t i = 0; i + 1 < x.size(); ++i) {
                d[i] = x[i + 1] - x[i];
            }
            return rms(d) / rms(x);
        };

        // Assert
        CHECK(treble(steady(bright, 2500.0, 0.8, 1.0)) > treble(steady(dull, 2500.0, 0.8, 1.0)) * 1.1);
    }

    TEST_CASE("a lopey cam makes the idle uneven") {
        // Arrange
        dh::EngineVoice smooth;
        smooth.lope = 0.0;
        dh::EngineVoice lopey;
        lopey.lope = 1.0;

        // Act: spread of loudness over tenth-of-a-second windows.
        auto spread = [](const std::vector<float>& x) {
            const std::size_t w = static_cast<std::size_t>(kRate * 0.1);
            double sum = 0.0, squares = 0.0;
            int n = 0;
            for (std::size_t at = 0; at + w <= x.size(); at += w, ++n) {
                const double r = rms({x.begin() + static_cast<std::ptrdiff_t>(at), x.begin() + static_cast<std::ptrdiff_t>(at + w)});
                sum += r;
                squares += r * r;
            }
            const double mean = sum / n;
            return std::sqrt(std::max(0.0, squares / n - mean * mean)) / mean;
        };

        // Assert
        CHECK(spread(steady(lopey, 700.0, 0.1, 6.0)) > spread(steady(smooth, 700.0, 0.1, 6.0)) * 1.2);
    }
}
