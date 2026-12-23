// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/truck_behavior.hpp"

#include <array>

#include "dhsim/math.hpp"

namespace dh::game {
namespace {

struct Profile {
    double speed_wobble, line_wobble, event_gap, strength, bias;
};
constexpr std::array<Profile, 3> kProfiles{{
    {0.10, 1.5, 10.0, 0.7, 1.0},
    {0.18, 2.5, 5.0, 1.0, 1.0},
    {0.22, 2.0, 7.0, 1.2, 1.06},
}};

// Bumps per second of the wandering speed and line.
constexpr double kSpeedPace = 0.08;
constexpr double kLinePace = 0.05;

const Profile& profile(Personality p) {
    return kProfiles[static_cast<std::size_t>(p)];
}

}  // namespace

TruckBehavior::TruckBehavior(std::uint64_t seed, Personality personality, double base_speed, double max_lateral)
    : personality_(personality), base_speed_(base_speed), max_lateral_(max_lateral), random_(seed), speed_noise_(seed),
      line_noise_(seed + 7919), target_speed_(base_speed) {
    next_event_in_ = next_gap();
}

double TruckBehavior::event_gap(Personality personality) {
    return profile(personality).event_gap;
}

double TruckBehavior::next_gap() {
    return event_gap(personality_) * random_.between(kMinGapShare, kMinGapShare + 0.8);
}

void TruckBehavior::step(double dt) {
    time_ += dt;
    update_event(dt);
    const Profile& p = profile(personality_);
    double factor = (1.0 + p.speed_wobble * speed_noise_.at(time_ * kSpeedPace)) * p.bias;
    double lateral = p.line_wobble * line_noise_.at(time_ * kLinePace);
    switch (event_) {
        case Event::BrakeTap:
            factor *= 1.0 - 0.35 * event_scale_;
            break;
        case Event::Surge:
            factor *= 1.0 + 0.2 * event_scale_;
            break;
        case Event::LazyLine:
            lateral += 2.0 * event_scale_ * event_side_;
            break;
        case Event::None:
            break;
    }
    const double speed = base_speed_ * std::clamp(factor, kMinSpeedFactor, kMaxSpeedFactor);
    target_speed_ += std::clamp(speed - target_speed_, -kMaxDecel * dt, kMaxAccel * dt);
    const double line = std::clamp(lateral, -max_lateral_, max_lateral_);
    lateral_ += std::clamp(line - lateral_, -kMaxLateralRate * dt, kMaxLateralRate * dt);
}

void TruckBehavior::update_event(double dt) {
    if (event_ != Event::None) {
        event_left_ -= dt;
        if (event_left_ <= 0.0) {
            event_ = Event::None;
            quiet_for_ = 0.0;
            next_event_in_ = next_gap();
        }
        return;
    }
    quiet_for_ += dt;
    next_event_in_ -= dt;
    if (next_event_in_ > 0.0) {
        return;
    }
    if (events_started_ > 0) {
        shortest_gap_ = std::min(shortest_gap_, quiet_for_);
    }
    ++events_started_;
    event_ = static_cast<Event>(random_.between_int(1, 3));
    event_scale_ = profile(personality_).strength * random_.between(0.6, 1.0);
    event_side_ = random_.side();
    switch (event_) {
        case Event::BrakeTap:
            event_left_ = random_.between(0.6, 1.2);
            break;
        case Event::Surge:
            event_left_ = random_.between(1.5, 2.5);
            break;
        default:
            event_left_ = random_.between(2.0, 4.0);
            break;
    }
}

}  // namespace dh::game
