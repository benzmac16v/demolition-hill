// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <vector>

namespace dh::vehicle {

struct TorquePoint {
    double rpm;
    double torque;  // N*m at full throttle
};

// Big, lazy carbureted V8 out of a mid-70s land yacht.
struct EngineParams {
    std::vector<TorquePoint> torque_curve = {
        {700.0, 300.0}, {1500.0, 400.0}, {2400.0, 450.0},
        {3400.0, 420.0}, {4400.0, 340.0}, {5000.0, 280.0},
    };
    double idle_rpm = 700.0;
    double redline_rpm = 5000.0;
    double stall_rpm = 2200.0;          // torque converter stall speed
    double converter_multiplier = 1.7;  // torque multiplication at stall
    double engine_brake_torque = 60.0;  // N*m drag with throttle closed
    double engine_brake_fade = 0.15;    // throttle opening where that drag is gone
    double torque_scale = 1.0;          // tuning multiplier on the whole curve
    double idle_push = 45.0;            // N*m it pushes the converter with at idle: what makes a car in gear creep
    double inertia = 0.25;              // kg*m^2, crank, flywheel and converter
};

// Another engine: `torques` in N*m, at each of kCurveAt.
// The converter's stall speed goes with the redline.
constexpr int kCurvePoints = 6;
constexpr double kCurveAt[kCurvePoints] = {0.0, 0.186, 0.395, 0.628, 0.86, 1.0};  // idle to redline
void set_engine(EngineParams& engine, double idle_rpm, double redline_rpm, const std::vector<double>& torques);

// Full-throttle torque at `rpm`, linearly interpolated and clamped to the curve.
double engine_torque(const EngineParams& engine, double rpm);

// Torque converter multiplication for the given coupled (wheel-driven) rpm.
double converter_multiplier(const EngineParams& engine, double coupled_rpm);

struct GearboxParams {
    std::vector<double> forward_ratios = {2.48, 1.48, 1.00};
    double reverse_ratio = 2.08;
    double final_drive = 2.73;
    double efficiency = 0.85;
    double upshift_rpm = 4300.0;          // at full throttle
    double light_throttle_upshift_rpm = 1000.0;
    double downshift_rpm = 1500.0;        // at full throttle
    double light_throttle_downshift_rpm = 500.0;
    double manual_shift_time = 0.18;      // s, with a driver on the lever
    double manual_direction_speed = 3.0;  // m/s, fastest a driver can swap forward and reverse
    double shift_time = 0.35;             // s one clutch takes over from the other in
    double shift_dip = 0.4;               // share of the pull gone half way through that
    double spinning_upshift_delay = 0.5;  // s the wheels must have spun past the shift point
    double reverse_engage_speed = 0.6;    // m/s, below this the brake pedal selects reverse
    double reverse_engage_delay = 0.25;   // s the brake must be held at a stop
    double reverse_after_stop = 0.6;      // s, if it's the press that stopped the car
    double shoved_speed = 3.0;            // m/s; up to this a floored throttle drives out of reverse
};

// Moves the automatic's shift points to suit an engine's redline.
void match_shift_points(GearboxParams& gearbox, double redline_rpm);

// Gear request that leaves the shifting to the automatic.
constexpr int kAutomatic = 100;

struct DriverInput {
    double throttle = 0.0;  // 0..1
    double brake = 0.0;     // 0..1 (also "reverse" pedal at a standstill)
    double steer = 0.0;     // -1 (left) .. 1 (right)
    // The back wheels' own wheel, for cars that have one: 1 swings the tail out
    // to the left, which turns the car right.
    double rear_steer = 0.0;
    // They turn by themselves, against the front ones at low speed, while
    // rear_steer is let go of.
    bool auto_rear_steer = false;
    bool handbrake = false;
    int gear = kAutomatic;  // or the gear the driver wants: -1 reverse, 0 neutral, 1..N
    // Eases off a spinning wheel or a locked brake, as a practised foot would.
    // It never adds grip.
    bool help = true;
};

// Clamps each control to its range. Non-finite values become 0.
DriverInput sanitize(const DriverInput& input);

// What the pedals do once reverse logic is applied.
struct PedalCommand {
    double drive = 0.0;  // 0..1 engine demand in the selected direction
    double brake = 0.0;  // 0..1 service brake
};

// Three-speed automatic with arcade-style reverse: hold the brake at a
// standstill to engage reverse, after which the brake pedal drives backward
// and the throttle brakes. Pressing the throttle at a standstill goes back to
// drive.
//
// With a gear request in the input it's a manual instead: it only ever goes
// to the gear asked for, the pedals never swap jobs, and a shift that would
// over-rev the engine waits until the car is slow enough.
class Gearbox {
public:
    explicit Gearbox(const GearboxParams& params = {});

    // forward_speed: m/s along the car's nose, relative to the ground under
    // the wheels. road_rpm: engine speed the road speed implies in the current
    // gear (what a real automatic's governor sees; the torque converter can
    // hold the engine itself well above this, so engine rpm would never
    // trigger a downshift under load). allow_direction_change:
    // false while parked on a moving body (the trailer), so holding the brake
    // there keeps the car braked instead of selecting reverse.
    // spinning_rpm: the same from the driven wheels' own speed: once they have
    // spun past the shift point for a while it shifts up, as the governor sits
    // on the output shaft.
    PedalCommand update(double dt, const DriverInput& input, double forward_speed, double road_rpm,
                        bool allow_direction_change = true, double spinning_rpm = 0.0);

    // Manual: whether `gear` can be engaged. wheel_rpm: speed of the driven
    // wheels as the road turns them, + = forward.
    bool can_engage(int gear, double forward_speed, double wheel_rpm, double redline_rpm) const;
    // Manual: moves to input.gear if it can be engaged.
    PedalCommand update_manual(double dt, const DriverInput& input, double forward_speed, double wheel_rpm,
                               double redline_rpm);

    // -1 = reverse, 0 = neutral (manual only), 1..N = forward gears.
    int gear() const { return gear_; }
    bool shifting() const { return shift_timer_ > 0.0; }

    // Signed overall ratio (gear * final drive); negative in reverse.
    double overall_ratio() const { return ratio_of(gear_); }
    // The same as the driveline feels it: an automatic hands over from one gear
    // to the next under power.
    double felt_ratio() const;
    // Share of the engine's pull that gets through a shift: all but nothing in
    // a manual's, most of it in an automatic's.
    double pull_through() const;
    // Share of the engine's braking that reaches the wheels: an automatic in
    // Drive holds first with a one-way clutch, which freewheels, and second
    // barely grips.
    double braking_through() const;

    const GearboxParams& params() const { return params_; }

private:
    // Whether the automatic drops a gear, from the engine speed the road gives it.
    bool wants_lower(double rpm, double upshift_at, double throttle) const;
    double ratio_of(int gear) const;
    double shifted() const;  // 0..1, how far through a shift it is

    GearboxParams params_;
    int gear_ = 1;
    double shift_timer_ = 0.0;
    double reverse_timer_ = 0.0;
    double spinning_timer_ = 0.0;
    int from_gear_ = 1;             // the one a shift leaves
    bool manual_ = false;
    bool brake_since_rolling_ = false;  // the brake hasn't been let go of since the car moved
};

}  // namespace dh::vehicle
