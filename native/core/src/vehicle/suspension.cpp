// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/suspension.hpp"

#include <algorithm>

namespace dh::vehicle {
namespace {

constexpr double kStopBlend = 0.1;  // m/s either side of standing still

}  // namespace

double suspension_force(const SuspensionParams& p, double compression, double compression_velocity) {
    if (compression <= 0.0) {
        return 0.0;
    }
    double force = p.spring_rate * compression;
    if (compression > p.travel) {
        const double going_back = std::clamp(0.5 - compression_velocity / (2.0 * kStopBlend), 0.0, 1.0);
        force += p.bump_stop_rate * (compression - p.travel) * (1.0 - (1.0 - p.bump_stop_return) * going_back);
    }
    const double damping = compression_velocity >= 0.0 ? p.bump_damping : p.rebound_damping;
    force += damping * compression_velocity;
    return std::max(0.0, force);
}

double anti_roll_transfer(double rate, double spring_rate, double left_compression, double right_compression) {
    if (rate <= 0.0 || spring_rate <= 0.0) {
        return 0.0;
    }
    const double most = rate * spring_rate / (rate + spring_rate) * std::max(left_compression, right_compression);
    return std::clamp(rate * (left_compression - right_compression), -most, most);
}

}  // namespace dh::vehicle
