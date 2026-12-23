// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/driving.hpp"

namespace dh::game {
namespace {

// Radians from the nose to the target, + = to the right.
double bearing(const Vehicle& car, const Vec3& target) {
    const Vec3 local = car.transform().to_local(target);
    return std::atan2(local.x, -local.z);
}

}  // namespace

double steer_toward(const Vehicle& car, const Vec3& target, double gain) {
    // Positive yaw rate is turning left; steering right is positive.
    const double steer = bearing(car, target) * gain + car.world().angular_velocity(car.body()).y * 0.35;
    const double limit = std::clamp(7.0 / std::max(car.velocity().length(), 1.0), 0.25, 1.0);
    return std::clamp(steer, -limit, limit);
}

double heading_throttle_cap(const Vehicle& car, const Vec3& target) {
    return std::clamp(1.0 - (std::fabs(to_degrees(bearing(car, target))) - 25.0) / 50.0, 0.45, 1.0);
}

Pedals speed_control(double current, double target, double gain) {
    const double error = target - current;
    if (error < -1.0) {
        return {0.0, std::clamp(-error * 0.2, 0.0, 0.7)};
    }
    return {std::clamp(0.15 + error * gain, 0.0, 1.0), 0.0};
}

double ease_throttle(const Vehicle& car, double limit, double dt) {
    const auto& wheels = car.sim().wheels();
    const double ratio = std::max(wheels[2].slip_ratio, wheels[3].slip_ratio);
    const double spin = ratio * std::max(std::fabs(car.ground_relative_speed()), 1.0);  // m/s
    const bool spinning = ratio > 0.2 && spin > 1.5;
    return std::clamp(limit + (spinning ? -4.0 : 1.2) * dt, 0.25, 1.0);
}

double ease_brake(const Vehicle& car, double limit, double dt) {
    const auto& wheels = car.sim().wheels();
    const double ratio = std::min(wheels[0].slip_ratio, wheels[1].slip_ratio);
    const bool locking = ratio < -0.25 && std::fabs(car.ground_relative_speed()) > 3.0;
    return std::clamp(limit + (locking ? -5.0 : 2.0) * dt, 0.2, 1.0);
}

}  // namespace dh::game
