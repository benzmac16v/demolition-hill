// SPDX-License-Identifier: GPL-3.0-or-later
// Real-time engine sound from a small gas-flow model.
//
// What you hear from an exhaust is gas let out of a cylinder in bursts and
// bounced around by the plumbing, so that is what this computes:
//
//   * Each cylinder holds the pressure left when its exhaust valve opens. On
//     the throttle that is several atmospheres and it bursts out; with the
//     throttle shut it is below atmospheric and the cylinder sucks back
//     first, which is why an engine on the overrun sounds hollow.
//   * Every cylinder has its own header pipe, joined at a collector. A
//     cross-plane V8 has two, and each gets its four pulses unevenly spaced.
//     The near tailpipe is louder than the far one, so that unevenness is
//     heard as rumble below the firing note.
//   * Pipes are delay lines carrying waves both ways; joints, the muffler's
//     chamber and the open end reflect part of each wave. Strong pressure
//     travels faster, so fronts steepen and a hard-worked engine turns brassy.
//   * The open end radiates mostly the rate of change of flow, plus the hiss
//     of the jet. Induction, combustion knock and valve gear are added.
//
// Tuned against recordings of real V8s; see docs/AUDIO.md. Runs at half the
// output rate, as engines have next to nothing above 10 kHz. Mono output in
// [-1, 1]. No allocation after construction, so render() is safe on an audio
// thread.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace dh {

// One engine's fixed character. Different values make different cars.
struct EngineVoice {
    int cylinders = 8;               // 4, 5, 6 or 8 (8 = cross-plane V8, the rest inline)
    std::uint32_t seed = 1;          // per-engine cylinder imbalance and jitter
    double header_length_m = 0.55;   // from valve to collector
    double pipe_length_m = 1.6;      // from collector to muffler
    double muffler_length_m = 0.45;
    double muffler_ratio = 5.0;      // muffler area over pipe area; 1 = no muffler
    double muffler_hz = 600.0;       // how much treble its packing lets through
    double tail_length_m = 1.1;      // from muffler to open end
    double leak = 0.03;              // 0..1: rust holes ahead of the muffler
    double idle_rpm = 700.0;
    double redline_rpm = 5000.0;
    double lope = 0.2;               // 0..1: big-cam idle, uneven and hunting
    double clatter = 0.15;           // 0..1: valve gear and combustion knock
    double intake = 0.3;             // 0..1: how open the induction is
    double diesel = 0.0;             // 1: no throttle, and fuel that knocks as it lights
};

class EngineSynth {
public:
    EngineSynth(const EngineVoice& voice, double sample_rate);

    // Targets; the synth glides toward them so control-rate updates don't
    // click. throttle 0..1. roughness 0..1 is damage: misfires, then dead
    // cylinders, and a holed exhaust. Below about 100 rpm the engine is
    // stopped; from running it winds down over a second.
    void set_rpm(double rpm) { target_rpm_ = rpm; }
    void set_throttle(double throttle) { target_throttle_ = throttle; }
    void set_roughness(double roughness) { roughness_ = roughness; }
    // Gear whine: tooth-mesh frequency and level 0..1.
    void set_whine(double hz, double level) {
        target_whine_hz_ = hz;
        target_whine_ = level;
    }

    void render(float* out, int frames);

    double sample_rate() const { return output_rate_; }

private:
    // A stretch of pipe: a delay line for waves going one way.
    class Pipe {
    public:
        void init(double delay_samples);
        double read() const { return at(delay_); }
        // Read with strong pressure arriving early.
        double read_steepened(double amount) const;
        void write(double pressure);

    private:
        double at(double delay) const;
        std::vector<float> buffer_;
        int write_ = 0;
        double delay_ = 2.0;
    };
    struct OnePole {
        double state = 0.0, k = 1.0;
        void init(double hz, double rate);
        double process(double x) { return state += (x - state) * k; }
    };
    struct Resonator {
        double b0 = 0.0, a1 = 0.0, a2 = 0.0, z1 = 0.0, z2 = 0.0;
        void init(double hz, double q, double rate);
        double process(double x);
    };
    struct Cylinder {
        double phase = 0.0;  // when it fires, as a share of the cycle
        double gain = 1.0;
        double pressure = 0.0;  // atmospheres above ambient
        double charge = 0.0;    // how much it burned, 0..1
        double arriving = 0.0;  // wave reaching the collector this sample
        int bank = 0;
        bool fired = false;
        bool opened = true;
        Pipe down, up;
        OnePole loss;
    };
    struct Bank {
        Pipe pipe_down, pipe_up, muffler_down, muffler_up, tail_down, tail_up, air;
        OnePole wall, packing_a, packing_b, tail_wall, open_end;
        double last_flow = 0.0;
        double pop = 0.0;  // fuel lighting in the pipe on the overrun
    };

    double noise();
    double gauss();
    void fire(Cylinder& cylinder, std::size_t index, double idle);
    double exhaust_valve(Cylinder& cylinder, int degree, double degrees_per_second, double arriving_back);
    double exhaust(Bank& bank, std::size_t bank_index);
    double step();

    EngineVoice voice_;
    double output_rate_;
    double rate_;  // the model's own rate
    std::uint64_t rng_;

    double target_rpm_ = 0.0, rpm_ = 0.0;
    double target_throttle_ = 0.0, throttle_ = 0.0;
    double roughness_ = 0.0;
    double target_whine_hz_ = 0.0, whine_hz_ = 0.0;
    double target_whine_ = 0.0, whine_ = 0.0, whine_phase_ = 0.0;

    double cycle_ = 0.0;  // 0..1 over two crank turns
    double lope_phase_ = 0.0;
    std::vector<Cylinder> cylinders_;
    std::array<Bank, 2> banks_;
    std::size_t bank_count_ = 1;

    OnePole jet_, air_noise_, dc_a_, dc_b_, top_;
    Resonator plenum_, runner_;
    std::array<Resonator, 3> block_;
    double knock_ = 0.0, tick_ = 0.0;
    double k_rpm_ = 0.0, k_stop_ = 0.0, k_throttle_ = 0.0, k_level_ = 0.0;
    double knock_decay_ = 0.0, tick_decay_ = 0.0, pop_decay_ = 0.0;
    double level_ = 0.0, gain_ = 1.0;
    int level_countdown_ = 0;
    double last_ = 0.0, now_ = 0.0;
    bool half_ = false;
};

}  // namespace dh
