// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/suspension.hpp"

#include <algorithm>

namespace dh::vehicle {
namespace {

constexpr double kStopBlend = 0.1;  // m/s either side of standing still

constexpr double kFastestShock = 20.0;  // m/s it can move at
constexpr int kHalvings = 30;           // of that, looking for the speed it does move at

// The spring and its stops, without the damper.
double spring_force(const SuspensionParams& p, double compression, double compression_velocity) {
    const double used = compression / std::max(p.travel, 1e-3);
    double force = p.spring_rate * compression * (1.0 + p.gas_rise * std::min(used * used, 1.0));
    if (compression > p.travel) {
        const double going_back = std::clamp(0.5 - compression_velocity / (2.0 * kStopBlend), 0.0, 1.0);
        force += p.bump_stop_rate * (compression - p.travel) * (1.0 - (1.0 - p.bump_stop_return) * going_back);
    }
    return force;
}

}  // namespace

double suspension_force(const SuspensionParams& p, double compression, double compression_velocity) {
    if (compression <= 0.0) {
        return 0.0;
    }
    const double damping = compression_velocity >= 0.0 ? p.bump_damping : p.rebound_damping;
    return std::max(0.0, spring_force(p, compression, compression_velocity) + damping * compression_velocity);
}

double tire_push(const TireSpring& tire, double squash, double closing) {
    if (!(squash > 0.0)) {
        return 0.0;
    }
    return std::max(0.0, tire.rate * squash + tire.rim_rate * std::max(0.0, squash - tire.rim_at) + tire.damping * closing);
}

SoftCorner settle_soft_corner(const SuspensionParams& p, const TireSpring& tire, double shock, const TireTouch& ground,
                              const TireTouch& other, double extra, double dt) {
    const auto pushed = [&](const TireTouch& touch, double speed) {
        return touch.squash <= 0.0 ? 0.0 : tire_push(tire, touch.squash - touch.upright * speed * dt, touch.closing - touch.upright * speed);
    };
    // More than it takes to hold the tires off: the shock moves slower than that.
    const auto too_fast = [&](double speed) {
        const double strut = spring_force(p, shock + speed * dt, speed) + extra +
                             (speed >= 0.0 ? p.bump_damping : p.rebound_damping) * speed;
        return strut >= pushed(ground, speed) * ground.upright + pushed(other, speed) * other.upright;
    };
    double slow = std::max(-kFastestShock, -shock / dt), fast = kFastestShock;
    if (too_fast(slow)) {
        fast = slow;  // hanging at full droop
    }
    for (int i = 0; i < kHalvings && fast > slow; ++i) {
        const double half = 0.5 * (slow + fast);
        (too_fast(half) ? fast : slow) = half;
    }
    return {std::max(0.0, shock + fast * dt), pushed(ground, fast), pushed(other, fast)};
}

double anti_roll_transfer(double rate, double spring_rate, double left_compression, double right_compression) {
    if (rate <= 0.0 || spring_rate <= 0.0) {
        return 0.0;
    }
    const double most = rate * spring_rate / (rate + spring_rate) * std::max(left_compression, right_compression);
    return std::clamp(rate * (left_compression - right_compression), -most, most);
}

}  // namespace dh::vehicle
