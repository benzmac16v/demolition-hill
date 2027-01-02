// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/steering.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {
namespace {

constexpr double kSlideDeadband = 0.05;  // rad; ordinary cornering, not a skid
constexpr double kHandsOff = 0.12;       // input below which the wheel starts to be let go
// rad of slide (3 to 9 degrees) and m/s over which the wheels take over. Sooner,
// a car let go of in a fast corner would weave.
constexpr double kCasterFrom = 0.052, kCasterFull = 0.157;
constexpr double kCasterFromSpeed = 3.0, kCasterFullSpeed = 5.0;

}  // namespace

double Steering::max_angle_at(double speed) const {
    return params_.max_angle / (1.0 + std::fabs(speed) / params_.speed_reference);
}

double Steering::update(double dt, double input, double speed, double slide, double heading) {
    const double wanted = std::clamp(input, -1.0, 1.0);
    double lock = max_angle_at(speed);
    // Steering right corrects a slide to the right.
    const bool countering = wanted * slide > 0.0 && std::fabs(slide) > kSlideDeadband;
    if (wanted * slide > 0.0) {
        // Grows with the slide and shrinks as the car straightens, so holding
        // full lock doesn't throw the car into a slide the other way.
        lock = std::max(lock, std::min(std::fabs(slide) + params_.counter_margin * std::min(1.0, std::fabs(slide) / kSlideDeadband),
                                       params_.max_angle));
    }
    // Hands off: what the wheels do by themselves.
    const double loose = (1.0 - std::clamp(std::fabs(wanted) / kHandsOff, 0.0, 1.0)) *
                         std::clamp((std::fabs(slide) - kCasterFrom) / (kCasterFull - kCasterFrom), 0.0, 1.0) *
                         std::clamp((std::fabs(speed) - kCasterFromSpeed) / (kCasterFullSpeed - kCasterFromSpeed), 0.0, 1.0);
    const double trailing = std::clamp(params_.caster_share * heading, -params_.max_angle, params_.max_angle);
    const double target = wanted * lock + (trailing - wanted * lock) * loose;

    const bool centring = std::fabs(target) < std::fabs(angle_) && target * angle_ >= 0.0;
    double rate = std::min((countering ? params_.counter_rate : (centring ? params_.return_rate : params_.rate)) * lock,
                           params_.hand_speed);
    // Caster turns the wheels back to straight, or into a slide, faster than hands.
    if (loose > 0.0) {
        rate = std::max(rate, params_.caster_speed * loose);
    } else if (countering && (trailing - angle_) * wanted > 0.0) {
        rate = params_.caster_speed;
    }
    angle_ += std::clamp(target - angle_, -rate * dt, rate * dt);
    return angle_;
}

double RearSteering::update(double dt, double input, bool automatic, double front, double speed) {
    if (params_.max_angle <= 0.0) {
        return 0.0;
    }
    constexpr double kLetGo = 0.05;
    double target = -std::clamp(input, -1.0, 1.0) * params_.max_angle;
    if (automatic && std::fabs(input) < kLetGo) {
        const double share = std::clamp((params_.auto_gone - std::fabs(speed)) / (params_.auto_gone - params_.auto_full), 0.0, 1.0);
        target = std::clamp(-front * params_.auto_share * share, -params_.max_angle, params_.max_angle);
    }
    angle_ += std::clamp(target - angle_, -params_.rate * dt, params_.rate * dt);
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
