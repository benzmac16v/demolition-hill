// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/audio/engine_synth.hpp"

#include <algorithm>
#include <cmath>

namespace dh {

namespace {

constexpr double kPi = 3.14159265358979323846;
// Speed of sound in hot exhaust gas, m/s.
constexpr double kExhaustSoundSpeed = 480.0;
// Open-pipe-end reflection: inverted and lossy.
constexpr double kPipeReflection = -0.5;
// Overall level, set so a gutted V8 at redline and full throttle peaks just
// under the soft clipper (see tools/engine_render).
constexpr double kOutputGain = 4.0;
// Tailpipe radiation filter: 1 would be a pure differentiator.
constexpr double kRadiation = 0.985;

// Firing orders, as (cylinder, bank) in firing sequence. Cylinder numbers
// only matter for per-cylinder imbalance.
struct Firing {
    int cylinder;
    int bank;
};
// Cross-plane V8, GM numbering (odd cylinders left bank): 1-8-4-3-6-5-7-2.
// Each bank fires at 90/180/270/180 degree gaps.
constexpr Firing kV8[] = {{1, 0}, {8, 1}, {4, 1}, {3, 0}, {6, 1}, {5, 0}, {7, 0}, {2, 1}};
constexpr Firing kI6[] = {{1, 0}, {5, 0}, {3, 0}, {6, 0}, {2, 0}, {4, 0}};
constexpr Firing kI4[] = {{1, 0}, {3, 0}, {4, 0}, {2, 0}};

double smoothing(double seconds, double sample_rate) {
    return 1.0 - std::exp(-1.0 / (seconds * sample_rate));
}

}  // namespace

double EngineSynth::Biquad::process(double x) {
    const double y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
}

// RBJ audio-EQ-cookbook filters.
EngineSynth::Biquad EngineSynth::lowpass(double hz, double q, double sample_rate) {
    const double w = 2.0 * kPi * std::min(hz, sample_rate * 0.45) / sample_rate;
    const double alpha = std::sin(w) / (2.0 * q);
    const double c = std::cos(w);
    const double a0 = 1.0 + alpha;
    Biquad f;
    f.b0 = (1.0 - c) * 0.5 / a0;
    f.b1 = (1.0 - c) / a0;
    f.b2 = f.b0;
    f.a1 = -2.0 * c / a0;
    f.a2 = (1.0 - alpha) / a0;
    return f;
}

EngineSynth::Biquad EngineSynth::bandpass(double hz, double q, double sample_rate) {
    const double w = 2.0 * kPi * std::min(hz, sample_rate * 0.45) / sample_rate;
    const double alpha = std::sin(w) / (2.0 * q);
    const double c = std::cos(w);
    const double a0 = 1.0 + alpha;
    Biquad f;
    f.b0 = alpha / a0;
    f.b1 = 0.0;
    f.b2 = -alpha / a0;
    f.a1 = -2.0 * c / a0;
    f.a2 = (1.0 - alpha) / a0;
    return f;
}

EngineSynth::Biquad EngineSynth::highpass(double hz, double q, double sample_rate) {
    const double w = 2.0 * kPi * hz / sample_rate;
    const double alpha = std::sin(w) / (2.0 * q);
    const double c = std::cos(w);
    const double a0 = 1.0 + alpha;
    Biquad f;
    f.b0 = (1.0 + c) * 0.5 / a0;
    f.b1 = -(1.0 + c) / a0;
    f.b2 = f.b0;
    f.a1 = -2.0 * c / a0;
    f.a2 = (1.0 - alpha) / a0;
    return f;
}

EngineSynth::EngineSynth(const EngineVoice& voice, double sample_rate)
    : voice_(voice), sample_rate_(sample_rate > 1000.0 ? sample_rate : 44100.0) {
    rng_ = 0x9E3779B97F4A7C15ULL ^ (static_cast<std::uint64_t>(voice.seed) * 0xBF58476D1CE4E5B9ULL);
    if (rng_ == 0) {
        rng_ = 1;
    }
    const Firing* order = kV8;
    int count = 8;
    if (voice_.cylinders == 6) {
        order = kI6;
        count = 6;
    } else if (voice_.cylinders == 4) {
        order = kI4;
        count = 4;
    }
    voice_.cylinders = count;
    // Two banks reach the merge at different times; within a bank the header
    // runners differ a little too.
    const double bank_delay = std::max(0.0, voice_.bank_offset_ms) * 0.001;
    cylinder_gain_.assign(9, 1.0);
    for (int i = 0; i < count; ++i) {
        event_phase_.push_back(static_cast<double>(i) / count);
        event_cylinder_.push_back(order[i].cylinder);
        event_bank_delay_.push_back(order[i].bank == 1 ? bank_delay : 0.0);
    }
    for (int c = 1; c <= 8; ++c) {
        cylinder_gain_[static_cast<std::size_t>(c)] = std::clamp(1.0 + (0.1 + 0.22 * voice_.lope) * gauss(), 0.45, 1.5);
    }

    const double pipe_seconds = 2.0 * std::max(0.5, voice_.pipe_length_m) / kExhaustSoundSpeed;
    pipe_delay_ = pipe_seconds * sample_rate_;
    pipe_.assign(static_cast<std::size_t>(pipe_delay_) + 4, 0.0);

    muffler_a_ = lowpass(voice_.muffler_hz, 0.71, sample_rate_);
    muffler_b_ = lowpass(voice_.muffler_hz, 0.9, sample_rate_);
    // The muffler shell and tailpipe add a broad boom a few hundred hertz up.
    const double body_hz = voice_.body_hz > 0.0 ? voice_.body_hz : 110.0 + 160.0 * std::fmod(voice_.seed * 0.618, 1.0);
    body_ = bandpass(body_hz, 1.6, sample_rate_);
    rasp_band_ = bandpass(std::max(750.0, voice_.muffler_hz * 1.3), 0.8, sample_rate_);
    // Rounds off the very top; distance adds its own loss in the game.
    air_ = lowpass(voice_.brightness_hz, 0.71, sample_rate_);
    intake_band_ = bandpass(480.0, 1.2, sample_rate_);
    tick_band_ = bandpass(2600.0, 1.4, sample_rate_);
    dc_block_ = highpass(28.0, 0.71, sample_rate_);
}

double EngineSynth::noise() {
    // xorshift64*
    rng_ ^= rng_ >> 12;
    rng_ ^= rng_ << 25;
    rng_ ^= rng_ >> 27;
    const std::uint64_t r = rng_ * 0x2545F4914F6CDD1DULL;
    return static_cast<double>(r >> 11) * (2.0 / 9007199254740992.0) - 1.0;
}

double EngineSynth::gauss() {
    return (noise() + noise() + noise()) * 0.577;
}

void EngineSynth::fire(int cylinder, double extra_delay) {
    const double load = throttle_;
    const bool overrun = load < 0.06 && rpm_ > voice_.idle_rpm * 2.2;
    // Idle and light load are lumpy; at speed the combustion evens out.
    const double idle_share = std::clamp(1.0 - (rpm_ - voice_.idle_rpm) / 1500.0, 0.0, 1.0);
    const double jitter = 0.06 + (0.12 + 0.2 * voice_.lope) * idle_share + 0.2 * roughness_;
    double amp = cylinder_gain_[static_cast<std::size_t>(cylinder)] * (overrun ? 0.2 : 0.3 + 0.7 * load);
    amp *= std::max(0.2, 1.0 + jitter * gauss());
    const double misfire_chance = 0.002 + 0.09 * roughness_ * roughness_;
    if (noise() * 0.5 + 0.5 < misfire_chance) {
        amp *= 0.08;
    }
    if (overrun && noise() * 0.5 + 0.5 < 0.005 * (0.4 + voice_.rasp)) {
        crackle_ = 1.0;
    }
    Pulse& p = pulses_[static_cast<std::size_t>(pulse_cursor_)];
    p.age = -extra_delay;
    // The valve cracks open in a fraction of a millisecond; blowdown lasts
    // about 30 crank degrees.
    p.attack = 0.00025 + 0.12 / std::max(rpm_, 100.0);
    p.decay = std::clamp(5.0 / std::max(rpm_, 100.0), 0.0009, 0.009);
    p.amp = amp;
    p.noise = 0.3 + 0.2 * idle_share + 0.1 * load;
    tick_ = std::max(tick_, 0.5 + 0.5 * (noise() * 0.5 + 0.5));
    pulse_cursor_ = (pulse_cursor_ + 1) % static_cast<int>(pulses_.size());
    // Timing jitter for the next firing, as a fraction of the firing gap.
    jitter_phase_ = (0.01 + (0.03 + 0.05 * voice_.lope) * idle_share + 0.04 * roughness_) * gauss();
}

void EngineSynth::render(float* out, int frames) {
    const double dt = 1.0 / sample_rate_;
    const double k_rpm = smoothing(0.035, sample_rate_);
    const double k_throttle = smoothing(0.05, sample_rate_);
    const int count = voice_.cylinders;
    const int pipe_size = static_cast<int>(pipe_.size());
    for (int n = 0; n < frames; ++n) {
        rpm_ += (std::clamp(target_rpm_, 0.0, voice_.redline_rpm * 1.15) - rpm_) * k_rpm;
        throttle_ += (std::clamp(target_throttle_, 0.0, 1.0) - throttle_) * k_throttle;
        const bool running = rpm_ > 100.0;

        // Advance the crank; fire each cylinder as its slot (plus jitter)
        // passes. One engine cycle is two crank revolutions.
        if (running) {
            // A big cam can't hold a steady idle: the revs hunt up and down.
            lope_phase_ += 1.7 * dt;
            lope_phase_ -= std::floor(lope_phase_);
            const double near_idle = std::clamp(1.0 - (rpm_ - voice_.idle_rpm) / 900.0, 0.0, 1.0);
            const double hunt = 1.0 + 0.14 * voice_.lope * near_idle * std::sin(2.0 * kPi * lope_phase_);
            cycle_ += rpm_ * hunt / 120.0 * dt;
            const double slot = cycle_ * count;
            const double next = static_cast<double>(next_event_) + jitter_phase_;
            if (slot >= next) {
                const int i = next_event_ % count;
                fire(event_cylinder_[static_cast<std::size_t>(i)], event_bank_delay_[static_cast<std::size_t>(i)]);
                ++next_event_;
                if (next_event_ >= count * 1024) {
                    // Keep the counters small; cycle_ and next_event_ shift together.
                    next_event_ -= count * 1024;
                    cycle_ -= 1024.0;
                }
            }
        }

        // Sum the live pulses (gamma-shaped blowdown, with combustion noise).
        double source = 0.0;
        double envelope = 0.0;
        for (Pulse& p : pulses_) {
            if (p.amp == 0.0) {
                continue;
            }
            p.age += dt;
            if (p.age < 0.0) {
                continue;
            }
            if (p.age > p.decay * 9.0) {
                p.amp = 0.0;
                continue;
            }
            const double shape = p.amp * (1.0 - std::exp(-p.age / p.attack)) * std::exp(-p.age / p.decay);
            envelope += shape;
            source += shape * (1.0 - p.noise + p.noise * noise());
        }

        // Pipe: delay line with a lossy, inverted open-end reflection.
        const double read_pos = static_cast<double>(pipe_write_) - pipe_delay_;
        double rp = read_pos < 0.0 ? read_pos + pipe_size : read_pos;
        const int i0 = static_cast<int>(rp);
        const double frac = rp - i0;
        const double delayed = pipe_[static_cast<std::size_t>(i0 % pipe_size)] * (1.0 - frac) +
                               pipe_[static_cast<std::size_t>((i0 + 1) % pipe_size)] * frac;
        reflect_lp_ += (delayed - reflect_lp_) * 0.45;
        const double in_pipe = source + kPipeReflection * reflect_lp_;
        pipe_[static_cast<std::size_t>(pipe_write_)] = in_pipe;
        pipe_write_ = (pipe_write_ + 1) % pipe_size;

        // Muffler with its shell boom and leaks, then radiation from the open
        // tailpipe (mostly d/dt).
        double muffled = muffler_b_.process(muffler_a_.process(in_pipe));
        muffled += 0.9 * body_.process(muffled);
        muffled += voice_.rasp * 0.2 * rasp_band_.process(in_pipe);
        double y = (muffled - kRadiation * radiated_prev_) * 6.0;
        radiated_prev_ = muffled;

        // Intake roar under load, breathing with the firing pulses.
        const double rpm_share = std::clamp(rpm_ / voice_.redline_rpm, 0.0, 1.2);
        noise_lp_ += (noise() - noise_lp_) * 0.5;
        y += intake_band_.process(noise_lp_) * throttle_ * rpm_share * (0.03 + 0.12 * envelope);

        // Valvetrain tick, one per firing, brighter than everything else.
        if (tick_ > 0.001) {
            y += tick_band_.process(noise()) * tick_ * (0.02 + 0.03 * rpm_share) * (0.6 + 6.0 * voice_.clatter) * (1.0 + 1.5 * (1.0 - std::min(1.0, rpm_share * 4.0)));
            tick_ *= 0.9;
        }

        // Overrun crackle: a short, bright burst.
        if (crackle_ > 0.001) {
            y += crackle_ * 0.5 * noise();
            crackle_ *= 0.9965;
        }

        // Exhaust notes fall away steeply towards idle; lift the bottom so a
        // waiting grid still rumbles.
        const double idle_lift = 1.0 + 0.9 * std::clamp(1.0 - (rpm_ - voice_.idle_rpm) / 1800.0, 0.0, 1.0);
        y = air_.process(dc_block_.process(y)) * kOutputGain * idle_lift;
        out[n] = static_cast<float>(std::tanh(y));
    }
}

}  // namespace dh
