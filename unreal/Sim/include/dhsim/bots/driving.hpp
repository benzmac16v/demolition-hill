// SPDX-License-Identifier: GPL-3.0-or-later
// Small helpers shared by the computer drivers.
#pragma once

#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game {

struct Pedals {
    double throttle = 0.0;
    double brake = 0.0;
};

// Steering (-1..1) that turns `car` toward `target`, catching slides and
// using less lock at speed.
double steer_toward(const Vehicle& car, const Vec3& target, double gain = 2.0);

// Caps the throttle when the target is well off the nose, so a car turning
// round doesn't floor it into a donut.
double heading_throttle_cap(const Vehicle& car, const Vec3& target);

Pedals speed_control(double current, double target, double gain = 0.35);

// Moves a throttle limit (0..1) down while the driven wheels spin and back up
// once they grip.
double ease_throttle(const Vehicle& car, double limit, double dt);
// The same for the brakes: a locked front wheel can't steer.
double ease_brake(const Vehicle& car, double limit, double dt);

}  // namespace dh::game
