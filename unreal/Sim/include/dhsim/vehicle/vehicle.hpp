// SPDX-License-Identifier: GPL-3.0-or-later
// A car, truck or trailer: a rigid body on four swept wheels, with the tyre,
// engine, steering and damage models from native/core on top. The C++ twin of
// the Godot game's DHVehicle.
#pragma once

#include <array>
#include <vector>

#include "dh/damage/damage_model.hpp"
#include "dh/vehicle/vehicle_sim.hpp"
#include "dhsim/physics/world.hpp"

namespace dh::game {

struct VehicleDesc {
    BodyDesc body;
    dh::vehicle::VehicleParams params;
    double mount_height = -0.1;  // of the wheel mounts above the body's origin, m
    double axle_offset = 0.0;    // both axles moved back by this, m
    bool damage = true;
};

// Where things are on the vehicles, metres from the body's origin.
constexpr Vec3 kTruckHitch{0.0, -0.25, 3.15};
constexpr Vec3 kTruckFrontBumper{0.0, 0.0, -3.0};

VehicleDesc sedan();
VehicleDesc pickup();

// One crash, summed over the few steps it takes.
struct Impact {
    Vec3 point;   // in the car's own space
    Vec3 normal;  // likewise, pointing into the car
    double impulse = 0.0;  // N*s
    double damage = 0.0;   // health lost
    BodyId other = kNoBody;
};

struct Wheel {
    bool in_contact = false;
    double compression = 0.0;
    double spin_angle = 0.0;
    int surface = 0;
    Vec3 contact_point;
    BodyId on = kNoBody;
};

using DamageState = std::array<std::uint8_t, dh::damage::kZoneCount>;

class Vehicle {
public:
    Vehicle(World& world, const VehicleDesc& desc, const Transform& start);

    // Once a tick, before World::step.
    void tick(double dt);

    // Pedals 0..1, steering -1..1 (+ = right). Anything that isn't a sensible
    // number is limited to those ranges.
    void set_input(double throttle, double brake, double steer, bool handbrake);
    // -1 reverse, 0 neutral, 1..; anything else means automatic.
    void set_gear_request(int gear);
    const dh::vehicle::DriverInput& input() const { return input_; }
    bool can_engage(int gear) const { return sim_.can_engage(gear, ground_relative_speed_); }

    BodyId body() const { return body_; }
    World& world() const { return world_; }
    Transform transform() const { return world_.transform(body_); }
    Vec3 position() const { return transform().origin; }
    Vec3 velocity() const { return world_.linear_velocity(body_); }
    // Along the nose; as of the last tick.
    double forward_speed() const { return forward_speed_; }
    double ground_relative_speed() const { return ground_relative_speed_; }

    const std::array<Wheel, dh::vehicle::kWheelCount>& wheels() const { return wheels_; }
    const dh::vehicle::VehicleSim& sim() const { return sim_; }
    const VehicleDesc& desc() const { return desc_; }
    // For drawing, in the car's own space. The axle is along X.
    Transform wheel_transform(int wheel) const;

    // Puts it down somewhere, at rest.
    void place(const Transform& xf);
    void reset_dynamics();

    // --- Damage ---
    const dh::damage::DamageModel& damage() const { return damage_; }
    bool alive() const { return damage_.alive(); }
    double apply_impact(const Vec3& local_point, double impulse);
    void reset_damage();
    DamageState damage_state() const { return damage_.pack(); }
    void set_damage_state(const DamageState& state);
    // Crashes since the last call.
    std::vector<Impact> take_impacts();
    // True once, after the hit that kills it.
    bool take_destroyed();

private:
    struct Pending {
        BodyId other = kNoBody;
        Vec3 weighted_point;
        Vec3 weighted_normal;
        double impulse = 0.0;
        int ticks = 0;
        bool seen = false;
    };
    struct Probe {
        SweepHit hit;
        double compression = 0.0;
    };

    Vec3 mount(int wheel) const;
    Probe probe(const Transform& xf, const Vec3& up, int wheel) const;
    Probe sweep(const Transform& xf, const Vec3& up, int wheel, double from, double length) const;
    void roll_only(const Transform& xf, const Vec3& up, double dt);
    void gather_impacts(const Transform& xf);
    void finish_impact(const Pending& p);
    void apply_damage_effects();

    World& world_;
    VehicleDesc desc_;
    BodyId body_ = kNoBody;
    dh::vehicle::VehicleSim sim_;
    dh::vehicle::DriverInput input_;
    std::array<Wheel, dh::vehicle::kWheelCount> wheels_{};
    double forward_speed_ = 0.0;
    double ground_relative_speed_ = 0.0;
    dh::damage::DamageModel damage_;
    bool was_alive_ = true;
    bool destroyed_ = false;
    std::vector<Pending> pending_;
    std::vector<Impact> impacts_;
};

}  // namespace dh::game
