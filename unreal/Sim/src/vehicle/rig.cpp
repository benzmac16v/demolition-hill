// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/vehicle/rig.hpp"

#include <utility>

#include "dh/vehicle/surface.hpp"

namespace dh::game {
namespace {

constexpr double kRideHeight = 0.75;  // of the truck's origin over the ground, about
constexpr double kResetHeight = 0.9;
constexpr int kWheelsToCount = 2;
constexpr double kRiderReach = 0.5;   // m off the middle a carried rider may be put down

constexpr int surface_id(dh::vehicle::Surface s) { return static_cast<int>(s); }

}  // namespace

VehicleDesc trailer(const TrailerSize& size) {
    const double front = -size.deck_length * 0.5;
    const double back = size.deck_length * 0.5;
    ShapePart deck;
    deck.half_size = {size.deck_width * 0.5, size.deck_thickness * 0.5, size.deck_length * 0.5};
    deck.surface = surface_id(dh::vehicle::Surface::Steel);
    // A wedge: a knife edge at the toe, so a loaded trailer never drags it.
    ShapePart ramp;
    ramp.surface = surface_id(dh::vehicle::Surface::Wood);
    for (const double x : {-(size.deck_width - 0.2) * 0.5, (size.deck_width - 0.2) * 0.5}) {
        ramp.points.push_back({x, size.deck_top(), back});
        ramp.points.push_back({x, -size.deck_thickness * 0.5, back});
        ramp.points.push_back({x, size.deck_top() - size.ramp_drop, back + size.ramp_length});
    }
    const Vec3 tongue_start{0.0, -0.05, front};
    const Vec3 tongue_end = size.hitch();
    ShapePart tongue;
    tongue.half_size = {0.125, 0.1, tongue_start.distance_to(tongue_end) * 0.5};
    tongue.surface = deck.surface;
    tongue.at = {(tongue_start + tongue_end) * 0.5, Quat::facing(tongue_end - tongue_start, kUp)};

    VehicleDesc d;
    d.body.parts = {deck, ramp, tongue};
    d.body.mass = 2200.0;
    d.body.center_of_mass = {0.0, -0.1, 0.6};
    d.body.friction = 0.6;
    d.body.bounce = 0.05;
    d.body.can_sleep = false;
    d.body.forbids_reverse = true;
    d.params.wheelbase = 1.2;
    d.params.track_width = 2.0;
    d.params.wheel_radius = 0.33;
    d.params.suspension.rest_length = 0.35;
    d.params.suspension.travel = 0.2;
    d.params.suspension.spring_rate = 160000.0;
    d.params.suspension.bump_damping = 6000.0;
    d.params.suspension.rebound_damping = 9000.0;
    d.params.front_anti_roll = 30000.0;
    d.params.rear_anti_roll = 30000.0;
    d.params.grip_scale = 1.4;
    d.params.max_brake_torque_front = 0.0;
    d.params.max_brake_torque_rear = 0.0;
    d.params.handbrake_torque = 0.0;
    d.params.steering.max_angle = to_radians(1.0);
    d.params.drag_area = 1.2;
    d.params.powered = false;
    d.mount_height = -0.15;
    d.axle_offset = 1.4;
    d.damage = false;
    return d;
}

Rig::Rig(World& world, const Transform& truck, double drop_height) {
    const Transform raised = truck.moved({0.0, kRideHeight + drop_height, 0.0});
    truck_ = std::make_unique<Vehicle>(world, pickup(), raised);
    trailer_ = std::make_unique<Vehicle>(world, dh::game::trailer(size_), trailer_behind(raised));
    world.add_ball_joint(truck_->body(), trailer_->body(), raised.apply(kTruckHitch));
}

Transform Rig::trailer_behind(const Transform& truck) const {
    return {truck.apply(kTruckHitch) - truck.rotation.rotate(size_.hitch()), truck.rotation};
}

void Rig::tick(double dt) {
    truck_->tick(dt);
    trailer_->tick(dt);
}

bool Rig::is_over_deck(const Vec3& world_point) const {
    const Vec3 p = trailer_->transform().to_local(world_point);
    return std::fabs(p.x) <= size_.deck_width * 0.5 && std::fabs(p.z) <= size_.deck_length * 0.5 &&
           p.y > size_.deck_top() - 0.3 && p.y < size_.deck_top() + 2.5;
}

bool Rig::carries(const Vehicle& car) const {
    const auto on = std::count_if(car.wheels().begin(), car.wheels().end(),
                                  [&](const Wheel& w) { return w.on == trailer_->body(); });
    return on >= kWheelsToCount && is_over_deck(car.position());
}

void Rig::reset_to(const Transform& truck, const std::vector<Vehicle*>& riders) {
    const Transform to_deck = trailer_->transform().inverse();
    std::vector<std::pair<Vehicle*, Transform>> aboard;
    for (Vehicle* car : riders) {
        if (carries(*car)) {
            aboard.emplace_back(car, to_deck * car->transform());
        }
    }
    const Transform raised = truck.moved({0.0, kResetHeight, 0.0});
    const Transform behind = trailer_behind(raised);
    truck_->place(raised);
    truck_->reset_dynamics();
    trailer_->place(behind);
    trailer_->reset_dynamics();
    for (auto& [car, pose] : aboard) {
        // Hanging off the side it would snag the ground and hold the rig back.
        pose.origin.x = std::clamp(pose.origin.x, -kRiderReach, kRiderReach);
        car->place((behind * pose).moved({0.0, 0.05, 0.0}));
    }
}

double Rig::hitch_angle() const {
    return to_degrees(signed_angle(truck_->transform().rotation.forward(), trailer_->transform().rotation.forward(), kUp));
}

}  // namespace dh::game
