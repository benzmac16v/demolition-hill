// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/truck_driver.hpp"

#include "dhsim/bots/driving.hpp"

namespace dh::game {
namespace {

constexpr double kBaseSpeed = 9.5;  // m/s, about 21 mph
constexpr double kSteerGain = 1.8;
constexpr double kLookAhead = 9.0;
// What the driver plans for: well inside what clay gives, with a trailer
// pushing from behind.
constexpr double kCornerGrip = 0.4;
constexpr double kGentleBraking = 2.0;
constexpr double kJackknifeAngle = 80.0;
constexpr double kJackknifeSeconds = 1.0;
constexpr double kStuckSeconds = 6.0;

// On snow the cars chasing it can't go as fast either.
double pace(const Track& track) {
    return std::min(0.5 + 0.5 * track.grip_factor(), 1.0);
}

}  // namespace

TruckDriver::TruckDriver(Rig& rig, Track& track, std::uint64_t seed, Personality personality)
    : rig_(rig), track_(track), behavior_(seed, personality, kBaseSpeed * pace(track), track.half_width() - 4.0) {}

void TruckDriver::tick(double dt, const std::vector<Vehicle*>& cars) {
    Vehicle& truck = rig_.truck();
    behavior_.step(dt);
    const double here = track_.where(truck.body(), truck.position()).along;
    if (needs_recovery(dt)) {
        track_.place(rig_.trailer().body(), here);
        rig_.reset_to(track_.transform_at(here, behavior_.lateral_offset()), cars);
        ++recoveries_;
        return;
    }
    const double speed = truck.forward_speed();
    const Vec3 target = track_.point_at(here + kLookAhead + std::fabs(speed) * 0.5, behavior_.lateral_offset());
    const double corner = track_.corner_speed_limit(here, behavior_.lateral_offset(), kCornerGrip, kGentleBraking);
    const double error = std::min(behavior_.target_speed(), corner) - speed;
    speed_integral_ = std::clamp(speed_integral_ + error * dt * 0.1, -0.3, 0.5);
    Pedals pedals;
    if (error < -1.2) {
        pedals.brake = std::clamp(-error * 0.15, 0.0, 0.5);
        speed_integral_ = 0.0;
    } else {
        pedals.throttle = std::clamp(0.2 + error * 0.3 + speed_integral_, 0.0, 1.0);
    }
    // Ease off when the rear tyres break loose. Slip ratio explodes near a
    // standstill (it divides by road speed), so judge it by slip speed, m/s.
    const auto& wheels = truck.sim().wheels();
    const double ratio = std::max(wheels[2].slip_ratio, wheels[3].slip_ratio);
    const bool spinning = ratio > 0.15 && ratio * std::max(std::fabs(speed), 0.5) > 1.2;
    const double least = std::fabs(speed) < 4.0 ? 0.45 : 0.1;
    traction_limit_ = std::clamp(traction_limit_ + (spinning ? -2.5 : 0.6) * dt, least, 1.0);
    truck.set_input(std::min(pedals.throttle, traction_limit_), pedals.brake, steer_toward(truck, target, kSteerGain), false);
}

bool TruckDriver::needs_recovery(double dt) {
    jackknifed_for_ = std::fabs(rig_.hitch_angle()) > kJackknifeAngle ? jackknifed_for_ + dt : 0.0;
    const bool stuck = std::fabs(rig_.truck().forward_speed()) < 1.0 && behavior_.target_speed() > 5.0;
    stuck_for_ = stuck ? stuck_for_ + dt : 0.0;
    if (jackknifed_for_ < kJackknifeSeconds && stuck_for_ < kStuckSeconds) {
        return false;
    }
    jackknifed_for_ = 0.0;
    stuck_for_ = 0.0;
    return true;
}

}  // namespace dh::game
