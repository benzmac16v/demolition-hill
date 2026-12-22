// SPDX-License-Identifier: GPL-3.0-or-later
// Real-time engine sound synthesis, physically informed.
//
// A four-stroke engine's sound is a train of exhaust pulses, one per firing,
// shaped by the exhaust system. So instead of pitch-shifting a recording
// (which drags the exhaust's fixed resonances up with the rpm and sounds
// like a swarm of insects), this generates the pulses themselves at the
// firing times of a real crank layout and runs them through a model of the
// headers, pipe and muffler whose resonances stay put:
//
//   * Pulses follow the firing order. A cross-plane V8 fires each bank at
//     uneven 90/180/270/180 degree gaps; when the two banks reach the
//     tailpipe at slightly different times the merged train is uneven too,
//     which puts energy into half engine orders: the V8 "burble".
//   * Every combustion differs a little (amplitude and timing jitter, more at
//     idle), and a damaged engine misfires.
//   * Each pulse opens with a sharp pressure front (the exhaust valve
//     cracking open) and blows down over a fixed crank angle, so pulses are
//     separate putts at idle and merge into a growl at high rpm.
//   * Valvetrain tick: old pushrod engines clatter, audibly so at idle.
//   * The pipe is a damped waveguide (a delay line with an inverting, lossy
//     open-end reflection), then a resonant low-pass muffler. A rusted-out
//     muffler lets rasp through.
//   * The tailpipe radiates the rate of change of the gas flow, which tilts
//     the spectrum up (a mostly differentiating filter).
//   * Intake roar on throttle, and crackle on the overrun.
//
// Mono output in [-1, 1]. No allocation after construction, so render() is
// safe to call on an audio thread.
#pragma once

#include <array>
#include <cstdint>
#include <vector>

namespace dh {

// One engine's fixed character. Different values make different cars.
struct EngineVoice {
    int cylinders = 8;            // 4, 6 or 8 (8 = cross-plane V8, 6 = inline six)
    std::uint32_t seed = 1;       // per-engine cylinder imbalance and jitter
    double pipe_length_m = 2.6;   // header-to-tailpipe length: sets the pipe resonance
    double muffler_hz = 900.0;    // muffler low-pass corner (stock ~700, gutted ~1400)
    double rasp = 0.25;           // 0..1: broadband leak through a holed muffler
    double bank_offset_ms = 0.9;  // arrival-time difference between the two banks (V8)
    double idle_rpm = 700.0;
    double redline_rpm = 5000.0;
    double brightness_hz = 5500.0;  // top-end corner: how crisp the exhaust is up close
    double body_hz = 0.0;         // boom of the muffler shell and tailpipe; 0 picks one from the seed
    double lope = 0.2;            // 0..1: big-cam idle, uneven cylinders and hunting revs
    double clatter = 0.15;        // 0..1: valvetrain and injector knock (diesels, worn lifters)
};

class EngineSynth {
public:
    EngineSynth(const EngineVoice& voice, double sample_rate);

    // Targets; the synth glides toward them so control-rate updates don't
    // click. throttle 0..1. roughness 0..1 raises misfires and jitter
    // (damage). A stopped engine (rpm below ~100) falls silent.
    void set_rpm(double rpm) { target_rpm_ = rpm; }
    void set_throttle(double throttle) { target_throttle_ = throttle; }
    void set_roughness(double roughness) { roughness_ = roughness; }

    void render(float* out, int frames);

    double sample_rate() const { return sample_rate_; }

private:
    struct Pulse {
        double age = 1e9;     // seconds since it fired
        double attack = 0.0004;  // valve-opening pressure front, seconds
        double decay = 0.004;    // blowdown, seconds (a fixed crank angle)
        double amp = 0.0;
        double noise = 0.0;  // share of combustion noise riding on it
    };
    struct Biquad {
        double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
        double z1 = 0, z2 = 0;
        double process(double x);
    };

    void fire(int cylinder, double extra_delay);
    double noise();
    double gauss();
    static Biquad lowpass(double hz, double q, double sample_rate);
    static Biquad bandpass(double hz, double q, double sample_rate);
    static Biquad highpass(double hz, double q, double sample_rate);

    EngineVoice voice_;
    double sample_rate_;
    std::uint64_t rng_;

    double target_rpm_ = 0.0, rpm_ = 0.0;
    double target_throttle_ = 0.0, throttle_ = 0.0;
    double roughness_ = 0.0;

    // Engine cycle position (0..1 per two crank revolutions) and the firing
    // schedule within it.
    double cycle_ = 0.0;
    int next_event_ = 0;
    std::vector<double> event_phase_;  // cycle fraction of each firing
    std::vector<int> event_cylinder_;
    std::vector<double> event_bank_delay_;  // extra arrival delay (s) per firing
    std::vector<double> cylinder_gain_;
    double jitter_phase_ = 0.0;  // timing jitter of the pending event (cycle fraction)

    // Live pulses; a pulse's negative age is its bank arrival delay.
    std::array<Pulse, 16> pulses_{};
    int pulse_cursor_ = 0;

    // Exhaust: waveguide delay line, then muffler and radiation filters.
    std::vector<double> pipe_;
    int pipe_write_ = 0;
    double pipe_delay_ = 1.0;  // samples, fractional
    double reflect_lp_ = 0.0;
    Biquad muffler_a_, muffler_b_, body_, rasp_band_, intake_band_, tick_band_, dc_block_, air_;
    double tick_ = 0.0;  // valvetrain tick envelope
    double radiated_prev_ = 0.0;
    double noise_lp_ = 0.0;
    double crackle_ = 0.0;  // envelope of an overrun pop
    double lope_phase_ = 0.0;  // slow idle hunting, cycles
};

}  // namespace dh
