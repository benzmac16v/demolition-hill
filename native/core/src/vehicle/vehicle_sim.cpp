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
// A helped driver lets go of a wheel this far below road speed, and presses
// again as it comes back.
constexpr double kLockingSlip = 0.2;
constexpr double kBrakeRelease = 14.0;  // share of the pedal per second
constexpr double kBrakeReapply = 5.0;
constexpr double kBrakeEaseSpeed = 2.0;  // m/s; below this, let it lock
// What a snapped spring still pushes, and its damper on bent mounts. The car
// comes down on that corner's bump stop.
constexpr double kBrokenSpring = 0.25;
constexpr double kKeptHeight = 0.8;     // of what a bashed corner's softness would let it drop
constexpr double kMaxBodyTwist = 0.14;  // rad, 8 degrees: past that something tears
constexpr double kDoughnutSpin = 14.0;   // m/s the back tires may outrun the road in one
constexpr double kDoughnutSpeed = 8.0;   // m/s; faster than this it's a corner
constexpr double kSpinWithSlide = 1.0;   // wheelspin allowed per m/s the back tires slide sideways
// A locked wheel pushes a wedge of whatever lies loose ahead of it, as one going
// sideways does beside it (SurfaceGrip::plow). On loose gravel cars whose
// anti-lock brakes never build one took 27% further to stop in NHTSA's tests
// (SAE 1999-01-1287). Packed ground has nothing to push.
constexpr double kWedge = 2.0, kWedgeFrom = 0.3, kFirmPlow = 0.05;
constexpr double kMostWedge = 0.25;  // of the ground's grip: mud and snow shear before they'd hold more
// Brakes hold until they're hot, then lose up to two fifths. Iron goes with the
// torque they're made for: a stop from 60 mph heats a sedan's front ones by 50
// degrees. No curve for these cars turned up; FMVSS 105 only says that they fade.
constexpr double kFadeFrom = 300.0, kFadeTo = 550.0, kFaded = 0.6;  // degrees C
constexpr double kFrontIron = 3.9, kRearIron = 5.0;  // J/K per N*m of one wheel's brake torque
constexpr double kCooling = 0.002, kCoolingMoving = 0.0006;  // share a second, and more per m/s
constexpr double kCreepsTo = 2.0;     // m/s of wheel speed where the idle no longer pushes
constexpr double kClutchedFrom = 0.3;  // of the stall speed past it by which the converter carries the engine along
// A flat tire stands lower and its loose carcass turns a good deal before it
// pulls sideways (estimates; the grip it loses is the damage model's).
constexpr double kFlatDrop = 0.04;    // m
constexpr double kFlatSlip = 3.0;     // times the slip for the same force
constexpr double kFlatDrag = 0.05;    // of the load, rolling
constexpr double kSpinsLoose = 0.5;  // m/s of wheelspin by which a tire holds nothing still
constexpr double kWedgeBelow = 1.0;  // m/s it fades out at
constexpr double kLinkEase = 0.025;   // s for the links to take up or let go of the side force
constexpr double kTugEase = 0.06;     // s for a rut to turn the wheels
constexpr double kShaftEase = 0.05;   // s for the driveline to wind up
constexpr double kCrawlResponse = 26.0;  // m^2/s^2; relaxation is at its real length above ~5 m/s

double wedge_force(const WheelLoad& w, double slip_ratio) {
    const double way = std::clamp(w.ground_vx / kWedgeBelow, -1.0, 1.0);
    const double drags = std::clamp((-slip_ratio * (w.ground_vx < 0.0 ? -1.0 : 1.0) - kWedgeFrom) / (1.0 - kWedgeFrom), 0.0, 1.0);
    const double holds = std::min(kWedge * std::max(w.ground.plow - kFirmPlow, 0.0), kMostWedge * w.ground.mu);
    return -way * holds * w.normal_load * drags;
}

}  // namespace

VehicleSim::VehicleSim(const VehicleParams& params)
    : params_(params), gearbox_(params.gearbox), steering_(params.steering), rear_steering_(params.rear_steering) {
    params_.substeps = std::max(1, params_.substeps);
}

void VehicleSim::hold_still(std::size_t i, const WheelContact& contact, const WheelLoad& load, double dt,
                            WheelOutput& out) {
    double& across = lateral_deflection_[i];
    double& along = lengthwise_deflection_[i];
    const double limit = load.ground.mu * load.normal_load;
    // Travel over the ground, not slip: a rolling tyre keeps laying fresh rubber
    // down, so deflection can only build when the wheel is nearly stationary.
    const double contact_speed = std::hypot(contact.ground_vx, contact.ground_vy);
    const double fade_start = 0.2 * params_.static_fade_speed;
    double weight = std::clamp((params_.static_fade_speed - contact_speed) /
                                   (params_.static_fade_speed - fade_start), 0.0, 1.0);
    // Rubber that spins over the ground slides, and holds nothing sideways either.
    weight *= 1.0 - std::clamp(std::fabs(omega_[i] * load.radius - contact.ground_vx) / kSpinsLoose, 0.0, 1.0) *
                        (omega_[i] != 0.0 ? 1.0 : 0.0);
    if (!contact.in_contact || limit <= 0.0 || weight <= 0.0 || params_.static_stiffness <= 0.0) {
        across = along = 0.0;
        return;
    }
    // The patch can't hold more than friction allows: it slips and the spring re-seats.
    const double max_deflection = limit / params_.static_stiffness;
    const auto bristle = [&](double& deflection, double speed, double most) {
        deflection = std::clamp(deflection + speed * dt, -max_deflection, max_deflection);
        return std::clamp(-(params_.static_stiffness * deflection + params_.static_damping * speed), -most, most);
    };
    double fy = bristle(across, contact.ground_vy, limit);
    double fx = out.fx;
    // Lengthwise only a wheel that's held can lean on it, as hard as its brake holds.
    if (omega_[i] == 0.0 && load.brake_torque > 0.0) {
        fx = bristle(along, contact.ground_vx, std::min(limit, load.brake_torque / load.radius));
    } else {
        along = 0.0;
    }
    const double size = std::hypot(fx, fy);
    if (size > limit) {
        fx *= limit / size;
        fy *= limit / size;
    }
    out.fx += (fx - out.fx) * weight;
    out.fy += (fy - out.fy) * weight;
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
    body_twist_ = 0.0;
    linked_.fill(1.0);
    shaft_twist_ = 0.0;
    tug_ = 0.0;
    gearbox_ = Gearbox(params_.gearbox);
    steering_ = Steering(params_.steering);
    rear_steering_ = RearSteering(params_.rear_steering);
    shock_.fill(0.0);
    omega_.fill(0.0);
    lateral_deflection_.fill(0.0);
    lengthwise_deflection_.fill(0.0);
    lagged_vy_.fill(0.0);
    brake_ease_.fill(1.0);
    handbrake_ = 0.0;
    brake_heat_.fill(kColdBrakes);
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
    // ground_vy is + to the left.
    return std::atan2(-0.5 * (l.ground_vy + r.ground_vy), vx);
}

double VehicleSim::front_heading(const std::array<WheelContact, kWheelCount>& contacts) const {
    double sum = 0.0;
    for (const std::size_t i : {std::size_t{kFrontLeft}, std::size_t{kFrontRight}}) {
        const WheelContact& c = contacts[i];
        if (!c.in_contact || c.ground_vx < kSlideMinSpeed) {
            return 0.0;
        }
        // Measured from where the wheel points, which is turned already.
        sum += wheels_[i].steer_angle + std::atan2(-c.ground_vy, c.ground_vx);
    }
    return 0.5 * sum;
}

double VehicleSim::driven_omega() const {
    return params_.front_drive * 0.5 * (omega_[kFrontLeft] + omega_[kFrontRight]) +
           (1.0 - params_.front_drive) * 0.5 * (omega_[kRearLeft] + omega_[kRearRight]);
}

double VehicleSim::wheelspin_factor(double pedal, double steer, double driven_omega,
                                    const std::array<WheelContact, kWheelCount>& contacts) const {
    if (params_.wheelspin_limit <= 0.0) {
        return 1.0;
    }
    const double road = params_.front_drive * 0.5 * (contacts[kFrontLeft].ground_vx + contacts[kFrontRight].ground_vx) +
                        (1.0 - params_.front_drive) * 0.5 * (contacts[kRearLeft].ground_vx + contacts[kRearRight].ground_vx);
    const double spin = std::fabs(driven_omega * params_.wheel_radius) - std::fabs(road);
    double allowed = params_.wheelspin_limit * pedal * std::max(std::fabs(road), kSpinReferenceSpeed);
    // Back tires that slide sideways have let go already: spinning them costs no
    // grip that's still there, and only what they outrun the slide by pushes the
    // car on (tire_forces: a sliding tire pushes against the way it slides). So a
    // foot that's holding a slide lets them spin as fast again as they slide.
    allowed += kSpinWithSlide * pedal * (1.0 - params_.front_drive) * 0.5 *
               (std::fabs(contacts[kRearLeft].ground_vy) + std::fabs(contacts[kRearRight].ground_vy));
    // Everything to the floor and the wheel hard over at a crawl can only mean
    // a doughnut. Let the back tires go.
    if (params_.front_drive < 0.5 && pedal > 0.95 && std::fabs(steer) > 0.9) {
        allowed += kDoughnutSpin * std::clamp((kDoughnutSpeed - std::fabs(road)) / 2.0, 0.0, 1.0);
    }
    return std::clamp(1.0 - (spin - allowed) / kSpinFadeSpeed, 0.0, 1.0);
}

bool VehicleSim::can_engage(int gear, double forward_speed) const {
    return gearbox_.can_engage(gear, forward_speed, forward_speed / params_.wheel_radius * kRadPerSecToRpm,
                               params_.engine.redline_rpm);
}

double VehicleSim::drag_force(double speed) const {
    return 0.5 * kAirDensity * params_.drag_area * speed * speed;
}

void VehicleSim::settle_soft_corners(double dt, const std::array<WheelContact, kWheelCount>& contacts,
                                     std::array<double, kWheelCount>& load) {
    const std::array<double, kWheelCount> before = shock_;
    for (std::size_t i = 0; i < kWheelCount; ++i) {
        const bool front = i < kRearLeft;
        SuspensionParams corner = params_.suspension;
        const double share = 2.0 * (front ? params_.front_weight : 1.0 - params_.front_weight);
        const double left = share * (modifiers_.broken[i] ? kBrokenSpring : std::clamp(modifiers_.structure[i], 0.1, 1.0));
        corner.spring_rate *= left;
        corner.bump_damping *= left;
        corner.rebound_damping *= left;
        // The bar winds up with how the axle stands to the body. It can't pull a
        // shock out further than its own spring holds.
        const std::size_t across = i ^ 1U;
        const double bar = (front ? params_.front_anti_roll : params_.rear_anti_roll) * (before[i] - before[across]);
        const WheelContact& c = contacts[i];
        TireTouch ground = c.in_contact ? c.touch : TireTouch{0.0, 0.0, 1.0};
        ground.squash -= kFlatDrop * modifiers_.flat[i];
        const SoftCorner now = settle_soft_corner(corner, params_.tire_spring, before[i], ground, c.other, bar, dt);
        shock_[i] = std::min(now.shock, params_.suspension.rest_length);
        load[i] = now.ground;
        wheels_[i].other_force = now.other;
    }
}

void VehicleSim::step(double dt, const DriverInput& raw_input, double forward_speed,
                      const std::array<WheelContact, kWheelCount>& touching, bool on_moving_ground) {
    if (!(dt > 0.0)) {
        return;
    }
    const DriverInput input = sanitize(raw_input);

    // The body twists between the axles, so each stands at its own angle.
    std::array<WheelContact, kWheelCount> contacts = touching;
    for (std::size_t i = 0; i < contacts.size(); ++i) {
        const double toward = (i % 2 == 0 ? -1.0 : 1.0) * (i < kRearLeft ? 1.0 : -1.0);
        if (contacts[i].in_contact) {
            contacts[i].compression =
                std::max(0.0, contacts[i].compression + toward * body_twist_ * params_.track_width * 0.25 -
                                  kFlatDrop * modifiers_.flat[i]);
        }
    }

    // Steering.
    const bool soft = has_soft_tires();
    const double centre = steering_.update(dt, input.steer, forward_speed, rear_slide(contacts), front_heading(contacts));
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
    // Last tick's side force, + to the left; steering is + to the right.
    const double front_load = wheels_[kFrontLeft].ground_load + wheels_[kFrontRight].ground_load;
    const double pushed = front_load > 100.0 ? (wheels_[kFrontLeft].fy + wheels_[kFrontRight].fy) / front_load : 0.0;
    const double give = params_.front_give * std::clamp(pushed, -1.5, 1.5);
    const double rear_turn = -params_.rear_roll_steer * lean(kRearLeft, kRearRight) +
                             rear_steering_.update(dt, input.rear_steer, input.auto_rear_steer, centre, forward_speed);
    const double falls = 0.5 * (contacts[kFrontLeft].falls_right + contacts[kFrontRight].falls_right);
    const double led = std::clamp(params_.rut_tug * falls, -params_.rut_tug_most, params_.rut_tug_most) *
                       std::clamp(std::fabs(forward_speed) / kSlideMinSpeed, 0.0, 1.0);
    tug_ += (led - tug_) * std::min(1.0, dt / kTugEase);
    angles.left += front_turn + give + tug_ + modifiers_.toe[kFrontLeft];
    angles.right += front_turn + give + tug_ + modifiers_.toe[kFrontRight];

    // Suspension loads, with anti-roll transfer per axle.
    std::array<double, kWheelCount> load{};
    for (int i = 0; i < kWheelCount && !soft; ++i) {
        const WheelContact& c = contacts[static_cast<std::size_t>(i)];
        SuspensionParams corner = params_.suspension;
        const double share = 2.0 * (i < kRearLeft ? params_.front_weight : 1.0 - params_.front_weight);
        // Spring and body push in line: whichever gives most decides.
        const bool broken = modifiers_.broken[static_cast<std::size_t>(i)];
        const double left = share * (broken ? kBrokenSpring : std::clamp(modifiers_.structure[static_cast<std::size_t>(i)], 0.1, 1.0));
        corner.spring_rate *= left;
        corner.bump_damping *= left;
        corner.rebound_damping *= left;
        load[static_cast<std::size_t>(i)] =
            c.in_contact ? suspension_force(corner, c.compression, c.compression_velocity) : 0.0;
        if (c.in_contact && !broken && left < share && modifiers_.standing > 0.0) {
            // The metal has bent and taken a set: it still holds the car up,
            // a little lower, and gives far more from there.
            const double set = std::clamp(c.compression / (0.5 * modifiers_.standing), 0.0, 1.0);
            load[static_cast<std::size_t>(i)] +=
                kKeptHeight * (share - left) * params_.suspension.spring_rate * modifiers_.standing * set;
        }
    }
    auto apply_anti_roll = [&](int left, int right, double rate, double share) {
        const auto l = static_cast<std::size_t>(left);
        const auto r = static_cast<std::size_t>(right);
        if (!contacts[l].in_contact && !contacts[r].in_contact) {
            return;
        }
        // A bar twists only as hard as its weaker mount holds.
        const double held = std::clamp(std::min(modifiers_.structure[l], modifiers_.structure[r]), 0.1, 1.0);
        const double transfer = anti_roll_transfer(rate * held, params_.suspension.spring_rate * share * held,
                                                   contacts[l].in_contact ? contacts[l].compression : 0.0,
                                                   contacts[r].in_contact ? contacts[r].compression : 0.0);
        load[l] = std::max(0.0, load[l] + transfer);
        load[r] = std::max(0.0, load[r] - transfer);
    };
    if (soft) {
        settle_soft_corners(dt, contacts, load);
    } else {
        apply_anti_roll(kFrontLeft, kFrontRight, params_.front_anti_roll, 2.0 * params_.front_weight);
        apply_anti_roll(kRearLeft, kRearRight, params_.rear_anti_roll, 2.0 * (1.0 - params_.front_weight));
    }
    const std::array<double, kWheelCount> spring = load;
    // Left springs push harder: that end is turned to the right.
    if (params_.body_twist_rate > 0.0) {
        const double front = (load[kFrontLeft] - load[kFrontRight]) * params_.track_width * 0.5;
        const double rear = (load[kRearLeft] - load[kRearRight]) * params_.track_width * 0.5;
        const double held = params_.body_twist_rate * std::clamp(modifiers_.body, 0.05, 1.0);
        const double target = std::clamp(0.5 * (front - rear) / held, -kMaxBodyTwist, kMaxBodyTwist);
        body_twist_ += (target - body_twist_) * std::min(1.0, dt / params_.body_twist_time);
    }
    // The links' share of the weight shift, from last tick's side force.
    // An inside wheel can't give more than it carries, and one in the air gives
    // nothing. What the links can't shift that way isn't held up high either, or
    // the car would be kept from rolling over by a force that comes from nowhere.
    const auto shift = [&](std::size_t l, std::size_t r, double height) {
        double& linked = linked_[l / 2];
        double share = 0.0;
        if (height > 0.0 && contacts[l].in_contact && contacts[r].in_contact) {
            // Side force is + to the left, and shifts the weight right.
            const double wanted = -(wheels_[l].fy + wheels_[r].fy) * height / params_.track_width;
            const double moved = std::clamp(wanted, -load[l], load[r]);
            load[l] += moved;
            load[r] -= moved;
            share = std::fabs(wanted) > 1.0 ? moved / wanted : 1.0;
        }
        linked += (share - linked) * std::min(1.0, dt / kLinkEase);
    };
    shift(kFrontLeft, kFrontRight, params_.front_roll_center);
    shift(kRearLeft, kRearRight, params_.rear_roll_center);

    // Engine speed from the driven wheels, through the converter.
    const double wheels_omega = driven_omega();
    // The shift governor follows road speed (ground-relative), so wheelspin
    // doesn't cause gear hunting and a stalled climb still downshifts.
    const double wheel_rpm = forward_speed / params_.wheel_radius * kRadPerSecToRpm;
    const PedalCommand pedals =
        input.gear == kAutomatic
            ? gearbox_.update(dt, input, forward_speed, wheel_rpm * gearbox_.overall_ratio(), !on_moving_ground,
                              wheels_omega * kRadPerSecToRpm * gearbox_.overall_ratio())
            : gearbox_.update_manual(dt, input, forward_speed, wheel_rpm, params_.engine.redline_rpm);
    const double ratio_now = gearbox_.felt_ratio();
    const double coupled_now = wheels_omega * ratio_now * kRadPerSecToRpm;
    // Out of gear nothing holds the engine back; otherwise the converter does.
    const double free_top = gearbox_.gear() == 0 ? 0.9 * params_.engine.redline_rpm : params_.engine.stall_rpm;
    const double free_rpm = params_.engine.idle_rpm + pedals.drive * (free_top - params_.engine.idle_rpm);
    const double engine_rpm = std::max(std::fabs(coupled_now), free_rpm);

    double engine_out = 0.0;
    if (engine_rpm < params_.engine.redline_rpm) {
        // Pull is looked up at the stall speed at least, so it rises evenly
        // with the pedal. (free_rpm rises with the pedal too; using it here
        // would count the pedal twice.)
        const double pull_rpm = std::max(std::fabs(coupled_now), params_.engine.stall_rpm);
        engine_out = engine_torque(params_.engine, pull_rpm) * pedals.drive *
                     converter_multiplier(params_.engine, coupled_now) * gearbox_.pull_through() *
                     (input.help ? wheelspin_factor(pedals.drive, input.steer, wheels_omega, contacts) : 1.0);
    }
    // Closed throttle: engine braking opposes the wheels' direction, fading
    // out as the throttle opens.
    const double closed = 1.0 - std::clamp(pedals.drive / std::max(params_.engine.engine_brake_fade, 1e-6), 0.0, 1.0);
    double engine_drag = params_.engine.engine_brake_torque * closed *
                         std::clamp(std::fabs(coupled_now) / 3000.0, 0.0, 1.0);
    if (ratio_now != 0.0) {
        // It slows the wheels, and can't turn them round within a tick: light
        // ones in a low gear would spin up by themselves.
        const double stops_them = std::fabs(wheels_omega) * 2.0 * params_.wheel_inertia / dt;
        engine_drag = std::min(engine_drag, 0.5 * stops_them * params_.gearbox.efficiency / std::fabs(ratio_now));
    }
    // At idle it still pushes a little, which has a car in Drive creep off.
    if (input.gear == kAutomatic && !on_moving_ground && pedals.brake < 0.05 && !input.handbrake) {
        const double rolling = std::clamp(1.0 - wheels_omega * params_.wheel_radius * std::copysign(1.0, ratio_now) / kCreepsTo, 0.0, 1.0);
        engine_out += params_.engine.idle_push * params_.engine.torque_scale * closed * rolling *
                      converter_multiplier(params_.engine, coupled_now);
    }
    // A hurt engine pulls less but drags as ever; a dead one lets go of the gearbox.
    const double power = std::clamp(modifiers_.engine_power, 0.0, 1.0);
    engine_drag *= power > 0.0 ? gearbox_.braking_through() : 0.0;
    // The gears rub: they take from the engine's pull and add to its drag.
    const double axle_torque = !params_.powered
                                   ? 0.0
                                   : engine_out * power * ratio_now * params_.gearbox.efficiency -
                                         std::copysign(engine_drag, coupled_now) * ratio_now / params_.gearbox.efficiency;

    // The shaft to a live axle turns it one way and the body the other. The
    // axle's half comes off the right wheel, which is why that one spins first.
    // The springs hand the body's half back to the ground at all four.
    const double wound = axle_torque * (1.0 - params_.front_drive) / std::max(params_.gearbox.final_drive, 0.1);
    shaft_twist_ += (wound - shaft_twist_) * std::min(1.0, dt / kShaftEase);
    double shaft_shift = 0.0;
    if (contacts[kRearLeft].in_contact && contacts[kRearRight].in_contact) {
        shaft_shift = std::clamp(shaft_twist_ / params_.track_width, -load[kRearLeft], load[kRearRight]);
        load[kRearLeft] += shaft_shift;
        load[kRearRight] -= shaft_shift;
    }

    // How far each axle leans on the ground, past what's normal.
    const auto over = [&](int left, int right) {
        return params_.solid_axles ? 0.0 : std::max(0.0, std::fabs(lean(left, right)) - params_.lean_free);
    };
    const std::array<double, 2> tipped{over(kFrontLeft, kFrontRight), over(kRearLeft, kRearRight)};

    handbrake_ = input.handbrake ? std::min(1.0, handbrake_ + dt / std::max(params_.handbrake_time, 1e-3)) : 0.0;

    // The engine has to be spun up along with the wheels, once the converter
    // holds it to them. Its share is out of the way when braking, with the foot
    // or the hand: oil, not a clutch, joins them, and it lets a stopped wheel go.
    const double held_by = std::clamp((std::fabs(coupled_now) / params_.engine.stall_rpm - 1.0) / kClutchedFrom, 0.0, 1.0);
    const double flywheel = params_.powered && power > 0.0
                                ? 0.5 * params_.engine.inertia * ratio_now * ratio_now * held_by * (1.0 - pedals.brake) * (1.0 - handbrake_)
                                : 0.0;

    // Per-wheel contact data that stays fixed across substeps.
    std::array<WheelLoad, kWheelCount> loads{};
    for (int i = 0; i < kWheelCount; ++i) {
        const auto idx = static_cast<std::size_t>(i);
        const WheelContact& c = contacts[idx];
        WheelLoad& w = loads[idx];
        w.radius = params_.wheel_radius - kFlatDrop * modifiers_.flat[idx];
        w.inertia = params_.wheel_inertia + flywheel * (i < kRearLeft ? params_.front_drive : 1.0 - params_.front_drive);
        w.normal_load = load[idx];
        w.ground = c.ground;
        w.ground.mu *= params_.grip_scale * std::clamp(modifiers_.grip[idx], 0.0, 1.0) *
                       water_grip(c.ground, std::hypot(c.ground_vx, c.ground_vy));
        const double edge = tipped[static_cast<std::size_t>(i / 2)];
        w.ground.mu *= std::max(params_.lean_grip_floor, 1.0 - params_.lean_grip_loss * edge);
        w.ground.rolling_resistance += params_.lean_drag * edge + modifiers_.drag[idx] + kFlatDrag * modifiers_.flat[idx];
        w.ground.slip_scale *= 1.0 + (kFlatSlip - 1.0) * modifiers_.flat[idx];
        if (!c.in_contact) {
            w.ground.rolling_resistance = 0.0;
        }
        w.ground_vx = c.ground_vx;
        w.ground_vy = relax_side_slip(idx, c, dt);
        const bool front = i < kRearLeft;
        const std::size_t axle = front ? 0 : 1;
        const double fade = 1.0 - (1.0 - kFaded) * std::clamp((brake_heat_[axle] - kFadeFrom) / (kFadeTo - kFadeFrom), 0.0, 1.0);
        double& ease = brake_ease_[idx];
        const bool locking = input.help && std::fabs(c.ground_vx) > kBrakeEaseSpeed &&
                             slip_ratio(omega_[idx], w.radius, c.ground_vx) * std::copysign(1.0, c.ground_vx) < -kLockingSlip;
        // Ice holds so little that next to no pedal is still too much.
        ease = std::clamp(ease + (locking ? -kBrakeRelease : kBrakeReapply) * dt, 0.02, 1.0);
        w.brake_torque = pedals.brake * ease * fade * (front ? params_.max_brake_torque_front : params_.max_brake_torque_rear);
        if (!front) {
            w.brake_torque += handbrake_ * params_.handbrake_torque;
        }
        w.brake_torque += modifiers_.rub[idx];
    }

    // Wheel spin substeps; tire forces are averaged over the tick.
    const double sub_dt = dt / params_.substeps;
    const double front_torque = 0.5 * axle_torque * params_.front_drive;  // per wheel
    const double rear_torque = 0.5 * axle_torque * (1.0 - params_.front_drive);
    std::array<WheelResult, kWheelCount> results{};
    std::array<WheelOutput, kWheelCount> accum{};
    for (int s = 0; s < params_.substeps; ++s) {
        if (params_.front_locked) {
            double shared = 0.5 * (omega_[kFrontLeft] + omega_[kFrontRight]);
            step_wheel_group(params_.tire, &loads[kFrontLeft], 2, shared, 2.0 * front_torque, sub_dt, &results[kFrontLeft]);
            omega_[kFrontLeft] = shared;
            omega_[kFrontRight] = shared;
        } else {
            step_wheel_group(params_.tire, &loads[kFrontLeft], 1, omega_[kFrontLeft], front_torque, sub_dt,
                             &results[kFrontLeft]);
            step_wheel_group(params_.tire, &loads[kFrontRight], 1, omega_[kFrontRight], front_torque, sub_dt,
                             &results[kFrontRight]);
        }
        if (params_.differential == Differential::Locked) {
            double shared = 0.5 * (omega_[kRearLeft] + omega_[kRearRight]);
            step_wheel_group(params_.tire, &loads[kRearLeft], 2, shared, 2.0 * rear_torque, sub_dt, &results[kRearLeft]);
            omega_[kRearLeft] = shared;
            omega_[kRearRight] = shared;
        } else {
            // Clutches pull the two toward one speed as hard as they can hold.
            double held = 0.0;
            if (params_.differential == Differential::LimitedSlip) {
                const double most = params_.clutch_preload + params_.clutch_share * std::fabs(2.0 * rear_torque);
                held = std::clamp((omega_[kRearLeft] - omega_[kRearRight]) * loads[kRearLeft].inertia / (2.0 * sub_dt), -most, most);
            }
            step_wheel_group(params_.tire, &loads[kRearLeft], 1, omega_[kRearLeft], rear_torque - held, sub_dt,
                             &results[kRearLeft]);
            step_wheel_group(params_.tire, &loads[kRearRight], 1, omega_[kRearRight], rear_torque + held, sub_dt,
                             &results[kRearRight]);
        }
        for (std::size_t i = 0; i < kWheelCount; ++i) {
            accum[i].fx += results[i].forces.fx;
            accum[i].fy += results[i].forces.fy;
        }
    }

    for (std::size_t axle = 0; axle < 2; ++axle) {
        const double iron = axle == 0 ? kFrontIron * params_.max_brake_torque_front : kRearIron * params_.max_brake_torque_rear;
        double work = 0.0;
        for (std::size_t i = 2 * axle; i < 2 * axle + 2; ++i) {
            work += loads[i].brake_torque * std::fabs(omega_[i]) * dt;
        }
        const double cooled = (brake_heat_[axle] - kColdBrakes) * (kCooling + kCoolingMoving * std::fabs(forward_speed)) * dt;
        brake_heat_[axle] += work / std::max(iron, 1.0) - cooled;
    }

    for (std::size_t i = 0; i < kWheelCount; ++i) {
        WheelOutput& out = wheels_[i];
        out.suspension_force = spring[i];
        out.ground_load = load[i];
        out.shock = shock_[i];
        out.side_force_height = (i < kRearLeft ? params_.front_roll_center : params_.rear_roll_center) * linked_[i / 2];
        out.fx = accum[i].fx / params_.substeps + wedge_force(loads[i], results[i].slip_ratio);
        out.fy = accum[i].fy / params_.substeps;
        hold_still(i, contacts[i], loads[i], dt, out);
        out.omega = omega_[i];
        out.slip_ratio = results[i].slip_ratio;
        out.slide = results[i].forces.slide;
        out.slip_angle = slip_angle(contacts[i].ground_vx, contacts[i].ground_vy);
        out.steer_angle = i == kFrontLeft ? angles.left : (i == kFrontRight ? angles.right : rear_turn + modifiers_.toe[static_cast<std::size_t>(i)]);
    }

    telemetry_.engine_rpm = engine_rpm;
    telemetry_.gear = gearbox_.gear();
    telemetry_.shifting = gearbox_.shifting();
    telemetry_.drive_torque = axle_torque;
    telemetry_.brake_heat = brake_heat_;
    telemetry_.shaft_twist = shaft_shift * params_.track_width;
}

}  // namespace dh::vehicle
