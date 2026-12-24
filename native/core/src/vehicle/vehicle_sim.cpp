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
constexpr double kSlideMinSpeed = 2.0;       // m/s; below this there's no skid to steer into
constexpr double kSpinReferenceSpeed = 6.0;  // m/s; wheelspin allowed at a crawl is based on this
constexpr double kSpinFadeSpeed = 3.0;       // m/s of extra spin over which the engine eases off fully
constexpr double kCrawlResponse = 26.0;  // m^2/s^2; relaxation is at its real length above ~5 m/s

}  // namespace

VehicleSim::VehicleSim(const VehicleParams& params)
    : params_(params), gearbox_(params.gearbox), steering_(params.steering) {
    params_.substeps = std::max(1, params_.substeps);
}

double VehicleSim::blend_static_lateral(std::size_t i, const WheelContact& contact, const WheelLoad& load,
                                        double dt, double dynamic_fy) {
    double& deflection = lateral_deflection_[i];
    const double limit = load.ground.mu * load.normal_load;
    // Travel over the ground, not slip: a rolling tyre keeps laying fresh rubber
    // down, so deflection can only build when the wheel is nearly stationary.
    const double contact_speed = std::hypot(contact.ground_vx, contact.ground_vy);
    const double fade_start = 0.2 * params_.static_fade_speed;
    const double weight = std::clamp((params_.static_fade_speed - contact_speed) /
                                         (params_.static_fade_speed - fade_start), 0.0, 1.0);
    if (!contact.in_contact || limit <= 0.0 || weight <= 0.0 || params_.static_stiffness <= 0.0) {
        deflection = 0.0;
        return dynamic_fy;
    }
    deflection += contact.ground_vy * dt;
    // The patch can't hold more than friction allows: it slips and the spring re-seats.
    const double max_deflection = limit / params_.static_stiffness;
    deflection = std::clamp(deflection, -max_deflection, max_deflection);
    const double static_fy = std::clamp(-(params_.static_stiffness * deflection +
                                          params_.static_damping * contact.ground_vy), -limit, limit);
    return dynamic_fy + (static_fy - dynamic_fy) * weight;
}

double VehicleSim::relax_side_slip(std::size_t i, const WheelContact& contact, double dt) {
    double& lagged = lagged_vy_[i];
    if (!contact.in_contact || params_.relaxation_length <= 0.0) {
        lagged = contact.in_contact ? contact.ground_vy : 0.0;
        return lagged;
    }
    // The carcass winds up over distance travelled in any direction. Below
    // walking pace that lag would leave the car rocking on its tires, so the
    // response quickens again as it slows.
    const double speed = std::hypot(contact.ground_vx, contact.ground_vy);
    const double travel = std::max(speed, kCrawlResponse / std::max(speed, 1.0)) * dt;
    lagged += (contact.ground_vy - lagged) * (1.0 - std::exp(-travel / params_.relaxation_length));
    return lagged;
}

void VehicleSim::reset() {
    gearbox_ = Gearbox(params_.gearbox);
    steering_ = Steering(params_.steering);
    omega_.fill(0.0);
    lateral_deflection_.fill(0.0);
    lagged_vy_.fill(0.0);
    wheels_ = {};
    telemetry_ = {};
}

double VehicleSim::rear_slide(const std::array<WheelContact, kWheelCount>& contacts) const {
    const WheelContact& l = contacts[kRearLeft];
    const WheelContact& r = contacts[kRearRight];
    const double vx = 0.5 * (l.ground_vx + r.ground_vx);
    if (!l.in_contact || !r.in_contact || vx < kSlideMinSpeed) {
        return 0.0;  // in the air, crawling, or travelling backward
    }
    return std::atan2(0.5 * (l.ground_vy + r.ground_vy), vx);
}

double VehicleSim::wheelspin_factor(double pedal, double rear_omega,
                                    const std::array<WheelContact, kWheelCount>& contacts) const {
    if (params_.wheelspin_limit <= 0.0) {
        return 1.0;
    }
    const double road = 0.5 * (contacts[kRearLeft].ground_vx + contacts[kRearRight].ground_vx);
    const double spin = std::fabs(rear_omega * params_.wheel_radius) - std::fabs(road);
    const double allowed = params_.wheelspin_limit * pedal * std::max(std::fabs(road), kSpinReferenceSpeed);
    return std::clamp(1.0 - (spin - allowed) / kSpinFadeSpeed, 0.0, 1.0);
}

bool VehicleSim::can_engage(int gear, double forward_speed) const {
    return gearbox_.can_engage(gear, forward_speed, forward_speed / params_.wheel_radius * kRadPerSecToRpm,
                               params_.engine.redline_rpm);
}

double VehicleSim::drag_force(double speed) const {
    return 0.5 * kAirDensity * params_.drag_area * speed * speed;
}

void VehicleSim::step(double dt, const DriverInput& raw_input, double forward_speed,
                      const std::array<WheelContact, kWheelCount>& contacts, bool on_moving_ground) {
    if (!(dt > 0.0)) {
        return;
    }
    const DriverInput input = sanitize(raw_input);

    // Steering.
    const double steer_input = std::clamp(input.steer + modifiers_.steer_offset, -1.0, 1.0);
    const double centre = steering_.update(dt, steer_input, forward_speed, rear_slide(contacts));
    WheelAngles angles =
        ackermann_angles(centre, params_.wheelbase, params_.track_width, params_.steering.ackermann);
    // Turning left squashes the right springs; understeer is then the front
    // wheels easing to the right, out of the turn.
    const auto lean = [&](int left, int right) {
        const WheelContact& l = contacts[static_cast<std::size_t>(left)];
        const WheelContact& r = contacts[static_cast<std::size_t>(right)];
        return l.in_contact && r.in_contact ? (r.compression - l.compression) / params_.track_width : 0.0;
    };
    const double front_turn = params_.front_roll_steer * lean(kFrontLeft, kFrontRight);
    const double rear_turn = -params_.rear_roll_steer * lean(kRearLeft, kRearRight);
    angles.left += front_turn;
    angles.right += front_turn;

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
    const std::array<double, kWheelCount> spring = load;
    // The links' share of the weight shift, from last tick's side force.
    const auto shift = [&](std::size_t l, std::size_t r, double height) {
        if (height <= 0.0 || !contacts[l].in_contact || !contacts[r].in_contact) {
            return;
        }
        // Side force is + to the left, and shifts the weight right.
        double moved = -(wheels_[l].fy + wheels_[r].fy) * height / params_.track_width;
        moved = std::clamp(moved, -load[l], load[r]);
        load[l] += moved;
        load[r] -= moved;
    };
    shift(kFrontLeft, kFrontRight, params_.front_roll_center);
    shift(kRearLeft, kRearRight, params_.rear_roll_center);

    // Engine speed from the driven (rear) wheels, through the converter.
    const double rear_omega = 0.5 * (omega_[kRearLeft] + omega_[kRearRight]);
    // The shift governor follows road speed (ground-relative), so wheelspin
    // doesn't cause gear hunting and a stalled climb still downshifts.
    const double wheel_rpm = forward_speed / params_.wheel_radius * kRadPerSecToRpm;
    const PedalCommand pedals =
        input.gear == kAutomatic
            ? gearbox_.update(dt, input, forward_speed, wheel_rpm * gearbox_.overall_ratio(), !on_moving_ground)
            : gearbox_.update_manual(dt, input, forward_speed, wheel_rpm, params_.engine.redline_rpm);
    const double ratio_now = gearbox_.overall_ratio();
    const double coupled_now = rear_omega * ratio_now * kRadPerSecToRpm;
    // Out of gear nothing holds the engine back; otherwise the converter does.
    const double free_top = gearbox_.gear() == 0 ? 0.9 * params_.engine.redline_rpm : params_.engine.stall_rpm;
    const double free_rpm = params_.engine.idle_rpm + pedals.drive * (free_top - params_.engine.idle_rpm);
    const double engine_rpm = std::max(std::fabs(coupled_now), free_rpm);

    double engine_out = 0.0;
    if (!gearbox_.shifting() && engine_rpm < params_.engine.redline_rpm) {
        // Pull is looked up at the stall speed at least, so it rises evenly
        // with the pedal. (free_rpm rises with the pedal too; using it here
        // would count the pedal twice.)
        const double pull_rpm = std::max(std::fabs(coupled_now), params_.engine.stall_rpm);
        engine_out = engine_torque(params_.engine, pull_rpm) * pedals.drive *
                     converter_multiplier(params_.engine, coupled_now) *
                     wheelspin_factor(pedals.drive, rear_omega, contacts);
    }
    // Closed throttle: engine braking opposes the wheels' direction, fading
    // out as the throttle opens.
    const double closed = 1.0 - std::clamp(pedals.drive / std::max(params_.engine.engine_brake_fade, 1e-6), 0.0, 1.0);
    engine_out -= params_.engine.engine_brake_torque * closed *
                  std::clamp(std::fabs(coupled_now) / 3000.0, 0.0, 1.0);
    engine_out *= std::clamp(modifiers_.engine_power, 0.0, 1.0);
    const double axle_torque = (gearbox_.shifting() || !params_.powered)
                                   ? 0.0
                                   : engine_out * ratio_now * params_.gearbox.efficiency;

    // Per-wheel contact data that stays fixed across substeps.
    std::array<WheelLoad, kWheelCount> loads{};
    for (int i = 0; i < kWheelCount; ++i) {
        const auto idx = static_cast<std::size_t>(i);
        const WheelContact& c = contacts[idx];
        WheelLoad& w = loads[idx];
        w.radius = params_.wheel_radius;
        w.inertia = params_.wheel_inertia;
        w.normal_load = load[idx];
        w.ground = c.ground;
        w.ground.mu *= params_.grip_scale * std::clamp(modifiers_.grip[idx], 0.0, 1.0) *
                       water_grip(c.ground, std::hypot(c.ground_vx, c.ground_vy));
        if (!c.in_contact) {
            w.ground.rolling_resistance = 0.0;
        }
        w.ground_vx = c.ground_vx;
        w.ground_vy = relax_side_slip(idx, c, dt);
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
        out.suspension_force = spring[i];
        out.ground_load = load[i];
        out.side_force_height = i < kRearLeft ? params_.front_roll_center : params_.rear_roll_center;
        out.fx = accum[i].fx / params_.substeps;
        out.fy = accum[i].fy / params_.substeps;
        out.fy = blend_static_lateral(i, contacts[i], loads[i], dt, out.fy);
        out.omega = omega_[i];
        out.slip_ratio = results[i].slip_ratio;
        out.slip_angle = slip_angle(contacts[i].ground_vx, contacts[i].ground_vy);
        out.steer_angle = i == kFrontLeft ? angles.left : (i == kFrontRight ? angles.right : rear_turn);
    }

    telemetry_.engine_rpm = engine_rpm;
    telemetry_.gear = gearbox_.gear();
    telemetry_.shifting = gearbox_.shifting();
    telemetry_.drive_torque = axle_torque;
}

}  // namespace dh::vehicle
