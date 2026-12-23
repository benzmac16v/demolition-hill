// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/bot.hpp"

namespace dh::game {
namespace {

constexpr double kTopSpeed = 45.0;
constexpr double kCoolDownSpeed = 9.0;

}  // namespace

void Racer::drive(double dt) {
    traffic_.update(dt);
    if (unstick(dt)) {
        return;
    }
    const double at = here();
    const double lane = traffic_.pick_lane(favourite_lane);
    double desired = std::min(corner_limit(at, lane) * skill, kTopSpeed);
    state_ = "race";
    if (finished) {
        state_ = "cool down";
        desired = std::min(desired, kCoolDownSpeed);
    } else if (barging_left_ <= 0.0 && traffic_.limit_speed(desired) < desired - 3.0 && car_.forward_speed() > 4.0) {
        held_up_for_ += dt;
        if (held_up_for_ > mix(7.0, 2.0, aggression)) {
            held_up_for_ = 0.0;
            barging_left_ = 1.5;
        }
    } else {
        held_up_for_ = std::max(held_up_for_ - dt, 0.0);
    }
    drive_to(lane_point(at, lane), desired, dt);
}

}  // namespace dh::game
