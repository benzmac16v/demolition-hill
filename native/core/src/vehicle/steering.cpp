// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/steering.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {

double Steering::max_angle_at(double speed) const {
    return params_.max_angle / (1.0 + std::fabs(speed) / params_.speed_reference);
}

double Steering::update(double dt, double input, double speed) {
    const double target = std::clamp(input, -1.0, 1.0);
    const bool centring = std::fabs(target) < std::fabs(position_) && target * position_ >= 0.0;
    const double rate = centring ? params_.return_rate : params_.rate;
    const double max_step = rate * dt;
    position_ += std::clamp(target - position_, -max_step, max_step);
    angle_ = position_ * max_angle_at(speed);
    return angle_;
}

WheelAngles ackermann_angles(double centre_angle, double wheelbase, double track_width, double ackermann) {
    if (std::fabs(centre_angle) < 1e-6) {
        return {centre_angle, centre_angle};
    }
    // Turn radius at the rear-axle centre for the commanded angle.
    const double radius = wheelbase / std::tan(std::fabs(centre_angle));
    const double half = track_width * 0.5;
    const double inner = std::atan(wheelbase / std::max(radius - half, 1e-3));
    const double outer = std::atan(wheelbase / (radius + half));
    const double a = std::fabs(centre_angle);
    const double inner_mix = a + (inner - a) * ackermann;
    const double outer_mix = a + (outer - a) * ackermann;
    const double sign = centre_angle > 0.0 ? 1.0 : -1.0;
    // Steering right: the right wheel is on the inside.
    if (sign > 0.0) {
        return {outer_mix, inner_mix};
    }
    return {-inner_mix, -outer_mix};
}

}  // namespace dh::vehicle
