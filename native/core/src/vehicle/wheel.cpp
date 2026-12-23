// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/wheel.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {

double slip_ratio(double omega, double radius, double ground_vx) {
    const double reference = std::max(std::fabs(ground_vx), kLowSpeedReference);
    return (omega * radius - ground_vx) / reference;
}

double slip_angle(double ground_vx, double ground_vy) {
    return std::atan2(ground_vy, std::max(std::fabs(ground_vx), kLowSpeedReference));
}

WheelResult evaluate_wheel(const TireParams& tire, const WheelLoad& load, double omega) {
    WheelResult r;
    r.omega = omega;
    r.slip_ratio = slip_ratio(omega, load.radius, load.ground_vx);
    r.slip_angle = slip_angle(load.ground_vx, load.ground_vy);
    const double sliding = std::hypot(omega * load.radius - load.ground_vx, load.ground_vy);
    r.forces = tire_forces(tire, load.normal_load, load.ground, r.slip_ratio, r.slip_angle, sliding);
    return r;
}

void step_wheel_group(const TireParams& tire, const WheelLoad* wheels, int count, double& omega,
                      double drive_torque, double dt, WheelResult* results) {
    double inertia = 0.0;
    double tire_torque = 0.0;   // reaction torque from tire forces at current omega
    double stiffness = 0.0;     // d(tire_torque)/d(omega), clamped >= 0
    double friction = 0.0;      // Coulomb torque: brakes + rolling resistance
    constexpr double kProbe = 1e-3;  // rad/s, finite-difference step

    for (int i = 0; i < count; ++i) {
        const WheelLoad& w = wheels[i];
        inertia += w.inertia;
        const double f0 = evaluate_wheel(tire, w, omega).forces.fx;
        const double f1 = evaluate_wheel(tire, w, omega + kProbe).forces.fx;
        tire_torque += f0 * w.radius;
        stiffness += std::max(0.0, (f1 - f0) / kProbe * w.radius);
        friction += w.brake_torque + w.ground.rolling_resistance * w.normal_load * w.radius;
    }

    const double implicit = 1.0 + dt * stiffness / inertia;
    const double free_omega = omega + dt * (drive_torque - tire_torque) / inertia / implicit;
    const double brake_step = dt * friction / inertia / implicit;

    if (std::fabs(free_omega) <= brake_step) {
        omega = 0.0;  // friction holds the wheel
    } else {
        omega = free_omega - std::copysign(brake_step, free_omega);
    }

    for (int i = 0; i < count; ++i) {
        results[i] = evaluate_wheel(tire, wheels[i], omega);
    }
}

}  // namespace dh::vehicle
