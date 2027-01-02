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
        voice.muffler_ratio = 1.0;
        voice.muffler_hz = 6000.0;
        voice.leak = 1.0;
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

    TEST_CASE("a V8 rumbles below its firing note and a six doesn't") {
        // Arrange: both fire 100 times a second.
        dh::EngineVoice eight;
        dh::EngineVoice six;
        six.cylinders = 6;

        // Act: orders 1.5 to 3.5 of the V8 come from each bank firing unevenly.
        // The six fires evenly into one pipe.
        const auto v8 = steady(eight, 1500.0, 0.6, 3.0);
        const auto i6 = steady(six, 2000.0, 0.6, 3.0);
        auto below = [](const std::vector<float>& x, double order_hz, int from, int to) {
            double sum = 0.0;
            for (int half = from; half <= to; ++half) {
                sum += band_power(x, order_hz * half);
            }
            return sum / band_power(x, 100.0);
        };

        // Assert
        CHECK(below(v8, 12.5, 3, 7) > below(i6, 100.0 / 6.0, 2, 5) * 2.0);
    }

    TEST_CASE("most of a V8's power is below 500 Hz, as in recordings") {
        // Arrange / Act
        for (const double rpm : {750.0, 2200.0, 3800.0}) {
            const auto x = steady(dh::EngineVoice{}, rpm, rpm / 3800.0, 1.0);
            double low = 0.0, high = 0.0;
            for (double hz = 25.0; hz < 5000.0; hz += 5.0) {
                (hz < 500.0 ? low : high) += power_at(x, hz);
            }

            // Assert
            CHECK(low > high * 2.0);
        }
    }

    TEST_CASE("a wrecked engine loses cylinders and limps") {
        // Arrange: a six, whose healthy firing is even.
        dh::EngineVoice six;
        six.cylinders = 6;
        dh::EngineSynth synth(six, kRate);
        synth.set_rpm(2000.0);
        synth.set_throttle(0.6);
        synth.set_roughness(1.0);
        std::vector<float> limping(static_cast<std::size_t>(kRate * 3.0));

        // Act: missing beats show up at the first few half orders.
        synth.render(limping.data(), static_cast<int>(limping.size()));
        const auto healthy = steady(six, 2000.0, 0.6, 3.0);
        auto limp = [](const std::vector<float>& x) {
            return (band_power(x, 33.3) + band_power(x, 50.0)) / band_power(x, 100.0);
        };

        // Assert
        CHECK(limp(limping) > limp(healthy) * 1.5);
    }

    TEST_CASE("a killed engine winds down instead of stopping dead") {
        // Arrange
        dh::EngineSynth synth(dh::EngineVoice{}, kRate);
        std::vector<float> second(static_cast<std::size_t>(kRate));
        synth.set_rpm(2500.0);
        synth.set_throttle(0.5);
        synth.render(second.data(), static_cast<int>(second.size()));

        // Act
        synth.set_rpm(0.0);
        std::vector<float> tenth(static_cast<std::size_t>(kRate * 0.3));
        synth.render(tenth.data(), static_cast<int>(tenth.size()));
        const double just_after = rms(tenth);
        for (int i = 0; i < 4; ++i) {
            synth.render(second.data(), static_cast<int>(second.size()));
        }

        // Assert
        CHECK(just_after > 0.01);
        CHECK(rms(second) < 1e-3);
    }

    TEST_CASE("gear whine sounds at the pitch it is given") {
        // Arrange
        dh::EngineSynth synth(dh::EngineVoice{}, kRate);
        synth.set_rpm(1500.0);
        synth.set_whine(777.0, 1.0);
        std::vector<float> x(static_cast<std::size_t>(kRate * 2.0));

        // Act
        synth.render(x.data(), static_cast<int>(x.size()));
        synth.render(x.data(), static_cast<int>(x.size()));

        // Assert
        CHECK(power_at(x, 777.0) > power_at(x, 730.0) * 100.0);
    }

    TEST_CASE("an open pipe carries more treble than a muffled one") {
        // Arrange
        dh::EngineVoice dull;
        dull.muffler_hz = 400.0;
        dh::EngineVoice bright;
        bright.muffler_ratio = 1.0;
        bright.muffler_hz = 6000.0;

        // Act: the share of power between 1 and 4 kHz.
        auto treble = [](const std::vector<float>& x) {
            double low = 0.0, high = 0.0;
            for (double hz = 25.0; hz < 4000.0; hz += 5.0) {
                (hz < 1000.0 ? low : high) += power_at(x, hz);
            }
            return high / low;
        };

        // Assert
        CHECK(treble(steady(bright, 2500.0, 0.8, 1.0)) > treble(steady(dull, 2500.0, 0.8, 1.0)) * 1.5);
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

    TEST_CASE("a five fires five times in two turns") {
        // Arrange: at 1500 rpm a five fires 62.5 times a second. A V8, which
        // it used to be taken for, would fire 100 times.
        dh::EngineVoice five;
        five.cylinders = 5;

        // Act
        const auto x = steady(five, 1500.0, 0.6, 3.0);

        // Assert
        CHECK(band_power(x, 62.5) > band_power(x, 100.0) * 2.0);
        CHECK(band_power(x, 62.5) > band_power(x, 70.0) * 4.0);
    }

    TEST_CASE("a diesel clatters at idle where a petrol engine only ticks") {
        // Arrange: the same quiet five, sparked or sprayed.
        dh::EngineVoice petrol;
        petrol.cylinders = 5;
        petrol.muffler_ratio = 5.0;
        petrol.muffler_hz = 550.0;
        petrol.lope = 0.0;
        petrol.clatter = 0.9;
        dh::EngineVoice diesel = petrol;
        diesel.diesel = 1.0;

        // Act: the share of power where metal rings, 300 Hz to 2 kHz.
        auto clatter = [](const std::vector<float>& x) {
            double low = 0.0, high = 0.0;
            for (double hz = 20.0; hz < 2000.0; hz += 2.0) {
                (hz < 300.0 ? low : high) += power_at(x, hz);
            }
            return high / low;
        };

        // Assert
        CHECK(clatter(steady(diesel, 750.0, 0.1, 2.0)) > clatter(steady(petrol, 750.0, 0.1, 2.0)) * 2.0);
    }
}
