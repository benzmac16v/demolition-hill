// SPDX-License-Identifier: GPL-3.0-or-later
// DHVehicle on tires as tall as a car: what they touch besides the ground, and
// what they do to it.
//
// An ordinary wheel is swept down onto rigid shapes. One of these is pressed
// against things from any side: it climbs a car's nose, folds its roof, leans
// on a wall. So each tire is one big spring at its hub (dh::vehicle::TireSpring),
// and cars it can climb aren't rigid boxes to it but the sheet of heights in
// dh::damage::TopCrush. The wheel sweep leaves those cars out.
#include "vehicle_body.hpp"

#include <algorithm>
#include <cmath>
#include <vector>

#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>

using namespace godot;

namespace dh {
namespace {

constexpr double kNearCar = 8.0;          // m between centres at which a tire can reach a car
constexpr double kSteep = 0.45;           // upright share below which a tire pushes a car's side in, not its top down
constexpr real_t kWallNormal = 0.35f;     // as in the wheel sweep: steeper than this is a wall
constexpr double kCarGrip = 1.0;          // lugs on sheet metal
constexpr double kWallGrip = 0.3;         // and on concrete that nobody means to climb
constexpr double kGripSpeed = 0.8;        // m/s of sliding at which that is full
constexpr double kFoldSpeed = 3.0;        // m/s a side goes in under a tire, at most
constexpr double kStripsWide = 2.5;       // strips of a car's side that a tire bears on
constexpr double kTellVolume = 0.012;     // m^3 pressed flat that's worth telling of
constexpr double kTireMeetsTire = 0.75;   // of the radius, seen from above

Vector3 velocity_at(PhysicsDirectBodyState3D* state, const Vector3& point) {
    return state == nullptr ? Vector3() : state->get_velocity_at_local_position(point - state->get_transform().origin);
}

}  // namespace

int DHVehicle::tops_changed_ = 0;
std::vector<DHVehicle*> DHVehicle::soft_trucks_;

void DHVehicle::set_rear_steer(double steer, bool automatic) {
    input_.rear_steer = steer;
    input_.auto_rear_steer = automatic;
}

double DHVehicle::get_wheel_squash(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0.0);
    const WheelState& ws = wheels_[static_cast<std::size_t>(wheel)];
    return is_soft() && ws.in_contact ? std::max(0.0, ws.compression - ws.shock) : 0.0;
}

double DHVehicle::get_shock(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0.0);
    return wheels_[static_cast<std::size_t>(wheel)].shock;
}

void DHVehicle::join_soft_trucks(bool joined) {
    auto it = std::find(soft_trucks_.begin(), soft_trucks_.end(), this);
    if (joined && it == soft_trucks_.end()) {
        soft_trucks_.push_back(this);
    } else if (!joined && it != soft_trucks_.end()) {
        soft_trucks_.erase(it);
    }
}

// --- The car that's driven over ------------------------------------------------

Vector2 DHVehicle::top_place(int column, const Vector2& size) {
    damage::TopParams params;
    params.half_width = size.x * 0.5;
    params.half_length = size.y * 0.5;
    double x = 0.0, z = 0.0;
    damage::TopCrush::place(params, column, x, z);
    return Vector2(static_cast<real_t>(x), static_cast<real_t>(z));
}

void DHVehicle::set_top(const PackedFloat32Array& heights, bool caged) {
    ++tops_changed_;
    if (heights.is_empty()) {
        top_ = {};
        return;
    }
    ERR_FAIL_COND_MSG(heights.size() != damage::kTopColumns, "a top has TOP_ACROSS x TOP_ALONG heights");
    damage::TopParams params;
    params.half_width = body_size_.x * 0.5;
    params.half_length = body_size_.y * 0.5;
    damage::TopGrid grid{};
    for (std::size_t i = 0; i < grid.size(); ++i) {
        grid[i] = heights[static_cast<int64_t>(i)];
    }
    top_.build(params, grid, caged);
}

PackedFloat32Array DHVehicle::top_of(const PackedFloat32Array& heights, const PackedVector3Array& vertices,
                                     const PackedInt32Array& indices, const Transform3D& to_car, const Vector2& size) {
    damage::TopParams params;
    params.half_width = size.x * 0.5;
    params.half_length = size.y * 0.5;
    damage::TopGrid grid;
    grid.fill(params.underside);
    for (std::size_t i = 0; i < grid.size() && heights.size() == damage::kTopColumns; ++i) {
        grid[i] = heights[static_cast<int64_t>(i)];
    }
    const int64_t count = indices.is_empty() ? vertices.size() : indices.size();
    std::vector<damage::Float3> corners;
    corners.reserve(static_cast<std::size_t>(count));
    for (int64_t i = 0; i < count; ++i) {
        const int64_t which = indices.is_empty() ? i : indices[i];
        ERR_FAIL_INDEX_V(which, vertices.size(), heights);
        const Vector3 p = to_car.xform(vertices[which]);
        corners.push_back({static_cast<float>(p.x), static_cast<float>(p.y), static_cast<float>(p.z)});
    }
    damage::raise_to(params, corners.data(), corners.size(), grid);
    PackedFloat32Array out;
    for (const double h : grid) {
        out.push_back(static_cast<float>(h));
    }
    return out;
}

PackedVector3Array DHVehicle::flatten(const PackedVector3Array& current, const Transform3D& to_car, const PackedFloat32Array& from,
                                      const PackedFloat32Array& to) const {
    PackedVector3Array out;
    if (!top_.built() || from.size() != damage::kTopColumns || to.size() != damage::kTopColumns) {
        return out;
    }
    damage::TopGrid original{}, room{}, was{}, now{};
    for (int i = 0; i < damage::kTopColumns; ++i) {
        const auto at = static_cast<std::size_t>(i);
        original[at] = top_.original(i);
        room[at] = top_.room(i);
        was[at] = from[i];
        now[at] = to[i];
    }
    std::vector<damage::Float3> points;
    points.reserve(static_cast<std::size_t>(current.size()));
    for (int64_t i = 0; i < current.size(); ++i) {
        const Vector3 p = to_car.xform(current[i]);
        points.push_back({static_cast<float>(p.x), static_cast<float>(p.y), static_cast<float>(p.z)});
    }
    if (damage::flatten(top_.params(), original, room, was, now, points.data(), points.size()) == 0) {
        return out;
    }
    const Transform3D back = to_car.affine_inverse();
    out = current;
    Vector3* v = out.ptrw();
    for (std::size_t i = 0; i < points.size(); ++i) {
        v[i] = back.xform(Vector3(points[i].x, points[i].y, points[i].z));
    }
    return out;
}

PackedFloat32Array DHVehicle::get_top_crush() const {
    PackedFloat32Array out;
    for (int column = 0; column < damage::kTopColumns && top_.built(); ++column) {
        out.push_back(static_cast<float>(top_.crushed(column)));
    }
    return out;
}

PackedByteArray DHVehicle::get_top_state() const {
    PackedByteArray bytes;
    if (top_.built()) {
        for (const std::uint8_t share : top_.pack()) {
            bytes.push_back(share);
        }
    }
    return bytes;
}

void DHVehicle::set_top_state(const PackedByteArray& bytes) {
    ERR_FAIL_COND_MSG(bytes.size() != damage::kTopColumns, "a top's state has one byte per place");
    if (!top_.built()) {
        return;
    }
    std::array<std::uint8_t, damage::kTopColumns> packed{};
    for (std::size_t i = 0; i < packed.size(); ++i) {
        packed[i] = bytes[static_cast<int64_t>(i)];
    }
    top_.unpack(packed);
}

void DHVehicle::be_flattened(const damage::TopPressed& pressed) {
    const double volume = pressed.total();
    if (!(volume > 0.0)) {
        return;
    }
    const double all = flattened_.total() + volume;
    const double share = volume / all;
    flattened_.x += (pressed.x - flattened_.x) * share;
    flattened_.y += (pressed.y - flattened_.y) * share;
    flattened_.z += (pressed.z - flattened_.z) * share;
    flattened_.front += pressed.front;
    flattened_.cabin += pressed.cabin;
    flattened_.rear += pressed.rear;
    flat_quiet_ = 0;
    if (all > kTellVolume) {
        tell_flattened();
    }
}

void DHVehicle::tell_flattened() {
    const damage::TopPressed told = flattened_;
    flattened_ = {};
    double dealt = 0.0;
    if (damage_enabled_) {
        dealt = damage_.apply_flattening(told.front, told.cabin, told.rear, told.x / std::max(body_size_.x * 0.35, 0.1));
        update_damage_effects();
    }
    emit_signal("flattened", Vector3(static_cast<real_t>(told.x), static_cast<real_t>(told.y), static_cast<real_t>(told.z)),
                told.total(), dealt);
}

// --- The truck -------------------------------------------------------------------

// A solid axle stands at its own angle under the body.
Basis DHVehicle::axle_tilt(int wheel) const {
    if (!params_.solid_axles) {
        return Basis();
    }
    const std::size_t left = wheel < vehicle::kRearLeft ? vehicle::kFrontLeft : vehicle::kRearLeft;
    return Basis(Vector3(0, 0, 1),
                 static_cast<real_t>(std::atan2(wheels_[left + 1].shock - wheels_[left].shock, params_.track_width)));
}

Vector3 DHVehicle::hub_of(const Transform3D& xf, const Vector3& up, int wheel) const {
    const double droop = params_.suspension.rest_length - wheels_[static_cast<std::size_t>(wheel)].shock;
    return xf.xform(mount_local(wheel)) - up * static_cast<real_t>(droop);
}

damage::TopWheel DHVehicle::tire_in(const Transform3D& to_car, const Transform3D& xf, const Vector3& up, int wheel) const {
    const Vector3 hub = to_car.xform(hub_of(xf, up, wheel));
    const Basis turned = xf.basis * axle_tilt(wheel) *
                         Basis(Vector3(0, 1, 0), static_cast<real_t>(-sim_.wheels()[static_cast<std::size_t>(wheel)].steer_angle));
    const Vector3 axle = to_car.basis.xform(turned.get_column(0)).normalized();
    return {hub.x, hub.y, hub.z, axle.x, axle.y, axle.z, params_.wheel_radius, tread_width_ * 0.5};
}

// The wheel sweep and the rays at walls leave out every car with a top.
void DHVehicle::keep_off_tops() {
    if (wall_ray_.is_valid() && tops_kept_off_ == tops_changed_) {
        return;
    }
    if (wall_ray_.is_null()) {
        wall_ray_.instantiate();
        wall_ray_->set_collision_mask(wheel_collision_mask_);
    }
    tops_kept_off_ = tops_changed_;
    TypedArray<RID> exclude;
    exclude.push_back(get_rid());
    for (DHVehicle* car : crumple_cars_) {
        if (car != this && car->top_.built()) {
            exclude.push_back(car->get_rid());
        }
    }
    wheel_query_->set_exclude(exclude);
    wall_ray_->set_exclude(exclude);
}

DHVehicle::SoftTouch DHVehicle::touch_car(PhysicsDirectBodyState3D* self, const Transform3D& xf, const Vector3& up, int wheel) const {
    SoftTouch best;
    for (DHVehicle* car : crumple_cars_) {
        if (car == this || !car->top_.built() || car->get_world_3d() != get_world_3d()) {
            continue;
        }
        PhysicsDirectBodyState3D* state = PhysicsServer3D::get_singleton()->body_get_direct_state(car->get_rid());
        if (state == nullptr || state->get_transform().origin.distance_squared_to(xf.origin) > kNearCar * kNearCar) {
            continue;
        }
        const Transform3D car_xf = state->get_transform();
        const damage::TopTouch found = car->top_.touch(tire_in(car_xf.affine_inverse(), xf, up, wheel), car->crumple_);
        if (found.squash <= best.touch.squash) {
            continue;
        }
        best.car = car;
        best.body = car;
        best.grip = kCarGrip;
        best.normal = car_xf.basis.xform(Vector3(static_cast<real_t>(found.nx), static_cast<real_t>(found.ny), static_cast<real_t>(found.nz))).normalized();
        best.point = car_xf.xform(Vector3(static_cast<real_t>(found.px), static_cast<real_t>(found.py), static_cast<real_t>(found.pz)));
        const Vector3 moving = velocity_at(self, best.point) - velocity_at(state, best.point);
        best.touch = {found.squash, -static_cast<double>(moving.dot(best.normal)), std::max(0.0, static_cast<double>(best.normal.dot(up)))};
    }
    return best;
}

// Walls hide from the sweep, which looks down. Level rays from the hub, the way
// the wheel rolls and out of its side, at two heights.
DHVehicle::SoftTouch DHVehicle::touch_wall(PhysicsDirectSpaceState3D* space, PhysicsDirectBodyState3D* self, const Transform3D& xf,
                                           const Vector3& up, int wheel) {
    SoftTouch best;
    const Vector3 hub = hub_of(xf, up, wheel);
    const Basis turned = xf.basis * Basis(Vector3(0, 1, 0), static_cast<real_t>(-sim_.wheels()[static_cast<std::size_t>(wheel)].steer_angle));
    const Vector3 rolls = -turned.get_column(2).normalized();
    const Vector3 out = turned.get_column(0).normalized() * (wheel % 2 == 0 ? -1.0f : 1.0f);
    const double radius = params_.wheel_radius;
    const Vector3 ahead = self->get_linear_velocity().dot(rolls) < 0.0f ? -rolls : rolls;
    for (int ray = 0; ray < 4; ++ray) {
        const double below = ray % 2 == 0 ? 0.0 : 0.5 * radius;
        const Vector3 way = ray < 2 ? ahead : out;
        const double reach = ray < 2 ? std::sqrt(radius * radius - below * below) : tread_width_ * 0.5;
        const Vector3 from = hub - up * static_cast<real_t>(below);
        wall_ray_->set_from(from);
        wall_ray_->set_to(from + way * static_cast<real_t>(reach));
        const Dictionary hit = space->intersect_ray(wall_ray_);
        if (hit.is_empty()) {
            continue;
        }
        const Vector3 normal = hit["normal"];
        const double facing = -static_cast<double>(normal.dot(way));
        if (std::fabs(normal.dot(up)) > kWallNormal || facing < 0.3) {
            continue;
        }
        const Vector3 point = hit["position"];
        const double squash = (reach - static_cast<double>(from.distance_to(point))) * facing;
        if (squash <= best.touch.squash) {
            continue;
        }
        RigidBody3D* body = Object::cast_to<RigidBody3D>(static_cast<Object*>(hit["collider"]));
        PhysicsDirectBodyState3D* state = body != nullptr ? PhysicsServer3D::get_singleton()->body_get_direct_state(body->get_rid()) : nullptr;
        const Vector3 moving = velocity_at(self, point) - velocity_at(state, point);
        best.body = body;
        best.grip = kWallGrip;
        best.normal = normal;
        best.point = point;
        best.touch = {squash, -static_cast<double>(moving.dot(normal)), std::max(0.0, static_cast<double>(normal.dot(up)))};
    }
    return best;
}

// Two of these trucks wheel to wheel. Each works out its own half.
DHVehicle::SoftTouch DHVehicle::touch_tire(PhysicsDirectBodyState3D* self, const Transform3D& xf, const Vector3& up, int wheel) const {
    SoftTouch best;
    const Vector3 hub = hub_of(xf, up, wheel);
    for (DHVehicle* truck : soft_trucks_) {
        if (truck == this || truck->get_world_3d() != get_world_3d()) {
            continue;
        }
        PhysicsDirectBodyState3D* state = PhysicsServer3D::get_singleton()->body_get_direct_state(truck->get_rid());
        if (state == nullptr || state->get_transform().origin.distance_squared_to(xf.origin) > kNearCar * kNearCar) {
            continue;
        }
        const Transform3D theirs = state->get_transform();
        for (int i = 0; i < vehicle::kWheelCount; ++i) {
            Vector3 apart = hub - truck->hub_of(theirs, theirs.basis.get_column(1).normalized(), i);
            const double higher = std::fabs(static_cast<double>(apart.dot(up)));
            apart -= up * apart.dot(up);
            const double between = apart.length();
            const double touching = kTireMeetsTire * (params_.wheel_radius + truck->params_.wheel_radius);
            const double squash = 0.5 * (touching - between);
            if (between < 0.05 || higher > touching || squash <= best.touch.squash) {
                continue;
            }
            best.normal = apart / static_cast<real_t>(between);
            best.point = hub - best.normal * static_cast<real_t>(between * 0.5);
            best.grip = kCarGrip;
            const Vector3 moving = velocity_at(self, best.point) - velocity_at(state, best.point);
            best.touch = {squash, -0.5 * static_cast<double>(moving.dot(best.normal)), 0.0};
        }
    }
    return best;
}

DHVehicle::SoftTouch DHVehicle::touch_things(PhysicsDirectSpaceState3D* space, PhysicsDirectBodyState3D* self, const Transform3D& xf,
                                             const Vector3& up, int wheel) {
    const SoftTouch car = touch_car(self, xf, up, wheel);
    const SoftTouch wall = touch_wall(space, self, xf, up, wheel);
    const SoftTouch tire = touch_tire(self, xf, up, wheel);
    const SoftTouch& firmer = wall.touch.squash > tire.touch.squash ? wall : tire;
    return car.touch.squash >= firmer.touch.squash ? car : firmer;
}

// The push and the rubbing of whatever a tire is against besides what it stands on.
void DHVehicle::lean_on_things(PhysicsDirectBodyState3D* self, const Transform3D& xf, const Vector3& up, int wheel,
                               const SoftTouch& touch, double force, double delta) {
    const Vector3 arm = touch.point - xf.origin;
    PhysicsDirectBodyState3D* state = touch.body != nullptr ? PhysicsServer3D::get_singleton()->body_get_direct_state(touch.body->get_rid()) : nullptr;
    // How the tread slides over it: the chassis' speed there less the wheel's turning.
    const vehicle::WheelOutput& out = sim_.wheels()[static_cast<std::size_t>(wheel)];
    const Vector3 hub = hub_of(xf, up, wheel);
    const Vector3 axle = (xf.basis * Basis(Vector3(0, 1, 0), static_cast<real_t>(-out.steer_angle))).get_column(0).normalized();
    const Vector3 tread = axle.cross(touch.point - hub) * static_cast<real_t>(-out.omega);
    Vector3 slide = velocity_at(self, touch.point) - velocity_at(state, touch.point) + tread;
    slide -= touch.normal * slide.dot(touch.normal);
    Vector3 push = touch.normal * static_cast<real_t>(force);
    const double sliding = slide.length();
    if (sliding > 1e-3) {
        push -= slide * static_cast<real_t>(touch.grip * force * std::min(1.0, sliding / kGripSpeed) / sliding);
    }
    apply_force(push, arm);
    if (touch.body != nullptr) {
        touch.body->apply_force(-push, touch.point - touch.body->get_global_position());
    }
    if (touch.car != nullptr) {
        press_top(xf, up, wheel, touch, force, delta);
    }
}

// What a tire does to the car it's pressed against.
void DHVehicle::press_top(const Transform3D& xf, const Vector3& up, int wheel, const SoftTouch& touch, double force, double delta) {
    DHVehicle* car = touch.car;
    PhysicsDirectBodyState3D* state = PhysicsServer3D::get_singleton()->body_get_direct_state(car->get_rid());
    if (state == nullptr) {
        return;
    }
    const Transform3D car_xf = state->get_transform();
    car->be_flattened(car->top_.press(tire_in(car_xf.affine_inverse(), xf, up, wheel), car->crumple_, force, delta));
    const Vector3 out = car_xf.basis.xform_inv(touch.normal);
    if (out.y > kSteep) {
        return;
    }
    // Against its side, as a bumper would be: that metal folds inward, and it's a crash.
    const Vector3 at = car_xf.affine_inverse().xform(touch.point);
    const bool end = std::fabs(out.z) > std::fabs(out.x);
    const int face = end ? (out.z < 0.0f ? damage::kFaceFront : damage::kFaceRear) : (out.x < 0.0f ? damage::kFaceLeft : damage::kFaceRight);
    car->crumple_.yield_to(car->crumple_.nearest_node(face, end ? at.x : at.z), force, kStripsWide, kFoldSpeed * delta);
    const double inverse_mass = 1.0 / std::max(static_cast<double>(car->get_mass()), 1.0) + 1.0 / std::max(static_cast<double>(get_mass()), 1.0);
    car->note_crash(static_cast<int64_t>(get_instance_id()), touch.point, -touch.normal, force, touch.touch.closing, inverse_mass, delta);
}

}  // namespace dh
