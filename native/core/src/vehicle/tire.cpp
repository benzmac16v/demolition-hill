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

// Rill's piecewise curve: `slope` at the origin, `peak` at slip `at_peak`,
// down to `sliding` from slip `at_sliding` on.
double tmeasy_curve(double s, double slope, double peak, double at_peak, double sliding, double at_sliding) {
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

// The models with their own stiffness, load and surface behaviour. Forces lie
// along the slip once sliding, and along the stiffer axis' share before that.
TireForces physical_forces(const TireParams& tire, double load, const SurfaceGrip& ground, double slip_ratio,
                           double slip_angle, double sliding_speed) {
    const double load_factor = load / tire.nominal_load;
    const double mu = ground.mu * std::max(0.5, 1.0 - ground.load_sensitivity * (load_factor - 1.0));
    // Stiffness grows with load, less and less (Pacejka's sin(2 atan)).
    const double grown = std::sin(2.0 * std::atan(load_factor / tire.stiffness_fade)) /
                         std::sin(2.0 * std::atan(1.0 / tire.stiffness_fade));
    const double kx = tire.longitudinal_stiffness * ground.bite * grown * tire.nominal_load;
    const double ky = tire.cornering_stiffness * ground.bite * grown * tire.nominal_load;
    const double sx = slip_ratio;
    const double sy = std::tan(std::clamp(slip_angle, -1.5, 1.5));
    const double s = std::hypot(sx, sy);
    if (s < 1e-9) {
        return {};
    }
    const double elastic = std::hypot(kx * sx, ky * sy);
    const double slope = elastic / s;
    const double peak = mu * load;
    const double slide_share = std::clamp(ground.sliding * tire.sliding_grip, 0.05, 1.0);
    double force = 0.0;
    double used = 0.0;  // 0 sticking .. 1 sliding: how far direction has gone over to the slip's
    switch (tire.model) {
        case TireModel::MagicFormula: {
            // The shape factor puts the far end of the curve at the sliding share.
            const double c = 2.0 - 2.0 / 3.14159265358979 * std::asin(slide_share);
            const double shape = std::max(c, 1.05);
            const double x = slope * s / (shape * peak);
            force = peak * std::sin(shape * std::atan(x));
            used = std::min(1.0, elastic / (3.0 * peak));
            break;
        }
        case TireModel::Brush: {
            const double friction = mu * (slide_share + (1.0 - slide_share) * std::exp(-sliding_speed / tire.friction_fade_speed));
            const double x = std::min(1.0, elastic / (3.0 * friction * load));
            force = friction * load * (3.0 * x - 3.0 * x * x + x * x * x);
            used = x;
            break;
        }
        default: {
            // Peak slip follows from the bite: the softer the start, the later.
            const double at_peak = 2.2 * peak / slope * std::sqrt(ground.slip_scale);
            force = tmeasy_curve(s, slope, peak, at_peak, slide_share * peak, at_peak * 4.5);
            used = std::min(1.0, s / at_peak);
            break;
        }
    }
    const double blend = used * used;
    double ux = kx * sx / elastic * (1.0 - blend) + sx / s * blend;
    double uy = ky * sy / elastic * (1.0 - blend) + sy / s * blend;
    const double length = std::max(std::hypot(ux, uy), 1e-9);
    ux /= length;
    uy /= length;
    return {force * ux, -force * uy};
}

}  // namespace

TireForces tire_forces(const TireParams& tire, double normal_load, const SurfaceGrip& ground,
                       double slip_ratio, double slip_angle, double sliding_speed) {
    if (normal_load <= 0.0 || ground.mu <= 0.0) {
        return {};
    }
    if (tire.model != TireModel::Sine) {
        const double capped = std::min(normal_load, tire.nominal_load * tire.max_load_factor);
        TireForces forces = physical_forces(tire, capped, ground, slip_ratio, slip_angle, sliding_speed);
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
    return {force * sx / s, -force * sy / s - shove};
}

}  // namespace dh::vehicle
