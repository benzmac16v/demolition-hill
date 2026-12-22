// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/tire.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {
namespace {
constexpr double kHalfPi = 1.57079632679489661923;
}

double grip_curve(const TireParams& tire, double sliding, double normalized_slip) {
    const double s = std::fabs(normalized_slip);
    if (s <= 1.0) {
        return std::sin(kHalfPi * s);
    }
    const double past = s - 1.0;
    const double plateau = std::clamp(sliding * tire.sliding_grip, 0.0, 1.0);
    return plateau + (1.0 - plateau) * std::exp(-(past * past) / tire.falloff_width);
}

TireForces tire_forces(const TireParams& tire, double normal_load, const SurfaceGrip& ground,
                       double slip_ratio, double slip_angle) {
    if (normal_load <= 0.0 || ground.mu <= 0.0) {
        return {};
    }
    const double load = std::min(normal_load, tire.nominal_load * tire.max_load_factor);
    const double load_factor = load / tire.nominal_load;
    const double mu_eff = ground.mu * std::max(0.5, 1.0 - tire.load_sensitivity * (load_factor - 1.0));

    const double sx = slip_ratio / (tire.peak_slip_ratio * ground.slip_scale);
    const double sy = std::tan(std::clamp(slip_angle, -1.5, 1.5)) /
                      std::tan(tire.peak_slip_angle * ground.slip_scale);
    const double s = std::hypot(sx, sy);
    if (s < 1e-9) {
        return {};
    }
    const double force = mu_eff * load * grip_curve(tire, ground.sliding, s);
    // A tire travelling sideways shoves loose ground ahead of its sidewall,
    // on top of friction; it grows with the share of travel that's sideways.
    const double sideways = std::sin(std::clamp(slip_angle, -1.5, 1.5));
    const double shove = ground.plow * load * sideways * std::fabs(sideways);
    return {force * sx / s, -force * sy / s - shove};
}

}  // namespace dh::vehicle
