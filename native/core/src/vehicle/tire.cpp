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

namespace {

constexpr double kPeakStretch = 2.2;  // peak slip, in slips where the starting slope would reach it
constexpr double kSlidingAt = 4.5;    // peak slips by which the tire is fully sliding

// Rill's piecewise curve: `slope` at the origin, `peak` at slip `at_peak`,
// down to `sliding` from slip `at_sliding` on.
double joined_curve(double s, double slope, double peak, double at_peak, double sliding, double at_sliding) {
    if (s <= at_peak) {
        const double x = s / at_peak;
        const double p = std::max(slope * at_peak / peak, 1.0);
        return slope * s / (1.0 + x * (x + p - 2.0));
    }
    if (s < at_sliding) {
        const double x = (s - at_peak) / (at_sliding - at_peak);
        return peak - (peak - sliding) * x * x * (3.0 - 2.0 * x);
    }
    return sliding;
}

// Forces from a tire with its own stiffness, on ground with its own bite.
TireForces measured_forces(const TireParams& tire, double load, const SurfaceGrip& ground, double slip_ratio,
                           double slip_angle) {
    const double load_factor = load / tire.nominal_load;
    const double mu = ground.mu * std::max(0.5, 1.0 - ground.load_sensitivity * (load_factor - 1.0));
    // Stiffness grows with load, less and less.
    const double grown = std::sin(2.0 * std::atan(load_factor / tire.stiffness_fade)) /
                         std::sin(2.0 * std::atan(1.0 / tire.stiffness_fade));
    const double stiffness = ground.bite * grown * tire.nominal_load;
    const double sx = slip_ratio;
    const double sy = std::tan(std::clamp(slip_angle, -1.5, 1.5));
    const double slip = std::hypot(sx, sy);
    const double pull_x = tire.longitudinal_stiffness * stiffness * sx;
    const double pull_y = tire.cornering_stiffness * stiffness * sy;
    const double pull = std::hypot(pull_x, pull_y);  // if nothing slid
    if (slip < 1e-9 || pull < 1e-9) {
        return {};
    }
    const double slope = pull / slip;
    const double peak = mu * load;
    const double sliding = peak * std::clamp(ground.sliding * tire.sliding_grip, 0.05, 1.0);
    // The softer the start, the later the peak.
    const double at_peak = kPeakStretch * peak / slope * std::sqrt(ground.slip_scale);
    const double force = joined_curve(slip, slope, peak, at_peak, sliding, at_peak * kSlidingAt);

    // A gripping tire pushes back along its stiffer axis; a sliding one
    // straight against the way it slides.
    const double used = std::min(1.0, slip / at_peak);
    const double blend = used * used;
    const double ux = pull_x / pull * (1.0 - blend) + sx / slip * blend;
    const double uy = pull_y / pull * (1.0 - blend) + sy / slip * blend;
    const double length = std::max(std::hypot(ux, uy), 1e-9);
    return {force * ux / length, -force * uy / length, slip / at_peak};
}

}  // namespace

TireForces tire_forces(const TireParams& tire, double normal_load, const SurfaceGrip& ground,
                       double slip_ratio, double slip_angle) {
    if (normal_load <= 0.0 || ground.mu <= 0.0) {
        return {};
    }
    if (tire.model == TireModel::Measured) {
        const double capped = std::min(normal_load, tire.nominal_load * tire.max_load_factor);
        TireForces forces = measured_forces(tire, capped, ground, slip_ratio, slip_angle);
        const double across = std::sin(std::clamp(slip_angle, -1.5, 1.5));
        forces.fy -= ground.plow * capped * across * std::fabs(across);
        return forces;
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
    return {force * sx / s, -force * sy / s - shove, s};
}

}  // namespace dh::vehicle
