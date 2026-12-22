// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/suspension.hpp"

#include <algorithm>

namespace dh::vehicle {

double suspension_force(const SuspensionParams& p, double compression, double compression_velocity) {
    if (compression <= 0.0) {
        return 0.0;
    }
    double force = p.spring_rate * compression;
    if (compression > p.travel) {
        force += p.bump_stop_rate * (compression - p.travel);
    }
    const double damping = compression_velocity >= 0.0 ? p.bump_damping : p.rebound_damping;
    force += damping * compression_velocity;
    return std::max(0.0, force);
}

double anti_roll_transfer(double rate, double left_compression, double right_compression) {
    return rate * (left_compression - right_compression);
}

}  // namespace dh::vehicle
