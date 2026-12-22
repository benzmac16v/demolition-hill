// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/vehicle_sim.hpp"

#include <algorithm>
#include <cmath>

#include "dh/vehicle/surface.hpp"
#include "dh/vehicle/wheel.hpp"

namespace dh::vehicle {
namespace {

constexpr double kRadPerSecToRpm = 60.0 / (2.0 * 3.14159265358979323846);
constexpr double kAirDensity = 1.225;

}  // namespace

VehicleSim::VehicleSim(const VehicleParams& params)
    : params_(params), gearbox_(params.gearbox), steering_(params.steering) {
    params_.substeps = std::max(1, params_.substeps);
}

void VehicleSim::reset() {
    gearbox_ = Gearbox(params_.gearbox);
    steering_ = Steering(params_.steering);
    omega_.fill(0.0);
    wheels_ = {};
    telemetry_ = {};
}

double VehicleSim::drag_force(double speed) const {
    return 0.5 * kAirDensity * params_.drag_area * speed * speed;
}

void VehicleSim::step(double dt, const DriverInput& raw_input, double forward_speed,
                      const std::array<WheelContact, kWheelCount>& contacts) {
    if (!(dt > 0.0)) {
        return;
    }
    const DriverInput input = sanitize(raw_input);

    // Steering.
    const double centre = steering_.update(dt, input.steer, forward_speed);
    const WheelAngles angles =
        ackermann_angles(centre, params_.wheelbase, params_.track_width, params_.steering.ackermann);

    // Suspension loads, with anti-roll transfer per axle.
    std::array<double, kWheelCount> load{};
    for (int i = 0; i < kWheelCount; ++i) {
        const WheelContact& c = contacts[static_cast<std::size_t>(i)];
        load[static_cast<std::size_t>(i)] =
            c.in_contact ? suspension_force(params_.suspension, c.compression, c.compression_velocity) : 0.0;
    }
    auto apply_anti_roll = [&](int left, int right, double rate) {
        const auto l = static_cast<std::size_t>(left);
        const auto r = static_cast<std::size_t>(right);
        if (!contacts[l].in_contact || !contacts[r].in_contact) {
            return;
        }
        const double transfer = anti_roll_transfer(rate, contacts[l].compression, contacts[r].compression);
        load[l] = std::max(0.0, load[l] + transfer);
        load[r] = std::max(0.0, load[r] - transfer);
    };
    apply_anti_roll(kFrontLeft, kFrontRight, params_.front_anti_roll);
    apply_anti_roll(kRearLeft, kRearRight, params_.rear_anti_roll);

    // Engine speed from the driven (rear) wheels, through the converter.
    const double rear_omega = 0.5 * (omega_[kRearLeft] + omega_[kRearRight]);
    const PedalCommand pedals = gearbox_.update(dt, input, forward_speed, telemetry_.engine_rpm);
    const double ratio_now = gearbox_.overall_ratio();
    const double coupled_now = rear_omega * ratio_now * kRadPerSecToRpm;
    const double free_rpm = params_.engine.idle_rpm +
                            pedals.drive * (params_.engine.stall_rpm - params_.engine.idle_rpm);
    const double engine_rpm = std::max(std::fabs(coupled_now), free_rpm);

    double engine_out = 0.0;
    if (!gearbox_.shifting() && engine_rpm < params_.engine.redline_rpm) {
        engine_out = engine_torque(params_.engine, engine_rpm) * pedals.drive *
                     converter_multiplier(params_.engine, coupled_now);
    }
    if (pedals.drive < 0.05) {
        // Closed throttle: engine braking opposes the wheels' direction.
        engine_out -= params_.engine.engine_brake_torque * std::clamp(std::fabs(coupled_now) / 3000.0, 0.0, 1.0);
    }
    const double axle_torque = gearbox_.shifting()
                                   ? 0.0
                                   : engine_out * ratio_now * params_.gearbox.efficiency;

    // Per-wheel contact data that stays fixed across substeps.
    std::array<WheelLoad, kWheelCount> loads{};
    for (int i = 0; i < kWheelCount; ++i) {
        const auto idx = static_cast<std::size_t>(i);
        const WheelContact& c = contacts[idx];
        const SurfaceGrip grip = surface_grip(c.surface);
        WheelLoad& w = loads[idx];
        w.radius = params_.wheel_radius;
        w.inertia = params_.wheel_inertia;
        w.normal_load = load[idx];
        w.mu = grip.mu * params_.grip_scale;
        w.slip_scale = grip.slip_scale;
        w.rolling_resistance = c.in_contact ? grip.rolling_resistance : 0.0;
        w.ground_vx = c.ground_vx;
        w.ground_vy = c.ground_vy;
        const bool front = i < kRearLeft;
        w.brake_torque = pedals.brake * (front ? params_.max_brake_torque_front : params_.max_brake_torque_rear);
        if (!front && input.handbrake) {
            w.brake_torque += params_.handbrake_torque;
        }
    }

    // Wheel spin substeps; tire forces are averaged over the tick.
    const double sub_dt = dt / params_.substeps;
    std::array<WheelResult, kWheelCount> results{};
    std::array<WheelOutput, kWheelCount> accum{};
    for (int s = 0; s < params_.substeps; ++s) {
        step_wheel_group(params_.tire, &loads[kFrontLeft], 1, omega_[kFrontLeft], 0.0, sub_dt, &results[kFrontLeft]);
        step_wheel_group(params_.tire, &loads[kFrontRight], 1, omega_[kFrontRight], 0.0, sub_dt, &results[kFrontRight]);
        if (params_.differential == Differential::Locked) {
            double shared = 0.5 * (omega_[kRearLeft] + omega_[kRearRight]);
            step_wheel_group(params_.tire, &loads[kRearLeft], 2, shared, axle_torque, sub_dt, &results[kRearLeft]);
            omega_[kRearLeft] = shared;
            omega_[kRearRight] = shared;
        } else {
            step_wheel_group(params_.tire, &loads[kRearLeft], 1, omega_[kRearLeft], 0.5 * axle_torque, sub_dt,
                             &results[kRearLeft]);
            step_wheel_group(params_.tire, &loads[kRearRight], 1, omega_[kRearRight], 0.5 * axle_torque, sub_dt,
                             &results[kRearRight]);
        }
        for (std::size_t i = 0; i < kWheelCount; ++i) {
            accum[i].fx += results[i].forces.fx;
            accum[i].fy += results[i].forces.fy;
        }
    }

    for (std::size_t i = 0; i < kWheelCount; ++i) {
        WheelOutput& out = wheels_[i];
        out.suspension_force = load[i];
        out.fx = accum[i].fx / params_.substeps;
        out.fy = accum[i].fy / params_.substeps;
        out.omega = omega_[i];
        out.slip_ratio = results[i].slip_ratio;
        out.slip_angle = results[i].slip_angle;
        out.steer_angle = i == kFrontLeft ? angles.left : (i == kFrontRight ? angles.right : 0.0);
    }

    telemetry_.engine_rpm = engine_rpm;
    telemetry_.gear = gearbox_.gear();
    telemetry_.shifting = gearbox_.shifting();
    telemetry_.drive_torque = axle_torque;
}

}  // namespace dh::vehicle
