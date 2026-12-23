// SPDX-License-Identifier: GPL-3.0-or-later
// What a car sounds like: which engine it has, how loud each tyre noise is,
// and which recording a crash calls for. Playing them is up to the engine.
#pragma once

#include <string_view>

#include "dh/audio/engine_synth.hpp"
#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game {

// An engine and how it's geared, as heard.
struct EngineSound {
    dh::EngineVoice voice;
    double gearing = 1.0;  // revs heard per rev of the simulated engine
};
// The same seed always gives the same engine.
EngineSound engine_for_style(int style, std::uint64_t seed);
EngineSound truck_engine();

// Loudness of each loop, 0..1, and its playing speed.
struct TyreSound {
    double roll = 0.0;
    double roll_pitch = 1.0;
    double slide = 0.0;
    double slide_pitch = 1.0;
    double gravel = 0.0;
    double squeal = 0.0;
    double deck = 0.0;
};
TyreSound tyre_sound(const Vehicle& car);

enum class CrashSound { None, Light, Medium, Heavy };
CrashSound crash_sound(double impulse);
// Decibels against a crash that's just heavy; 6 dB for twice the impulse.
double crash_volume_db(double impulse);
// Bigger hits sound deeper.
double crash_pitch(double impulse);

// Tells a new hit from more of the same contact, which is a scrape.
class ContactListener {
public:
    // A crash `now_ms`: whether it should be heard as a hit.
    bool is_new_hit(double impulse, double now_ms);

private:
    double last_ms_ = -1e9;
    double last_impulse_ = 0.0;
};

}  // namespace dh::game
