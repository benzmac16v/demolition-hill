// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "dh/vehicle/surface.hpp"

namespace dh::vehicle {

// Simplified combined-slip tire model. Longitudinal and lateral slip are each
// normalized by the slip at which grip peaks, combined into one slip
// magnitude, and run through a single grip curve: a smooth rise to the peak
// at normalized slip 1, then a falloff toward a sliding plateau. Splitting the
// resulting force along the slip direction gives a friction circle for free,
// so braking hard in a corner costs lateral grip, as it should.
enum class TireModel : int {
    Sine = 0,          // one normalized-slip curve, the peak at a fixed slip
    MagicFormula = 1,  // Pacejka's curve on combined theoretical slip
    Brush = 2,         // bristles that stick, then slide; friction falls with sliding speed
    TMeasy = 3,        // Rill's piecewise curve: initial slope, peak and sliding set separately
};

struct TireParams {
    TireModel model = TireModel::Sine;
    // The models after Sine: force per unit slip at the nominal load, as a
    // multiple of that load, on asphalt (surfaces scale it by their bite).
    double cornering_stiffness = 10.0;      // per radian; 0.17 per degree
    double longitudinal_stiffness = 16.0;   // per unit slip ratio
    double stiffness_fade = 2.6;            // nominal loads at which stiffness stops growing
    double friction_fade_speed = 6.0;       // m/s of sliding over which Brush friction falls
    double peak_slip_ratio = 0.12;   // longitudinal slip at peak grip
    double peak_slip_angle = 0.14;   // radians (~8 degrees) at peak grip
    double sliding_grip = 1.0;       // tuning multiplier on the surface's sliding share
    double falloff_width = 2.0;      // how fast grip drops past the peak
    double load_sensitivity = 0.10;  // grip coefficient lost per extra nominal load
    double nominal_load = 4600.0;    // N, roughly a quarter of the car's weight
    double max_load_factor = 3.0;    // clamp on load used for grip (impacts)
};

struct TireForces {
    double fx = 0.0;  // along the wheel's rolling direction, N
    double fy = 0.0;  // along the wheel's lateral axis, N (opposes lateral slip)
};

// Grip curve: 0 at no slip, 1 at normalized slip 1, `sliding` far past it.
double grip_curve(const TireParams& tire, double sliding, double normalized_slip);

// normal_load: N, >= 0. ground: surface friction (mu already scaled for wear
// and tuning).
// slip_ratio: (wheel surface speed - ground speed) / reference speed.
// slip_angle: radians, positive when the contact patch slides toward +y.
TireForces tire_forces(const TireParams& tire, double normal_load, const SurfaceGrip& ground,
                       double slip_ratio, double slip_angle, double sliding_speed = 0.0);

}  // namespace dh::vehicle
