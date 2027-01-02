// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace dh::vehicle {

struct SteeringParams {
    double max_angle = 0.628;       // rad (36 degrees) at the road wheels, at a standstill: the stops
    double rate = 3.0;              // full-lock fractions per second the wheel can turn
    double return_rate = 4.0;       // faster self-centring when input is released
    double speed_reference = 16.0;  // m/s; max angle halves at this speed
    // Steering into a skid: hands move faster, and the wheels may turn far
    // enough to point along the slide plus this much, whatever the speed, up to
    // the stops.
    double counter_rate = 7.0;
    double counter_margin = 0.14;   // rad (~8 degrees)
    // Nobody winds a 16:1 box faster than 1100 degrees a second (NHTSA measured
    // about 960 held for a second, DOT HS 809 875). Caster can, and does it alone.
    double hand_speed = 1.22;       // rad/s at the road wheels
    double caster_speed = 2.1;      // rad/s
    // Let go of, the wheels trail the way the front axle is really going, as on
    // casters: this share of the angle, once the car slides.
    double caster_share = 0.85;
    double ackermann = 0.6;         // 0 = parallel steer, 1 = full Ackermann geometry
};

struct WheelAngles {
    double left = 0.0;   // rad, positive = steer right
    double right = 0.0;
};

class Steering {
public:
    explicit Steering(const SteeringParams& params = {}) : params_(params) {}

    // input: -1..1 (sanitized by caller). speed: m/s magnitude.
    // slide: rad, how far the car's tail travels sideways of its nose,
    // positive = toward the right. heading: the same for its front axle.
    // Returns the centre steer angle in radians (positive = right).
    double update(double dt, double input, double speed, double slide = 0.0, double heading = 0.0);

    double angle() const { return angle_; }
    double max_angle_at(double speed) const;

private:
    SteeringParams params_;
    double angle_ = 0.0;
};

// A steered back axle, moved by its own hydraulic cylinder.
struct RearSteerParams {
    double max_angle = 0.0;     // rad; 0 = the back wheels don't steer
    double rate = 0.7;          // rad/s the cylinder can manage
    double auto_share = 0.8;    // of the front wheels' angle that the automatic turns them against it
    double auto_full = 5.0;     // m/s up to which it does
    double auto_gone = 13.0;    // m/s from which it leaves them straight
};

class RearSteering {
public:
    explicit RearSteering(const RearSteerParams& params = {}) : params_(params) {}

    // input: -1..1, 1 turns the car right. front: the front wheels' angle, rad.
    // Returns the back wheels' angle, rad, positive = they point right.
    double update(double dt, double input, bool automatic, double front, double speed);

    double angle() const { return angle_; }

private:
    RearSteerParams params_;
    double angle_ = 0.0;
};

// Splits a centre steer angle into left/right wheel angles. The inner wheel
// turns more than the outer one, scaled by params.ackermann.
WheelAngles ackermann_angles(double centre_angle, double wheelbase, double track_width, double ackermann);

}  // namespace dh::vehicle
