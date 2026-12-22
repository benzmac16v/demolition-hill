// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "dh/vehicle/tire.hpp"

namespace dh::vehicle {

// Contact-patch state for one wheel during a wheel-spin step.
struct WheelLoad {
    double radius = 0.36;          // m
    double inertia = 1.6;          // kg*m^2 (wheel + tire + share of axle)
    double normal_load = 0.0;      // N, 0 when airborne
    double mu = 1.0;
    double slip_scale = 1.0;
    double rolling_resistance = 0.0;
    double ground_vx = 0.0;        // m/s, contact patch speed along rolling direction
    double ground_vy = 0.0;        // m/s, along the wheel's lateral axis
    double brake_torque = 0.0;     // N*m, >= 0, opposes rotation (includes handbrake)
};

struct WheelResult {
    double omega = 0.0;        // rad/s after the step
    double slip_ratio = 0.0;
    double slip_angle = 0.0;   // rad
    TireForces forces;
};

// Below this speed slip is measured against it instead of the true speed.
// Keeps slip finite at a standstill and turns tire forces into damping,
// which is what stops a parked car from creeping.
constexpr double kLowSpeedReference = 1.0;  // m/s

double slip_ratio(double omega, double radius, double ground_vx);
double slip_angle(double ground_vx, double ground_vy);

// Tire forces for a wheel spinning at `omega`.
WheelResult evaluate_wheel(const TireParams& tire, const WheelLoad& load, double omega);

// Advances a group of wheels that share one angular velocity (a single
// wheel, or both wheels on a welded/locked axle) by dt. drive_torque is the
// total for the group. Uses a linearized implicit step for the tire force, so
// it stays stable at any speed with stiff tires, and treats brakes as
// Coulomb friction so they hold the wheel at exactly zero instead of
// chattering. results must have room for `count` entries.
void step_wheel_group(const TireParams& tire, const WheelLoad* wheels, int count, double& omega,
                      double drive_torque, double dt, WheelResult* results);

}  // namespace dh::vehicle
