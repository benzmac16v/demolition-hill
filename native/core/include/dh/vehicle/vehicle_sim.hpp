// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <array>

#include "dh/vehicle/drivetrain.hpp"
#include "dh/vehicle/steering.hpp"
#include "dh/vehicle/suspension.hpp"
#include "dh/vehicle/tire.hpp"
#include "dh/vehicle/wheel.hpp"

namespace dh::vehicle {

// Wheel order everywhere: front-left, front-right, rear-left, rear-right.
enum WheelIndex : int { kFrontLeft = 0, kFrontRight = 1, kRearLeft = 2, kRearRight = 3, kWheelCount = 4 };

enum class Differential : int {
    Open = 0,    // equal torque to both rear wheels; the unloaded one spins up
    Locked = 1,  // welded spider gears, the demo-derby classic: both wheels turn together
    LimitedSlip = 2,  // clutches between them hold up to so much, more under power
};

constexpr double kColdBrakes = 20.0;  // degrees C

struct VehicleParams {
    double wheelbase = 3.0;      // m
    double track_width = 1.6;    // m
    double wheel_radius = 0.36;  // m
    double wheel_inertia = 1.6;  // kg*m^2
    SuspensionParams suspension;
    TireSpring tire_spring;
    // Both axles are solid beams: their tires stand flat however the body leans.
    bool solid_axles = false;
    // Share of the weight on the front axle: its springs and dampers are that
    // much stronger than the rear's, so a nose-heavy car still sits level.
    double front_weight = 0.5;
    double front_anti_roll = 15000.0;  // N/m
    double rear_anti_roll = 8000.0;    // N/m
    // Where each axle's links pass side force to the body, above the ground.
    // That share of the weight shifts at once, through the links; only the
    // rest leans on the springs. 0 = everything goes through the springs.
    double front_roll_center = 0.0;  // m
    double rear_roll_center = 0.0;   // m; a live axle on leaf springs sits high
    // How far body roll turns each axle, rad per rad, both toward understeer
    // (includes the front wheels leaning over with the body).
    double front_roll_steer = 0.0;
    double rear_roll_steer = 0.0;
    // The body between the axles is a spring too: 5500 N*m a degree for an old
    // car on a frame. Damage softens it (HandlingModifiers::body).
    double body_twist_rate = 315000.0;  // N*m/rad; 0 = perfectly rigid
    double body_twist_time = 0.06;      // s, how fast it gives
    // A leaning car stands on the edges of its tires. The measured grip already
    // has a sound car's lean in it; past that, each degree costs this much.
    double lean_free = 0.065;       // rad, about 3.7 degrees
    double lean_grip_loss = 2.0;    // share of the grip per rad beyond it, 3.5% a degree
    double lean_grip_floor = 0.6;   // what's left however far it leans
    double lean_drag = 0.35;        // added rolling resistance per rad beyond it
    // How far side force bends the front wheels out of the turn, through worn
    // bushings and a soft steering box: rad per unit of side force over load.
    double front_give = 0.0;
    // How hard the side of a rut turns the front wheels down into it, rad per
    // unit of slope, against a driver's hands; at most rut_tug_most.
    double rut_tug = 0.12;
    double rut_tug_most = 0.035;  // rad, 2 degrees
    TireParams tire;
    double grip_scale = 1.0;  // tuning multiplier on every surface's friction
    EngineParams engine;
    GearboxParams gearbox;
    SteeringParams steering;
    RearSteerParams rear_steering;
    Differential differential = Differential::Open;
    bool front_locked = false;  // the front wheels turn together, too
    // Share of the engine's torque that goes to the front wheels: 0 rear-wheel
    // drive, 1 front-wheel drive, between them all four through a centre
    // differential.
    double front_drive = 0.0;
    // How far the drive wheels may outrun the road at full throttle, as a
    // share of road speed; the engine eases off beyond it, like a driver
    // feathering the pedal. Less throttle allows less. 0 = no limit; needs
    // DriverInput::help.
    double wheelspin_limit = 0.0;
    double max_brake_torque_front = 2200.0;  // N*m per wheel
    double max_brake_torque_rear = 1300.0;   // N*m per wheel
    double handbrake_torque = 3000.0;        // N*m per rear wheel
    double handbrake_time = 0.2;             // s to pull it all the way
    double clutch_preload = 100.0;           // N*m a limited-slip axle always holds between its wheels
    double clutch_share = 0.2;               // and this much of the drive torque on top
    double drag_area = 0.95;                 // Cd * frontal area, m^2
    int substeps = 2;                        // wheel-spin substeps per physics tick
    // Static friction ("bristle" model): at near-zero contact speed the
    // patch deflects like a stiff spring instead of creeping, so a car can park
    // on a slope or ride a cornering trailer. Sideways always, lengthwise while a
    // brake holds the wheel. Fades out by static_fade_speed.
    double static_stiffness = 120000.0;  // N/m per wheel
    double static_damping = 8000.0;      // N*s/m per wheel
    // Metres a tire rolls before its side force catches up with a new slip
    // angle: the carcass has to wind up first. Gives turn-in its slight lag.
    double relaxation_length = 0.5;
    double static_fade_speed = 1.5;      // m/s contact speed where it is fully off
    bool powered = true;                     // false: no engine (trailer axles)
};

// What the chassis code measured for one wheel this tick.
struct WheelContact {
    bool in_contact = false;
    double compression = 0.0;           // m
    double compression_velocity = 0.0;  // m/s, + compressing
    double ground_vx = 0.0;             // m/s along the steered rolling direction
    double ground_vy = 0.0;             // m/s along the wheel's lateral axis
    double falls_right = 0.0;           // m per m the ground under it drops toward its right (the side of a rut)
    SurfaceGrip ground = surface_grip(static_cast<int>(Surface::PackedDirt));
    // Only with a tire_spring, in place of the two compressions: what the tire
    // stands on, and the one other thing it may be pressed against (a car's
    // nose, a wall). `in_contact` is about the first.
    TireTouch touch;
    TireTouch other;
};

struct WheelOutput {
    double suspension_force = 0.0;  // N along the chassis up axis, on the body
    double ground_load = 0.0;       // N the tire presses on the ground with
    double side_force_height = 0.0; // m above the ground where side force meets the body
    double fx = 0.0;                // N along rolling direction
    double fy = 0.0;                // N along lateral axis
    double steer_angle = 0.0;       // rad, positive = right
    double omega = 0.0;             // rad/s
    double slip_ratio = 0.0;
    double slip_angle = 0.0;
    double slide = 0.0;             // slip against where the tire holds most: past 1 it's letting go
    // With a tire_spring: suspension_force is along the ground's normal, and
    double shock = 0.0;             // m the shock is squashed, the rest being the tire's
    double other_force = 0.0;       // N against the other thing it touches
};

// Runtime changes to handling (from damage). Neutral by default.
struct HandlingModifiers {
    double engine_power = 1.0;                               // 0 = dead engine (coasts)
    std::array<double, kWheelCount> grip{1.0, 1.0, 1.0, 1.0};  // per-wheel friction multiplier
    std::array<double, kWheelCount> structure{1.0, 1.0, 1.0, 1.0};  // stiffness left of each corner, spring and body together
    std::array<bool, kWheelCount> broken{};                  // the corner's spring has snapped
    double standing = 0.0;                                   // m the springs are squashed at rest; a bashed corner settles from there
    double body = 1.0;                                       // stiffness left against twisting end to end
    std::array<double, kWheelCount> toe{};                   // rad each wheel is bent out of line, + = right
    std::array<double, kWheelCount> drag{};                  // added to its rolling resistance
    std::array<double, kWheelCount> rub{};                   // N*m that holds it back whatever the driver does
    std::array<double, kWheelCount> flat{};                  // 0..1, how flat its tire is
};

struct VehicleTelemetry {
    double engine_rpm = 0.0;
    int gear = 1;
    bool shifting = false;
    double drive_torque = 0.0;  // N*m at the axle
    // N*m the propeller shaft twists the body with, + = leans it to the right.
    // A live axle takes the opposite, off its right wheel's load.
    double shaft_twist = 0.0;
    std::array<double, 2> brake_heat{};  // degrees C, front and rear
};

class VehicleSim {
public:
    explicit VehicleSim(const VehicleParams& params = {});

    // One physics tick. forward_speed: chassis speed along its nose relative
    // to the ground under it, m/s. on_moving_ground: wheels rest on a moving
    // body (blocks automatic forward/reverse changes).
    void step(double dt, const DriverInput& input, double forward_speed,
              const std::array<WheelContact, kWheelCount>& contacts, bool on_moving_ground = false);

    const std::array<WheelOutput, kWheelCount>& wheels() const { return wheels_; }
    const VehicleTelemetry& telemetry() const { return telemetry_; }
    const VehicleParams& params() const { return params_; }

    void set_modifiers(const HandlingModifiers& modifiers) { modifiers_ = modifiers; }
    const HandlingModifiers& modifiers() const { return modifiers_; }

    // Whether a manual driver could put it in `gear` at this speed.
    bool can_engage(int gear, double forward_speed) const;

    bool has_soft_tires() const { return params_.tire_spring.rate > 0.0; }
    double rear_steer_angle() const { return rear_steering_.angle(); }

    // How far the front of the body leans right of the rear, rad.
    double body_twist() const { return body_twist_; }

    // Aerodynamic drag magnitude at `speed`, N.
    double drag_force(double speed) const;

    // Reset dynamic state (wheel spin, gear, steering) for a respawn.
    void reset();

private:
    // Puts the bristles' hold in the place of the tire's own forces as wheel `i`
    // comes to rest.
    void hold_still(std::size_t i, const WheelContact& contact, const WheelLoad& load, double dt, WheelOutput& out);

    // Engine-side wheel speed: the driven axles', through the centre differential.
    double driven_omega() const;

    // Angle the rear axle travels sideways of the nose, + = to the right.
    double rear_slide(const std::array<WheelContact, kWheelCount>& contacts) const;
    // The same for the front axle.
    double front_heading(const std::array<WheelContact, kWheelCount>& contacts) const;
    // Share of engine torque let through, 0..1 (see wheelspin_limit).
    double wheelspin_factor(double pedal, double steer, double driven_omega,
                            const std::array<WheelContact, kWheelCount>& contacts) const;

    // Shocks on soft tires: fills in `load` and the shocks' new places.
    void settle_soft_corners(double dt, const std::array<WheelContact, kWheelCount>& contacts,
                             std::array<double, kWheelCount>& load);

    double relax_side_slip(std::size_t i, const WheelContact& contact, double dt);

    VehicleParams params_;
    HandlingModifiers modifiers_;
    Gearbox gearbox_;
    Steering steering_;
    RearSteering rear_steering_;
    std::array<double, kWheelCount> shock_{};                // m, with soft tires
    std::array<double, kWheelCount> omega_{};
    std::array<double, kWheelCount> lateral_deflection_{};  // m, bristle state
    std::array<double, kWheelCount> lengthwise_deflection_{};
    std::array<double, kWheelCount> brake_ease_{1.0, 1.0, 1.0, 1.0};  // 0..1, share of the pedal let through
    double handbrake_ = 0.0;                                 // 0..1, how far it's pulled
    std::array<double, 2> brake_heat_{kColdBrakes, kColdBrakes};  // degrees C per axle
    std::array<double, kWheelCount> lagged_vy_{};            // m/s, side slip the carcass has caught up with
    std::array<double, 2> linked_{1.0, 1.0};                 // 0..1 per axle, share of the side force the links hand to the body high up
    double tug_ = 0.0;                                       // rad, + = right: the front wheels led by a rut
    double shaft_twist_ = 0.0;                               // N*m, see VehicleTelemetry
    double body_twist_ = 0.0;                                // rad, + = front leans right of the rear
    std::array<WheelOutput, kWheelCount> wheels_{};
    VehicleTelemetry telemetry_;
};

}  // namespace dh::vehicle
