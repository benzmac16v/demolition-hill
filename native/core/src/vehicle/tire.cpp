// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/tire.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {
namespace {
constexpr double kHalfPi = 1.57079632679489661923;
}

double grip_curve(const TireParams& tire, double normalized_slip) {
    const double s = std::fabs(normalized_slip);
    if (s <= 1.0) {
        return std::sin(kHalfPi * s);
    }
    const double past = s - 1.0;
    return tire.sliding_grip +
           (1.0 - tire.sliding_grip) * std::exp(-(past * past) / tire.falloff_width);
}

TireForces tire_forces(const TireParams& tire, double normal_load, double mu, double slip_scale,
                       double slip_ratio, double slip_angle) {
    if (normal_load <= 0.0 || mu <= 0.0) {
        return {};
    }
    const double load = std::min(normal_load, tire.nominal_load * tire.max_load_factor);
    const double load_factor = load / tire.nominal_load;
    const double mu_eff = mu * std::max(0.5, 1.0 - tire.load_sensitivity * (load_factor - 1.0));

    const double sx = slip_ratio / (tire.peak_slip_ratio * slip_scale);
    const double sy = std::tan(std::clamp(slip_angle, -1.5, 1.5)) /
                      std::tan(tire.peak_slip_angle * slip_scale);
    const double s = std::hypot(sx, sy);
    if (s < 1e-9) {
        return {};
    }
    const double force = mu_eff * load * grip_curve(tire, s);
    return {force * sx / s, -force * sy / s};
}

}  // namespace dh::vehicle
