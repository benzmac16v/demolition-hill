// SPDX-License-Identifier: GPL-3.0-or-later
// How the truck driver "drives": a target speed and an offset from the racing
// line that drift over time, plus the odd brake tap, surge or lazy line.
// Inconsistent on purpose, like a real person, but rate-limited so the truck
// alone never flings cars off the trailer.
#pragma once

#include "dhsim/random.hpp"

namespace dh::game {

enum class Personality : int { Calm, Twitchy, LeadFoot, Count };

class TruckBehavior {
public:
    enum class Event : int { None, BrakeTap, Surge, LazyLine };

    static constexpr double kMaxAccel = 1.5;        // m/s^2 the target speed may rise
    static constexpr double kMaxDecel = 3.0;        // m/s^2 it may fall, even in a brake tap
    static constexpr double kMaxLateralRate = 1.0;  // m/s
    static constexpr double kMinSpeedFactor = 0.6;
    static constexpr double kMaxSpeedFactor = 1.35;
    // Least quiet time between events, as a share of the personality's gap.
    static constexpr double kMinGapShare = 0.7;

    TruckBehavior(std::uint64_t seed, Personality personality, double base_speed = 11.0, double max_lateral = 3.5);

    void step(double dt);

    double target_speed() const { return target_speed_; }
    double lateral_offset() const { return lateral_; }
    Event event() const { return event_; }
    int events_started() const { return events_started_; }
    // Shortest quiet time seen between two events, s.
    double shortest_gap() const { return shortest_gap_; }
    static double event_gap(Personality personality);

private:
    void update_event(double dt);
    double next_gap();

    Personality personality_;
    double base_speed_;
    double max_lateral_;
    Random random_;
    SmoothNoise speed_noise_;
    SmoothNoise line_noise_;
    double target_speed_;
    double lateral_ = 0.0;
    double time_ = 0.0;
    Event event_ = Event::None;
    int events_started_ = 0;
    double shortest_gap_ = 1e300;
    double event_left_ = 0.0;
    double event_scale_ = 0.0;
    double event_side_ = 1.0;
    double next_event_in_ = 0.0;
    double quiet_for_ = 0.0;
};

}  // namespace dh::game
