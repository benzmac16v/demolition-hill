// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/vehicle/vehicle.hpp"

#include <utility>

#include "dh/vehicle/surface.hpp"

namespace dh::game {
namespace {

using dh::vehicle::kWheelCount;

constexpr double kWheelWidth = 0.24;         // m, of the swept cylinder
constexpr double kMinGroundNormalDot = 0.35;  // steeper contacts (walls) aren't ground
constexpr double kMovingGroundSpeed = 0.5;   // m/s; ground counts as moving above this
constexpr int kImpactWindowTicks = 12;       // a crash is over after this many
constexpr double kReportImpulse = 800.0;     // N*s; below this it's only resting or rubbing

dh::vehicle::GroundSample ground_under(const SweepHit& hit) {
    if (hit.ground != nullptr) {
        return hit.ground->sample(hit.point.x, hit.point.z);
    }
    return {hit.surface, dh::vehicle::surface_grip(hit.surface)};
}

double tidy(double value, double low, double high) {
    return std::isfinite(value) ? std::clamp(value, low, high) : 0.0;
}

ShapePart box(const Vec3& size, const Vec3& at = {}) {
    ShapePart part;
    part.half_size = size * 0.5;
    part.at.origin = at;
    return part;
}

}  // namespace

VehicleDesc sedan() {
    VehicleDesc d;
    d.body.parts = {box({2.0, 0.7, 5.4}), box({1.8, 0.6, 2.6}, {0.0, 0.65, 0.3})};
    d.body.mass = 1900.0;
    d.body.center_of_mass = {0.0, -0.15, 0.0};
    d.body.friction = 0.45;
    d.body.bounce = 0.08;
    d.body.fast = true;
    d.params.front_anti_roll = 11000.0;
    d.params.rear_anti_roll = 9000.0;
    d.params.grip_scale = 1.18;
    d.params.engine.converter_multiplier = 1.5;
    d.params.engine.engine_brake_torque = 120.0;
    d.params.wheelspin_limit = 0.2;
    return d;
}

VehicleDesc pickup() {
    VehicleDesc d;
    d.body.parts = {box({2.05, 0.8, 5.9}), box({1.95, 0.85, 1.9}, {0.0, 0.8, -0.6})};
    d.body.mass = 4000.0;
    d.body.center_of_mass = {0.0, -0.1, 0.3};
    d.body.friction = 0.45;
    d.body.bounce = 0.08;
    d.body.fast = true;
    d.body.can_sleep = false;
    d.params.wheelbase = 3.5;
    d.params.track_width = 1.7;
    d.params.wheel_radius = 0.38;
    d.params.suspension.spring_rate = 120000.0;
    d.params.suspension.bump_damping = 7000.0;
    d.params.suspension.rebound_damping = 7000.0;
    d.params.grip_scale = 1.4;
    d.params.engine.torque_scale = 1.8;
    d.params.max_brake_torque_front = 3500.0;
    d.params.max_brake_torque_rear = 2500.0;
    d.damage = false;
    return d;
}

Vehicle::Vehicle(World& world, const VehicleDesc& desc, const Transform& start)
    : world_(world), desc_(desc), sim_(desc.params) {
    BodyDesc body = desc.body;
    body.start = start;
    body.reports_contacts = desc.damage;
    body_ = world.add_body(body);
}

Vec3 Vehicle::mount(int wheel) const {
    const double half_track = desc_.params.track_width * 0.5;
    const double half_base = desc_.params.wheelbase * 0.5;
    const bool left = wheel == dh::vehicle::kFrontLeft || wheel == dh::vehicle::kRearLeft;
    const bool front = wheel < dh::vehicle::kRearLeft;
    return {left ? -half_track : half_track, desc_.mount_height, (front ? -half_base : half_base) + desc_.axle_offset};
}

Vehicle::Probe Vehicle::probe(const Transform& xf, const Vec3& up, int wheel) const {
    // Swept from fully compressed (centre at the mount) to fully extended.
    const double rest = desc_.params.suspension.rest_length;
    Probe p = sweep(xf, up, wheel, 0.0, rest);
    if (!p.hit.hit) {
        // The banked turns are thin sheets, and a wheel already through one
        // finds nothing below it. From higher up the ground is there again.
        p = sweep(xf, up, wheel, desc_.params.wheel_radius, desc_.params.wheel_radius);
        p.compression = rest;
    }
    return p;
}

Vehicle::Probe Vehicle::sweep(const Transform& xf, const Vec3& up, int wheel, double from, double length) const {
    const Transform start{xf.apply(mount(wheel)) + up * from, xf.rotation};
    Probe p;
    p.hit = world_.sweep_wheel(start, desc_.params.wheel_radius, kWheelWidth, up * -length, body_);
    if (p.hit.hit && p.hit.normal.dot(up) < kMinGroundNormalDot) {
        p.hit.hit = false;  // scraping a wall, not standing on something
    }
    p.compression = length * (1.0 - p.hit.fraction);
    return p;
}

void Vehicle::roll_only(const Transform& xf, const Vec3& up, double dt) {
    for (int i = 0; i < kWheelCount; ++i) {
        Wheel& w = wheels_[static_cast<std::size_t>(i)];
        const Probe p = probe(xf, up, i);
        w.in_contact = p.hit.hit;
        w.compression = p.hit.hit ? p.compression : 0.0;
        w.on = p.hit.hit ? p.hit.body : kNoBody;
        if (p.hit.hit) {
            w.contact_point = p.hit.point;
            w.surface = ground_under(p.hit).surface;  // for sound and dust
        }
        w.spin_angle = std::fmod(w.spin_angle - forward_speed_ / desc_.params.wheel_radius * dt, 2.0 * kPi);
    }
}

void Vehicle::tick(double dt) {
    const Transform xf = transform();
    const Vec3 up = xf.rotation.up();
    const Vec3 nose = xf.rotation.forward();
    const Vec3 velocity = world_.linear_velocity(body_);
    forward_speed_ = velocity.dot(nose);

    if (world_.is_kinematic(body_)) {
        // Moved by something else (a client's view of a remote car): keep the
        // wheels on the ground and rolling, apply no forces.
        roll_only(xf, up, dt);
        return;
    }

    std::array<dh::vehicle::WheelContact, kWheelCount> contacts{};
    std::array<Vec3, kWheelCount> ahead{};
    std::array<Vec3, kWheelCount> aside{};
    double relative_speed = 0.0;
    int touching = 0;
    bool on_moving_ground = false;
    for (int i = 0; i < kWheelCount; ++i) {
        const auto k = static_cast<std::size_t>(i);
        Wheel& w = wheels_[k];
        const Probe p = probe(xf, up, i);
        w.in_contact = p.hit.hit;
        if (!w.in_contact) {
            w.compression = 0.0;
            w.on = kNoBody;
            continue;
        }
        const Vec3 normal = p.hit.normal;
        const dh::vehicle::GroundSample under = ground_under(p.hit);
        w.contact_point = p.hit.point;
        w.compression = p.compression;
        w.on = p.hit.body;
        w.surface = under.surface;

        // Steering angles come from the previous tick's output.
        const Vec3 steered = Quat::about(up, -sim_.wheels()[k].steer_angle).rotate(nose);
        Vec3 fwd = steered.slide(normal);
        if (fwd.dot(fwd) < 1e-6) {
            fwd = nose;
        }
        ahead[k] = fwd.normalized();
        aside[k] = normal.cross(ahead[k]).normalized();

        Vec3 v = world_.point_velocity(body_, w.contact_point);
        if (!world_.is_static(w.on)) {
            const Vec3 ground = world_.point_velocity(w.on, w.contact_point);  // trailer, other cars
            v -= ground;
            on_moving_ground = on_moving_ground || ground.length() > kMovingGroundSpeed || world_.forbids_reverse(w.on);
        }
        relative_speed += v.dot(nose);
        ++touching;
        dh::vehicle::WheelContact& c = contacts[k];
        c.in_contact = true;
        c.compression = w.compression;
        c.compression_velocity = -v.dot(up);
        c.ground_vx = v.dot(ahead[k]);
        c.ground_vy = v.dot(aside[k]);
        c.ground = under.grip;
    }

    ground_relative_speed_ = touching > 0 ? relative_speed / touching : forward_speed_;
    sim_.step(dt, input_, ground_relative_speed_, contacts, on_moving_ground);

    for (std::size_t k = 0; k < wheels_.size(); ++k) {
        Wheel& w = wheels_[k];
        const dh::vehicle::WheelOutput& out = sim_.wheels()[k];
        w.spin_angle = std::fmod(w.spin_angle - out.omega * dt, 2.0 * kPi);
        if (!w.in_contact) {
            continue;
        }
        const Vec3 force = up * out.suspension_force + ahead[k] * out.fx + aside[k] * out.fy;
        world_.add_force(body_, force, w.contact_point);
        // Newton's third law for ground that can move.
        if (!world_.is_static(w.on) && !world_.is_kinematic(w.on)) {
            world_.add_force(w.on, -force, w.contact_point);
        }
    }

    const double speed = velocity.length();
    if (speed > 0.1) {
        world_.add_central_force(body_, velocity * (-sim_.drag_force(speed) / speed));
    }

    if (desc_.damage) {
        gather_impacts(xf);
        if (damage_.alive()) {
            damage_.step(dt);
            apply_damage_effects();
        }
    }
}

void Vehicle::set_input(double throttle, double brake, double steer, bool handbrake) {
    input_.throttle = tidy(throttle, 0.0, 1.0);
    input_.brake = tidy(brake, 0.0, 1.0);
    input_.steer = tidy(steer, -1.0, 1.0);
    input_.handbrake = handbrake;
    // A settled body sleeps; a pedal has to wake it.
    if ((input_.throttle > 0.01 || input_.brake > 0.01) && world_.is_sleeping(body_)) {
        world_.set_sleeping(body_, false);
    }
}

void Vehicle::set_gear_request(int gear) {
    const int top = static_cast<int>(desc_.params.gearbox.forward_ratios.size());
    input_.gear = gear >= -1 && gear <= top ? gear : dh::vehicle::kAutomatic;
}

Transform Vehicle::wheel_transform(int wheel) const {
    const auto k = static_cast<std::size_t>(wheel);
    const double rest = desc_.params.suspension.rest_length;
    const double squash = wheels_[k].in_contact ? std::min(wheels_[k].compression, rest) : 0.0;
    Vec3 at = mount(wheel);
    at.y -= rest - squash;
    return {at, Quat::about({0.0, 1.0, 0.0}, -sim_.wheels()[k].steer_angle) *
                    Quat::about({1.0, 0.0, 0.0}, wheels_[k].spin_angle)};
}

void Vehicle::place(const Transform& xf) {
    world_.set_transform(body_, xf);
    world_.set_velocity(body_, {}, {});
    pending_.clear();
}

void Vehicle::reset_dynamics() {
    sim_.reset();
    input_ = {};
}

// --- Damage -------------------------------------------------------------------

void Vehicle::gather_impacts(const Transform& xf) {
    for (Pending& p : pending_) {
        p.seen = false;
    }
    const Quat to_local = xf.rotation.inverse();
    for (const Contact& c : world_.contacts(body_)) {
        if (!(c.impulse > 0.0)) {
            continue;
        }
        auto it = std::find_if(pending_.begin(), pending_.end(), [&](const Pending& p) { return p.other == c.other; });
        if (it == pending_.end()) {
            it = pending_.insert(pending_.end(), Pending{});
            it->other = c.other;
        }
        it->impulse += c.impulse;
        it->weighted_point += xf.to_local(c.point) * c.impulse;
        it->weighted_normal += to_local.rotate(c.normal) * c.impulse;
        it->seen = true;
    }
    for (auto it = pending_.begin(); it != pending_.end();) {
        ++it->ticks;
        if (!it->seen || it->ticks >= kImpactWindowTicks) {
            finish_impact(*it);
            it = pending_.erase(it);
        } else {
            ++it;
        }
    }
}

void Vehicle::finish_impact(const Pending& p) {
    if (p.impulse < kReportImpulse) {
        return;
    }
    Impact impact;
    impact.point = p.weighted_point * (1.0 / p.impulse);
    impact.normal = p.weighted_normal.normalized();
    impact.impulse = p.impulse;
    impact.other = p.other;
    impact.damage = apply_impact(impact.point, p.impulse);
    impacts_.push_back(impact);
}

double Vehicle::apply_impact(const Vec3& point, double impulse) {
    if (!desc_.damage) {
        return 0.0;
    }
    const double dealt = damage_.apply_impact({point.x, point.y, point.z, impulse});
    apply_damage_effects();
    return dealt;
}

void Vehicle::apply_damage_effects() {
    const dh::damage::DamageEffects fx = damage_.effects();
    dh::vehicle::HandlingModifiers mods;
    mods.engine_power = fx.engine_power;
    mods.grip = fx.wheel_grip;
    mods.steer_offset = fx.steer_pull;
    sim_.set_modifiers(mods);
    if (was_alive_ && !fx.alive) {
        was_alive_ = false;
        destroyed_ = true;
    }
}

void Vehicle::reset_damage() {
    damage_.reset();
    was_alive_ = true;
    destroyed_ = false;
    pending_.clear();
    apply_damage_effects();
}

void Vehicle::set_damage_state(const DamageState& state) {
    damage_.unpack(state);
    was_alive_ = damage_.alive();
    apply_damage_effects();
}

std::vector<Impact> Vehicle::take_impacts() {
    return std::exchange(impacts_, {});
}

bool Vehicle::take_destroyed() {
    return std::exchange(destroyed_, false);
}

}  // namespace dh::game
