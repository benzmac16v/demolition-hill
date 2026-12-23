// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/bot.hpp"

#include <utility>

namespace dh::game {
namespace {

constexpr double kStuckSeconds = 4.0;  // nearly stationary before giving up
constexpr double kSteerGain = 1.4;
constexpr double kProgress = 8.0;      // m along the track that count as getting somewhere

}  // namespace

Bot::Bot(Vehicle& car, Track& track, const std::vector<Vehicle*>& vehicles, const Rig* rig)
    : car_(car), track_(track), vehicles_(vehicles), rig_(rig), traffic_(car, track, vehicles, rig),
      groove_((track.groove().center - 0.5) * track.width()) {}

void Bot::tick(double dt) {
    if (fit_to_drive(dt)) {
        drive(dt);
    }
}

bool Bot::take_stuck() {
    return std::exchange(stuck_, false);
}

// False when there's nothing to drive: wrecked, or stuck and waiting.
bool Bot::fit_to_drive(double dt) {
    if (!car_.alive()) {
        state_ = "dead";
        car_.set_input(0.0, 0.0, 0.0, false);
        return false;
    }
    const bool moving = car_.velocity().length() > 0.7 || car_.ground_relative_speed() > 0.7;
    stuck_for_ = moving || is_parked() ? 0.0 : stuck_for_ + dt;
    if (stuck_for_ >= kStuckSeconds || going_nowhere(dt)) {
        stuck_for_ = 0.0;
        no_progress_for_ = 0.0;
        progress_at_ = -1.0;  // measure afresh from wherever we're put
        turn_side_ = 0.0;
        reverse_left_ = 0.0;
        stuck_ = true;
        return false;
    }
    barging_left_ = std::max(barging_left_ - dt, 0.0);
    return true;
}

void Bot::drive_to(const Vec3& target, double desired, double dt) {
    double steer = steer_toward(car_, target, kSteerGain);
    if (barging_left_ <= 0.0) {
        desired = traffic_.limit_speed(desired);
        steer = traffic_.guard_steer(steer);
    }
    const Pedals pedals = speed_control(car_.forward_speed(), desired);
    // Feather both pedals like a driver who can feel the tyres let go.
    throttle_limit_ = ease_throttle(car_, throttle_limit_, dt);
    brake_limit_ = ease_brake(car_, brake_limit_, dt);
    car_.set_input(std::min({pedals.throttle, heading_throttle_cap(car_, target), throttle_limit_}),
                   std::min(pedals.brake, brake_limit_), steer, false);
}

bool Bot::unstick(double dt) {
    const double off = wrong_way();
    if (reverse_left_ > 0.0) {
        reverse_left_ -= dt;
        state_ = "reverse";
        car_.set_input(0.0, 1.0, -reverse_steer_, false);
        return true;
    }
    const dh::vehicle::DriverInput input = car_.input();
    const double speed = car_.forward_speed();
    const bool gaining = (speed - last_speed_) / dt > 0.5;
    last_speed_ = speed;
    // Pushing without picking up speed. A car still rolling back out of a
    // reverse is speeding up, not blocked: counting it would loop forever.
    const bool pushing = input.throttle > 0.25 && speed < 1.0 && !gaining;
    blocked_for_ = pushing ? blocked_for_ + dt : 0.0;
    if (blocked_for_ > 1.2) {
        blocked_for_ = 0.0;
        // Turning round on a bank means backing uphill: a short go gains nothing.
        reverse_left_ = std::fabs(off) < 45.0 ? 1.6 : 2.8;
        reverse_steer_ = std::fabs(input.steer) > 0.2 ? sign_of(input.steer) : 1.0;
        return false;
    }
    if (turn_side_ == 0.0 && std::fabs(off) > 110.0 && std::fabs(speed) < 4.0) {
        turn_side_ = u_turn_side();
    }
    if (turn_side_ == 0.0) {
        return false;
    }
    if (std::fabs(off) < 60.0) {
        turn_side_ = 0.0;
        return false;
    }
    // Spun round. Chasing a point just up the track at full lock can orbit it
    // forever, so commit to one slow U-turn across the width (backing off
    // whatever wall stops it, above).
    state_ = "turn round";
    car_.set_input(0.5, 0.0, turn_side_, false);
    return true;
}

// Which way to U-turn so the circle sweeps over the wider part of the track.
double Bot::u_turn_side() {
    const Spot at = where();
    const Vec3 across = track_.transform_at(at.along).rotation.right();
    const double toward = car_.transform().rotation.right().dot(across);  // steering right moves us this way
    const double side = -sign_of(at.lateral * toward);
    return side != 0.0 ? side : 1.0;
}

double Bot::corner_limit(double along, double lane) {
    // Less grip out on the loose dirt than in the packed groove.
    const double off_groove = std::max(std::fabs(where().lateral - groove_), std::fabs(lane - groove_));
    return track_.corner_speed_limit(along, lane, mix(0.58, 0.45, smooth_between(3.4, 6.7, off_groove)), 4.0);
}

Vec3 Bot::lane_point(double along, double lane) {
    // A second or so ahead, and past the lane when we've drifted off it,
    // since the tyres slip wide in the turns.
    const double off = where().lateral - lane;
    return track_.point_at(along + std::max(12.0, car_.forward_speed()), lane - std::clamp(off * 0.6, -2.5, 2.5));
}

double Bot::wrong_way() {
    const double at = here();
    const Vec3 ahead = track_.point_at(at + 3.0) - track_.point_at(at);
    const Vec3 local = car_.transform().rotation.inverse().rotate(ahead);
    return to_degrees(std::atan2(local.x, -local.z));
}

// Moving (so not caught by the stuck timer) but not along the track: wedged
// against a wall, or shuffling back and forth.
bool Bot::going_nowhere(double dt) {
    const double at = here();
    const double gained = wrapped_difference(at, progress_at_, track_.lap_length());
    // Only forward progress counts: reversing down the track is going nowhere.
    if (progress_at_ < 0.0 || gained > kProgress || may_dawdle()) {
        progress_at_ = at;
        no_progress_for_ = 0.0;
        return false;
    }
    no_progress_for_ += dt;
    return no_progress_for_ >= no_progress_seconds;
}

}  // namespace dh::game
