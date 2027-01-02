// SPDX-License-Identifier: GPL-3.0-or-later
#include "vehicle_body.hpp"

#include "ground_map.hpp"

#include <algorithm>
#include <cmath>
#include <memory>
#include <thread>

#include <godot_cpp/classes/collision_object3d.hpp>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>

using namespace godot;

namespace dh {
namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kDegToRad = kPi / 180.0;
constexpr double kLugsInMetal = 1.25;          // 12 cm of tread biting into folding sheet metal
constexpr real_t kMinGroundNormalDot = 0.35f;  // steeper contacts (walls) aren't ground
constexpr real_t kMovingGroundSpeed = 0.5f;    // m/s; ground body counts as moving above this
constexpr real_t kLeastUpright = 0.5f;         // the strut's share of a push from a slope, at least
constexpr double kLipSpeed = 3.0;              // m/s a lip can drive a wheel up at; the tire folds round the rest
// Constructed on first use: godot-cpp isn't initialized while static
// globals are being constructed at library load.
const StringName& surface_meta_key() {
    static const StringName key("dh_surface");
    return key;
}

// Bodies with this meta never let a car on them select reverse (trailer deck).
const StringName& no_reverse_meta_key() {
    static const StringName key("dh_no_reverse");
    return key;
}

// A DHGroundMap on the body: grip that varies from place to place.
const StringName& ground_map_meta_key() {
    static const StringName key("dh_ground_map");
    return key;
}

vehicle::GroundSample uniform_ground(int surface, vehicle::Tires tires) {
    return {surface, vehicle::surface_grip(surface, tires)};
}

// The body's ground map, if it's what decides here (see ground_under).
Ref<DHGroundMap> ground_map_of(Object* collider, int shape) {
    CollisionObject3D* body = Object::cast_to<CollisionObject3D>(collider);
    if (body == nullptr || !body->has_meta(ground_map_meta_key())) {
        return {};
    }
    Object* owner = body->shape_owner_get_owner(body->shape_find_owner(shape));
    if (owner != nullptr && owner->has_meta(surface_meta_key())) {
        return {};
    }
    return body->get_meta(ground_map_meta_key());
}

// What a contact stands on. A "dh_surface" meta on the CollisionShape3D node
// wins over the body, so one body can mix materials (trailer deck vs ramp);
// then a ground map; then the body's own "dh_surface". Defaults to 0 (loose
// dirt).
vehicle::GroundSample ground_under(Object* collider, int shape, const Vector3& point, vehicle::Tires tires) {
    if (collider == nullptr) {
        return uniform_ground(0, tires);
    }
    if (CollisionObject3D* body = Object::cast_to<CollisionObject3D>(collider)) {
        Object* owner = body->shape_owner_get_owner(body->shape_find_owner(shape));
        if (owner != nullptr && owner->has_meta(surface_meta_key())) {
            return uniform_ground(static_cast<int>(owner->get_meta(surface_meta_key())), tires);
        }
        if (body->has_meta(ground_map_meta_key())) {
            const Ref<DHGroundMap> map = body->get_meta(ground_map_meta_key());
            if (map.is_valid()) {
                const Vector3 local = body->get_global_transform().affine_inverse().xform(point);
                return map->ground().sample(local.x, local.z, tires);
            }
        }
    }
    return uniform_ground(static_cast<int>(collider->get_meta(surface_meta_key(), 0)), tires);
}

// Velocity of a point on any physics body (static bodies report zero).
Vector3 body_point_velocity(const RID& body, const Vector3& world_point) {
    PhysicsDirectBodyState3D* state = PhysicsServer3D::get_singleton()->body_get_direct_state(body);
    if (state == nullptr) {
        return Vector3();
    }
    return state->get_velocity_at_local_position(world_point - state->get_transform().origin);
}

// How fast the strut shortens over ground that faces `normal`: a car leaning or
// diving over flat ground isn't sinking, and one driving up a ramp is, both
// more so the faster it goes.
double closing_speed(const Vector3& over_ground, const Vector3& normal, const Vector3& up) {
    const double closing = -over_ground.dot(normal) / std::max(normal.dot(up), kLeastUpright);
    const double most = std::max(kLipSpeed, std::fabs(static_cast<double>(over_ground.dot(up))));
    return std::clamp(closing, -most, most);
}

}  // namespace

int64_t DHVehicle::sim_time_usec_ = 0;
std::vector<DHVehicle*> DHVehicle::in_tree_;

DHVehicle::DHVehicle() : sim_(params_) {
    wheel_shape_.instantiate();
    wheel_shape_->set_radius(static_cast<real_t>(params_.wheel_radius));
    wheel_shape_->set_height(static_cast<real_t>(tread_width_));
    wheel_query_.instantiate();
    wheel_query_->set_shape(wheel_shape_);
}

void DHVehicle::_notification(int what) {
    switch (what) {
        case NOTIFICATION_READY:
            on_ready();
            break;
        case NOTIFICATION_PHYSICS_PROCESS:
            physics_tick(get_physics_process_delta_time());
            break;
        case NOTIFICATION_ENTER_TREE:
            join_crumple_cars(crumple_zones_ && !Engine::get_singleton()->is_editor_hint());
            tops_changed_ += top_.built() ? 1 : 0;
            join_soft_trucks(is_soft() && !Engine::get_singleton()->is_editor_hint());
            in_tree_.push_back(this);
            break;
        case NOTIFICATION_EXIT_TREE:
            join_crumple_cars(false);
            tops_changed_ += top_.built() ? 1 : 0;
            join_soft_trucks(false);
            in_tree_.erase(std::remove(in_tree_.begin(), in_tree_.end(), this), in_tree_.end());
            break;
        default:
            break;
    }
}

void DHVehicle::on_ready() {
    if (Engine::get_singleton()->is_editor_hint()) {
        set_physics_process(false);
        return;
    }
    // Godot damps every body by 10% of its speed a second unless told not to.
    // On a car that's a phantom 0.1 g brake at racing speed; air and rolling
    // drag are already in the sim.
    set_linear_damp_mode(RigidBody3D::DAMP_MODE_REPLACE);
    set_angular_damp_mode(RigidBody3D::DAMP_MODE_REPLACE);
    TypedArray<RID> exclude;
    exclude.push_back(get_rid());
    wheel_query_->set_exclude(exclude);
    wheel_query_->set_collision_mask(wheel_collision_mask_);
    join_soft_trucks(is_soft());
    if (damage_enabled_) {
        set_contact_monitor(true);
        set_max_contacts_reported(std::max(get_max_contacts_reported(), 8));
    }
    if (crumple_zones_) {
        setup_crumple_zones();
    }
    set_physics_process(true);
}

namespace {
// A crash resolves over a few physics steps; impulses from one collider are
// summed until contact ends or this many ticks pass, then applied as one hit.
constexpr int kImpactWindowTicks = 12;
// Impacts below this are not even reported (resting contact, scrapes).
constexpr double kReportImpulse = 800.0;
constexpr double kShakenBy = 3.0;         // m/s knocked into or out of a car that shakes it fully
constexpr double kShakenSeconds = 0.9;    // to settle again after that
constexpr double kShakenGripLoss = 0.2;   // share of the grip gone meanwhile
}  // namespace

void DHVehicle::gather_impacts(PhysicsDirectBodyState3D* state, const Transform3D& xf) {
    for (PendingImpact& p : pending_impacts_) {
        p.seen = false;
    }
    const Transform3D to_local = xf.affine_inverse();
    const int count = state->get_contact_count();
    for (int i = 0; i < count; ++i) {
        const double impulse = state->get_contact_impulse(i).length();
        if (!(impulse > 0.0)) {
            continue;
        }
        const int64_t id = static_cast<int64_t>(state->get_contact_collider_id(i));
        if (add_to_crash(id, impulse)) {
            continue;  // the metal is already folding against this: one crash, not two
        }
        auto it = std::find_if(pending_impacts_.begin(), pending_impacts_.end(),
                               [id](const PendingImpact& p) { return p.collider_id == id; });
        if (it == pending_impacts_.end()) {
            pending_impacts_.push_back({});
            it = std::prev(pending_impacts_.end());
            it->collider_id = id;
            it->wall = Object::cast_to<RigidBody3D>(state->get_contact_collider_object(i)) == nullptr;
        }
        const Vector3 point = to_local.xform(state->get_contact_local_position(i));
        const Vector3 normal = xf.basis.xform_inv(state->get_contact_local_normal(i));
        it->impulse += impulse;
        it->weighted_point += point * static_cast<real_t>(impulse);
        it->weighted_normal += normal * static_cast<real_t>(impulse);
        it->seen = true;
    }
    for (auto it = pending_impacts_.begin(); it != pending_impacts_.end();) {
        ++it->ticks;
        if (!it->seen || it->ticks >= kImpactWindowTicks) {
            flush_impact(*it);
            it = pending_impacts_.erase(it);
        } else {
            ++it;
        }
    }
}

void DHVehicle::flush_impact(const PendingImpact& p) {
    if (p.impulse < kReportImpulse) {
        return;
    }
    const real_t inv = static_cast<real_t>(1.0 / p.impulse);
    const Vector3 point = p.weighted_point * inv;
    Vector3 normal = p.weighted_normal * inv;
    if (normal.length_squared() > 1e-8f) {
        normal.normalize();
    }
    // Dropping onto the ground isn't driving into a wall.
    const double dealt = take_hit(point, p.impulse, p.wall && std::fabs(normal.y) < kMinGroundNormalDot, get_mass());
    emit_signal("impacted", point, normal, p.impulse, dealt);
}

double DHVehicle::apply_impact(const Vector3& local_point, double impulse) {
    return take_hit(local_point, impulse, false, get_mass());
}

double DHVehicle::take_hit(const Vector3& local_point, double impulse, bool wall, double mass) {
    if (!damage_enabled_) {
        return 0.0;
    }
    const double dealt = damage_.apply_impact({local_point.x, local_point.y, local_point.z, impulse, wall, mass > 0.0 ? mass : get_mass()});
    update_damage_effects();
    return dealt;
}

void DHVehicle::shake(const Vector3& local_point, double speed_change) {
    const double back = std::clamp(static_cast<double>(local_point.z) / 2.4, -1.0, 1.0);  // -1 nose, 1 tail
    const double much = std::max(0.0, speed_change) / kShakenBy;
    shaken_[0] = std::min(1.0, shaken_[0] + much * (0.6 - 0.4 * back));
    shaken_[1] = std::min(1.0, shaken_[1] + much * (0.6 + 0.4 * back));
}

void DHVehicle::settle(double delta) {
    if (shaken_[0] <= 0.0 && shaken_[1] <= 0.0) {
        return;
    }
    for (double& axle : shaken_) {
        axle = std::max(0.0, axle - delta / kShakenSeconds);
    }
    update_damage_effects();
}

void DHVehicle::update_damage_effects() {
    const damage::DamageEffects fx = damage_.effects();
    vehicle::HandlingModifiers mods;
    mods.engine_power = fx.engine_power;
    for (std::size_t i = 0; i < mods.grip.size(); ++i) {
        mods.grip[i] = fx.wheel_grip[i] * (1.0 - kShakenGripLoss * shaken_[i / 2]);
    }
    mods.structure = fx.corner_stiffness;
    mods.broken = fx.spring_broken;
    mods.body = fx.body_stiffness;
    mods.standing = get_mass() * 9.81 / 4.0 / std::max(params_.suspension.spring_rate, 1.0);
    mods.toe = fx.wheel_toe;
    mods.drag = fx.wheel_drag;
    mods.rub = fx.wheel_rub;
    mods.flat = fx.wheel_flat;
    sim_.set_modifiers(mods);
    if (was_alive_ && !fx.alive) {
        was_alive_ = false;
        emit_signal("destroyed");
    }
}

void DHVehicle::set_damage_enabled(bool enabled) {
    damage_enabled_ = enabled;
}

double DHVehicle::get_zone_health(int zone) const {
    ERR_FAIL_INDEX_V(zone, damage::kZoneCount, 0.0);
    return damage_.health(static_cast<damage::Zone>(zone));
}

void DHVehicle::reset_damage() {
    damage_.reset();
    was_alive_ = true;
    pending_impacts_.clear();
    crashes_.clear();
    crumple_.reset();
    top_.reset();
    flattened_ = {};
    shaken_ = {};
    update_damage_effects();
}

PackedByteArray DHVehicle::get_damage_state() const {
    PackedByteArray bytes;
    const auto packed = damage_.pack();
    bytes.resize(static_cast<int64_t>(packed.size()));
    for (std::size_t i = 0; i < packed.size(); ++i) {
        bytes.set(static_cast<int64_t>(i), packed[i]);
    }
    return bytes;
}

void DHVehicle::set_damage_state(const PackedByteArray& bytes) {
    ERR_FAIL_COND_MSG(bytes.size() != damage::kZoneCount, "damage state must have one byte per zone");
    std::array<std::uint8_t, damage::kZoneCount> packed{};
    for (std::size_t i = 0; i < packed.size(); ++i) {
        packed[i] = bytes[static_cast<int64_t>(i)];
    }
    damage_.unpack(packed);
    // The host's word on how bashed in each side is, for cars that only
    // follow it: they never crash here themselves.
    constexpr double kCrushPerDamage = 0.9 / damage::kFullHealth;
    const std::array<damage::Zone, damage::kFaceCount> zones{damage::kFront, damage::kRear, damage::kLeft, damage::kRight};
    const bool good_as_new = std::all_of(packed.begin(), packed.end(), [](std::uint8_t h) { return h >= 100; });
    if (good_as_new) {
        crumple_.reset();
    }
    for (int face = 0; face < damage::kFaceCount; ++face) {
        const double lost = damage::kFullHealth - damage_.health(zones[static_cast<std::size_t>(face)]);
        crumple_.ensure_crushed(face, lost * kCrushPerDamage);
    }
    was_alive_ = damage_.alive();
    update_damage_effects();
}

bool DHVehicle::valid_wheel(int wheel) const {
    return wheel >= 0 && wheel < vehicle::kWheelCount;
}

Vector3 DHVehicle::mount_local(int wheel) const {
    const double half_track = params_.track_width * 0.5;
    const double half_base = params_.wheelbase * 0.5;
    const bool left = wheel == vehicle::kFrontLeft || wheel == vehicle::kRearLeft;
    const bool front = wheel < vehicle::kRearLeft;
    return Vector3(static_cast<real_t>(left ? -half_track : half_track), static_cast<real_t>(mount_height_),
                   static_cast<real_t>((front ? -half_base : half_base) + axle_offset_));
}

DHVehicle::WheelHit DHVehicle::probe_wheel(PhysicsDirectSpaceState3D* space, const Transform3D& xf,
                                           const Vector3& up, int wheel) {
    // Swept from fully compressed (centre at the mount) to fully extended.
    const double rest = params_.suspension.rest_length;
    WheelHit hit = sweep_wheel(space, xf, up, wheel, 0.0, rest);
    if (!hit.hit) {
        // Track surfaces are thin sheets, and a sweep that starts part way
        // through one finds nothing (a car landing crooked on a banked turn,
        // resting on its sill). From higher up the ground is under it again.
        hit = sweep_wheel(space, xf, up, wheel, params_.wheel_radius, params_.wheel_radius);
        hit.compression = rest;
    }
    if (!hit.hit) {
        // The tire is up against a wall or another car, which hides the ground
        // under it. Left without support the corner would drop onto its belly
        // and never get up. Look straight down through the hub.
        hit = ray_under_wheel(space, xf, up, wheel);
    }
    return hit;
}

DHVehicle::WheelHit DHVehicle::ray_under_wheel(PhysicsDirectSpaceState3D* space, const Transform3D& xf,
                                               const Vector3& up, int wheel) {
    WheelHit hit;
    const double rest = params_.suspension.rest_length;
    const double reach = rest + 2.0 * params_.wheel_radius;
    const Vector3 from = xf.xform(mount_local(wheel)) + up * static_cast<real_t>(params_.wheel_radius);
    const Ref<PhysicsRayQueryParameters3D> ray = PhysicsRayQueryParameters3D::create(
        from, from - up * static_cast<real_t>(reach), wheel_query_->get_collision_mask(), wheel_query_->get_exclude());
    const Dictionary info = space->intersect_ray(ray);
    if (info.is_empty()) {
        return hit;
    }
    const Vector3 normal = info["normal"];
    if (normal.dot(up) < kMinGroundNormalDot) {
        return hit;
    }
    hit.hit = true;
    hit.point = info["position"];
    hit.normal = normal;
    hit.rid = info["rid"];
    hit.shape = info["shape"];
    hit.collider_id = info["collider_id"];
    hit.compression = std::clamp(reach - static_cast<double>((from - hit.point).dot(up)), 0.0, rest);
    return hit;
}

DHVehicle::WheelHit DHVehicle::sweep_wheel(PhysicsDirectSpaceState3D* space, const Transform3D& xf, const Vector3& up,
                                           int wheel, double from, double length) {
    WheelHit hit;
    // Cylinder axis (local Y) turned onto the axle (car X).
    const Transform3D start(xf.basis * axle_tilt(wheel) * Basis(Vector3(0, 0, 1), static_cast<real_t>(kPi * 0.5)),
                            xf.xform(mount_local(wheel)) + up * static_cast<real_t>(from));
    const Vector3 motion = -up * static_cast<real_t>(length);
    wheel_query_->set_transform(start);
    wheel_query_->set_motion(motion);
    const PackedFloat32Array fractions = space->cast_motion(wheel_query_);
    if (fractions.size() < 2 || fractions[1] >= 1.0f) {
        return hit;  // nothing within reach
    }
    Transform3D touching = start;
    touching.origin += motion * fractions[1];
    wheel_query_->set_transform(touching);
    wheel_query_->set_motion(Vector3());
    const Dictionary info = space->get_rest_info(wheel_query_);
    if (info.is_empty()) {
        return hit;
    }
    const Vector3 normal = info["normal"];
    if (normal.dot(up) < kMinGroundNormalDot) {
        return hit;  // scraping a wall, not standing on something
    }
    hit.hit = true;
    hit.point = info["point"];
    hit.normal = normal;
    hit.rid = info["rid"];
    hit.shape = info["shape"];
    hit.collider_id = info["collider_id"];
    hit.compression = length * (1.0 - static_cast<double>(fractions[0]));
    return hit;
}

DHVehicle::Footing DHVehicle::footing_under(const WheelHit& hit, const Vector3& point) const {
    Footing out;
    Object* collider = ObjectDB::get_instance(static_cast<uint64_t>(hit.collider_id));
    out.ground = ground_under(collider, hit.shape, hit.point, tires_);
    out.map = ground_map_of(collider, hit.shape);
    if (out.map.is_valid() && !out.map->ruts().any()) {
        out.map.unref();
    }
    if (out.map.is_valid()) {
        out.map_place = Object::cast_to<Node3D>(collider)->get_global_transform();
        const Vector3 local = out.map_place.affine_inverse().xform(point);
        out.at = out.map->ruts().place(local.x, local.z);
    }
    return out;
}

bool DHVehicle::stand_in_ruts(int wheel, Footing& footing, const WheelHit& hit, double delta) {
    const auto idx = static_cast<std::size_t>(wheel);
    WheelState& ws = wheels_[idx];
    if (footing.map.is_null()) {
        ws.rut = {};
        return true;
    }
    const vehicle::Ruts& ruts = footing.map->ruts();
    const vehicle::RutSample rut = ruts.under(footing.at.at);
    // Last tick's: the springs haven't been worked out yet.
    const double carried = sim_.wheels()[idx].suspension_force;
    ws.rut.follow(-rut.depth, carried, delta);
    ws.compression = std::min(ws.compression + ws.rut.height, params_.suspension.rest_length);
    if (ws.compression <= 0.0) {
        ws.rut = {};
        return false;
    }
    const auto along_ground = [&](const track::Point& way) {
        const Vector3 level = footing.map_place.basis.xform(Vector3(static_cast<real_t>(way.x), 0, static_cast<real_t>(way.z)));
        return (level - hit.normal * level.dot(hit.normal)).normalized();
    };
    footing.uphill = along_ground(footing.at.out) * static_cast<real_t>(rut.outward) +
                     along_ground(footing.at.on) * static_cast<real_t>(rut.ahead);
    footing.ground.grip = vehicle::grip_in(footing.ground, rut, ruts.snowy(), ws.rut,
                                           {tires_, carried, params_.tire.nominal_load,
                                            std::fabs(ground_relative_speed_)});
    return true;
}

void DHVehicle::press_ruts(int wheel, const Footing& footing, const Vector3& over_ground, double delta) {
    vehicle::Ruts* ruts = footing.map.is_valid() ? footing.map->ruts_to_press() : nullptr;
    if (ruts == nullptr) {
        return;
    }
    const vehicle::WheelOutput& out = sim_.wheels()[static_cast<std::size_t>(wheel)];
    const Vector3 local = footing.map_place.basis.inverse().xform(over_ground);
    const double speed = std::hypot(local.x, local.z);
    const double travel = vehicle::worked_distance(speed, out.omega * params_.wheel_radius, delta);
    if (travel < 1e-5) {
        return;
    }
    // Spinning on the spot it digs the way it points.
    const Vector3 nose = footing.map_place.basis.inverse().xform(-get_global_transform().basis.get_column(2));
    const double x = speed > 0.2 ? local.x : nose.x, z = speed > 0.2 ? local.z : nose.z;
    const double size = std::hypot(x, z);
    if (size < 1e-6) {
        return;
    }
    const vehicle::Ruts::Place& at = footing.at;
    ruts->press(at.at, (x * at.out.x + z * at.out.z) / size, (x * at.on.x + z * at.on.z) / size, travel,
                out.ground_load * wheels_[static_cast<std::size_t>(wheel)].rut.load,
                vehicle::dig_share(out.slip_ratio, out.slip_angle, speed));
}

namespace {
constexpr int kHelpers = 3;  // more than this wait for each other more than they help
std::unique_ptr<Crew> crew;
}  // namespace

void DHVehicle::dismiss_crew() {
    crew.reset();
}

void DHVehicle::survey_all() {
    struct Lookout {
        DHVehicle* car;
        PhysicsDirectSpaceState3D* space;
        Transform3D from;
        bool metal;
    };
    const uint64_t frame = Engine::get_singleton()->get_physics_frames();
    std::vector<Lookout> lookouts;
    for (DHVehicle* car : in_tree_) {
        if (!car->is_physics_processing() || !car->can_process()) {
            continue;
        }
        if (car->is_soft()) {
            car->keep_off_tops();
        }
        PhysicsDirectSpaceState3D* space = car->get_world_3d()->get_direct_space_state();
        PhysicsDirectBodyState3D* body = PhysicsServer3D::get_singleton()->body_get_direct_state(car->get_rid());
        if (space != nullptr && body != nullptr) {
            lookouts.push_back({car, space, body->get_transform(), car->feels_metal()});
        }
    }
    if (!crew) {
        crew = std::make_unique<Crew>(std::clamp(static_cast<int>(std::thread::hardware_concurrency()) - 1, 0, kHelpers));
    }
    crew->run(static_cast<int>(lookouts.size()), [&](int i) {
        const Lookout& lookout = lookouts[static_cast<std::size_t>(i)];
        lookout.car->look_around(lookout.space, lookout.from, lookout.metal, frame);
    });
}

// Runs on any thread, several cars at a time: the physics takes questions from
// all of them, but anything to do with the bodies found has to wait for the
// main thread (even looking one up by its id writes to it).
void DHVehicle::look_around(PhysicsDirectSpaceState3D* space, const Transform3D& xf, bool metal, uint64_t frame) {
    const Vector3 up = xf.basis.get_column(1).normalized();
    for (int i = 0; i < vehicle::kWheelCount; ++i) {
        survey_.wheels[static_cast<std::size_t>(i)] = probe_wheel(space, xf, up, i);
    }
    survey_.near_metal.clear();
    if (metal && crumple_query_.is_valid()) {
        crumple_query_->set_transform(xf);
        const TypedArray<Dictionary> near_by = space->intersect_shape(crumple_query_, 8);
        for (int i = 0; i < near_by.size(); ++i) {
            const Dictionary found = near_by[i];
            survey_.near_metal.push_back(found["collider_id"]);
        }
    }
    survey_.from = xf;
    survey_.tops = tops_changed_;
    survey_.frame = frame;
}

void DHVehicle::physics_tick(double delta) {
    const int64_t start = static_cast<int64_t>(Time::get_singleton()->get_ticks_usec());

    PhysicsDirectSpaceState3D* space = get_world_3d()->get_direct_space_state();
    PhysicsDirectBodyState3D* self = PhysicsServer3D::get_singleton()->body_get_direct_state(get_rid());
    ERR_FAIL_NULL(space);
    ERR_FAIL_NULL(self);

    const Transform3D xf = self->get_transform();
    const Vector3 up = xf.basis.get_column(1).normalized();
    const Vector3 body_forward = -xf.basis.get_column(2).normalized();
    const Vector3 velocity = self->get_linear_velocity();
    forward_speed_ = velocity.dot(body_forward);

    if (flattened_.total() > 0.0 && ++flat_quiet_ > 3) {
        tell_flattened();
    }
    if (is_soft()) {
        keep_off_tops();
    }
    const uint64_t frame = Engine::get_singleton()->get_physics_frames();
    if (survey_.frame != frame) {
        survey_all();
    }
    if (survey_.frame != frame || survey_.from != xf || (is_soft() && survey_.tops != tops_changed_)) {
        look_around(space, xf, feels_metal(), frame);  // put down somewhere else since
    }

    if (is_freeze_enabled()) {
        // Moved by something else (a network client's view of a remote car):
        // keep the wheels on the ground and rolling, apply no forces.
        for (int i = 0; i < vehicle::kWheelCount; ++i) {
            WheelState& ws = wheels_[static_cast<std::size_t>(i)];
            const WheelHit& hit = survey_.wheels[static_cast<std::size_t>(i)];
            ws.in_contact = hit.hit;
            ws.compression = hit.hit ? hit.compression : 0.0;
            if (hit.hit) {
                const Footing footing = footing_under(hit, hit.point);
                ws.surface = footing.ground.surface;  // for sound and dust
                if (footing.map.is_valid()) {
                    ws.compression = std::clamp(ws.compression - footing.map->ruts().under(footing.at.at).depth, 0.0,
                                                params_.suspension.rest_length);
                }
            }
            if (is_soft()) {
                // The ground's share of the shock, and what it takes to stand on a car.
                const SoftTouch car = touch_car(self, xf, up, i);
                const double give = params_.tire_spring.rate / (params_.tire_spring.rate + params_.suspension.spring_rate);
                const double wanted = std::max(ws.compression * give, car.touch.upright > 0.3 ? ws.shock + car.touch.squash * give : 0.0);
                ws.in_contact = ws.in_contact || car.touch.squash > 0.0;
                ws.shock += (std::min(wanted, params_.suspension.travel) - ws.shock) * std::min(1.0, delta / 0.05);
            }
            ws.spin_angle = std::fmod(ws.spin_angle - forward_speed_ / params_.wheel_radius * delta,
                                      2.0 * 3.14159265358979323846);
        }
        return;
    }
    double relative_speed_sum = 0.0;
    int contact_count = 0;
    bool on_moving_ground = false;

    // Gather contacts. Steer angles come from the previous tick's sim output.
    std::array<vehicle::WheelContact, vehicle::kWheelCount> contacts{};
    std::array<Vector3, vehicle::kWheelCount> wheel_fwd{};
    std::array<Vector3, vehicle::kWheelCount> wheel_side{};
    std::array<Vector3, vehicle::kWheelCount> wheel_normal{};
    std::array<Object*, vehicle::kWheelCount> ground{};
    std::array<Footing, vehicle::kWheelCount> footing{};
    std::array<Vector3, vehicle::kWheelCount> over_ground{};
    std::array<SoftTouch, vehicle::kWheelCount> beside{};
    std::array<SoftTouch, vehicle::kWheelCount> standing_on{};
    const bool soft = is_soft();
    for (int i = 0; i < vehicle::kWheelCount; ++i) {
        const auto idx = static_cast<std::size_t>(i);
        WheelState& ws = wheels_[idx];
        WheelHit hit = survey_.wheels[idx];
        // Which of two things a soft tire stands on: the one it's pressed into more.
        const SoftTouch thing = soft ? touch_things(space, self, xf, up, i) : SoftTouch{};
        const double into_ground = hit.hit ? (hit.compression - ws.shock) * static_cast<double>(hit.normal.dot(up)) : 0.0;
        const bool on_thing = thing.car != nullptr && thing.touch.squash > std::max(into_ground, 0.0);
        if (on_thing) {
            if (into_ground > 0.0) {
                beside[idx].touch = {into_ground, 0.0, static_cast<double>(hit.normal.dot(up))};
                beside[idx].point = hit.point;
                beside[idx].normal = hit.normal;
            }
            standing_on[idx] = thing;
            hit.hit = true;
            hit.point = thing.point;
            hit.normal = thing.normal;
            hit.rid = thing.car->get_rid();
            hit.shape = 0;
            hit.collider_id = static_cast<int64_t>(thing.car->get_instance_id());
            hit.compression = std::min(ws.shock + thing.touch.squash, params_.suspension.rest_length);
        } else {
            beside[idx] = thing;
            // The sweep finds ground that the drooping shock hasn't got down to yet.
            hit.hit = hit.hit && (!soft || into_ground > 0.0);
        }
        contacts[idx].other = beside[idx].touch;
        ws.in_contact = hit.hit;
        if (!ws.in_contact) {
            ws.compression = 0.0;
            ws.closing = 0.0;
            ws.collider_id = 0;
            ws.rut = {};
            continue;
        }
        const Vector3 point = hit.point;
        const Vector3 normal = hit.normal;
        Object* collider = ObjectDB::get_instance(static_cast<uint64_t>(hit.collider_id));
        ground[idx] = collider;

        ws.compression = hit.compression;
        ws.collider_id = hit.collider_id;

        const double steer = sim_.wheels()[idx].steer_angle;
        const Vector3 steered = body_forward.rotated(up, static_cast<real_t>(-steer));
        Vector3 fwd = steered - normal * steered.dot(normal);
        if (fwd.length_squared() < 1e-6f) {
            fwd = body_forward;
        }
        fwd.normalize();
        wheel_fwd[idx] = fwd;
        wheel_side[idx] = normal.cross(fwd).normalized();

        // The probe is as wide as the tire and leans with the body, so it
        // touches at the tire's edge. Axles keep a real tire flat on the
        // ground: push at the middle of it, or the edges prop the body up.
        const double drop = params_.suspension.rest_length - hit.compression + params_.wheel_radius;
        const Vector3 foot = xf.xform(mount_local(i)) - up * static_cast<real_t>(drop);
        ws.contact_point = on_thing ? point : point - wheel_side[idx] * (point - foot).dot(wheel_side[idx]);
        if (on_thing) {
            footing[idx].ground = uniform_ground(static_cast<int>(vehicle::Surface::Steel), tires_);
            footing[idx].ground.grip.mu = kLugsInMetal;
        } else {
            footing[idx] = footing_under(hit, ws.contact_point);
        }
        ws.surface = footing[idx].ground.surface;
        if (!stand_in_ruts(i, footing[idx], hit, delta)) {
            ws.in_contact = false;
            ws.compression = 0.0;
            continue;
        }

        Vector3 v_rel = self->get_velocity_at_local_position(ws.contact_point - xf.origin);
        if (Object::cast_to<RigidBody3D>(collider) != nullptr) {
            const Vector3 ground_velocity = body_point_velocity(hit.rid, ws.contact_point);  // trailer, other cars
            v_rel -= ground_velocity;
            // Braking on a moving body (or one that asks for it, like the
            // trailer deck even when the rig is stopped) holds the car
            // instead of selecting reverse.
            on_moving_ground = !on_thing && (on_moving_ground || ground_velocity.length() > kMovingGroundSpeed ||
                               collider->has_meta(no_reverse_meta_key()));
        }
        over_ground[idx] = v_rel;
        relative_speed_sum += v_rel.dot(body_forward);
        ++contact_count;
        vehicle::WheelContact& c = contacts[idx];
        c.in_contact = true;
        c.compression = ws.compression;
        wheel_normal[idx] = normal;
        c.compression_velocity = closing_speed(v_rel, normal, up) + ws.rut.speed;
        ws.closing = c.compression_velocity;
        if (soft) {
            const double upright = normal.dot(up);
            c.touch = on_thing ? thing.touch
                               : vehicle::TireTouch{(ws.compression - ws.shock) * upright, c.compression_velocity * upright, upright};
        }
        c.ground_vx = v_rel.dot(fwd);
        c.ground_vy = v_rel.dot(wheel_side[idx]);
        c.falls_right = footing[idx].uphill.dot(wheel_side[idx]);  // that axis points left
        c.ground = footing[idx].ground.grip;
    }

    ground_relative_speed_ = contact_count > 0 ? relative_speed_sum / contact_count : forward_speed_;
    settle(delta);
    sim_.step(delta, input_, ground_relative_speed_, contacts, on_moving_ground);

    for (int i = 0; i < vehicle::kWheelCount; ++i) {
        const auto idx = static_cast<std::size_t>(i);
        WheelState& ws = wheels_[idx];
        const vehicle::WheelOutput& out = sim_.wheels()[idx];
        ws.spin_angle = std::fmod(ws.spin_angle - out.omega * delta, 2.0 * 3.14159265358979323846);
        ws.shock = out.shock;
        if (out.other_force > 0.0) {
            lean_on_things(self, xf, up, i, beside[idx], out.other_force, delta);
        }
        if (!ws.in_contact) {
            continue;
        }
        const Vector3 side = wheel_side[idx] * static_cast<real_t>(out.fy);
        const Vector3 along = wheel_fwd[idx] * static_cast<real_t>(out.fx);
        const Vector3 arm = ws.contact_point - xf.origin;
        // Whatever stands on a slope is pushed down it, however small the slope: a
        // groove leads a tire along, and its side has to be climbed.
        const Vector3 downhill = footing[idx].uphill * static_cast<real_t>(-out.ground_load * wheels_[idx].rut.load);
        // Ground pushes square to itself, however the car leans over it. The strut
        // only takes the part along itself; the links hold the rest.
        // A soft tire's force is square to the ground already.
        const Vector3 push = soft ? wheel_normal[idx] : wheel_normal[idx] / std::max(wheel_normal[idx].dot(up), kLeastUpright);
        apply_force(push * static_cast<real_t>(out.suspension_force) + along + downhill, arm);
        press_ruts(i, footing[idx], over_ground[idx], delta);
        apply_force(side, arm + up * static_cast<real_t>(out.side_force_height));
        const Vector3 force = push * static_cast<real_t>(out.ground_load) + along + side;
        // Newton's third law for dynamic ground (other cars, the trailer).
        if (RigidBody3D* other = Object::cast_to<RigidBody3D>(ground[idx])) {
            other->apply_force(-force, ws.contact_point - other->get_global_position());
        }
        if (standing_on[idx].car != nullptr) {
            press_top(xf, up, i, standing_on[idx], out.ground_load, delta);
        }
    }

    apply_torque(body_forward * static_cast<real_t>(sim_.telemetry().shaft_twist));

    const double speed = velocity.length();
    if (speed > 0.1) {
        apply_central_force(-velocity / static_cast<real_t>(speed) * static_cast<real_t>(sim_.drag_force(speed)));
    }

    if (crumple_zones_) {
        press_crumple_zones(space, self, xf, delta);
    }
    if (damage_enabled_) {
        gather_impacts(self, xf);
        report_crashes(delta);
        if (damage_.alive()) {
            damage_.step(delta, input_.throttle);
            update_damage_effects();
        }
    }

    sim_time_usec_ += static_cast<int64_t>(Time::get_singleton()->get_ticks_usec()) - start;
}

void DHVehicle::set_driver_input(double throttle, double brake, double steer, bool handbrake) {
    input_.throttle = throttle;
    input_.brake = brake;
    input_.steer = steer;
    input_.handbrake = handbrake;
    // A settled body sleeps; pedal input must wake it or the car ignores its
    // driver (brake counts too: held at a standstill it engages reverse).
    if ((throttle > 0.01 || brake > 0.01) && is_sleeping()) {
        set_sleeping(false);
    }
}

void DHVehicle::set_gear_request(int gear) {
    input_.gear = gear >= -1 && gear <= static_cast<int>(params_.gearbox.forward_ratios.size()) ? gear : vehicle::kAutomatic;
}

PackedFloat32Array DHVehicle::get_driver_input() const {
    PackedFloat32Array values;
    values.push_back(static_cast<float>(input_.throttle));
    values.push_back(static_cast<float>(input_.brake));
    values.push_back(static_cast<float>(input_.steer));
    values.push_back(input_.handbrake ? 1.0f : 0.0f);
    return values;
}

void DHVehicle::reset_dynamics() {
    sim_.reset();
    input_ = {};
    for (WheelState& ws : wheels_) {
        ws.shock = 0.0;
    }
}

bool DHVehicle::is_wheel_in_contact(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), false);
    return wheels_[static_cast<std::size_t>(wheel)].in_contact;
}

bool DHVehicle::is_spring_broken(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), false);
    return sim_.modifiers().broken[static_cast<std::size_t>(wheel)];
}

double DHVehicle::get_body_twist() const {
    return sim_.body_twist();
}

double DHVehicle::get_wheel_load(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0.0);
    return sim_.wheels()[static_cast<std::size_t>(wheel)].ground_load;
}

Vector2 DHVehicle::get_wheel_slip(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), Vector2());
    const vehicle::WheelOutput& w = sim_.wheels()[static_cast<std::size_t>(wheel)];
    return Vector2(static_cast<real_t>(w.slip_ratio), static_cast<real_t>(w.slip_angle));
}

double DHVehicle::get_wheel_slide(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0.0);
    return wheels_[static_cast<std::size_t>(wheel)].in_contact ? sim_.wheels()[static_cast<std::size_t>(wheel)].slide : 0.0;
}

double DHVehicle::get_wheel_bump(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0.0);
    return wheels_[static_cast<std::size_t>(wheel)].closing;
}

int DHVehicle::get_wheel_surface(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0);
    return wheels_[static_cast<std::size_t>(wheel)].surface;
}

Vector3 DHVehicle::get_wheel_contact_point(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), Vector3());
    return wheels_[static_cast<std::size_t>(wheel)].contact_point;
}

int64_t DHVehicle::get_wheel_collider_id(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), 0);
    return wheels_[static_cast<std::size_t>(wheel)].collider_id;
}

Transform3D DHVehicle::get_wheel_transform(int wheel) const {
    ERR_FAIL_COND_V(!valid_wheel(wheel), Transform3D());
    const auto idx = static_cast<std::size_t>(wheel);
    const WheelState& ws = wheels_[idx];
    const double compression = is_soft() ? ws.shock : ws.in_contact ? std::min(ws.compression, params_.suspension.rest_length) : 0.0;
    Vector3 origin = mount_local(wheel);
    origin.y -= static_cast<real_t>(params_.suspension.rest_length - compression);
    Basis basis = axle_tilt(wheel) * Basis(Vector3(0, 1, 0), static_cast<real_t>(-sim_.wheels()[idx].steer_angle)) *
                  Basis(Vector3(1, 0, 0), static_cast<real_t>(ws.spin_angle));
    return Transform3D(basis, origin);
}

int64_t DHVehicle::consume_sim_time_usec() {
    const int64_t t = sim_time_usec_;
    sim_time_usec_ = 0;
    return t;
}

void DHVehicle::rebuild_sim() {
    sim_ = vehicle::VehicleSim(params_);
    if (wheel_shape_.is_valid()) {
        wheel_shape_->set_radius(static_cast<real_t>(params_.wheel_radius));
        wheel_shape_->set_height(static_cast<real_t>(tread_width_));
    }
    if (is_inside_tree() && !Engine::get_singleton()->is_editor_hint()) {
        join_soft_trucks(is_soft());
    }
}

void DHVehicle::set_tires(int tires) {
    ERR_FAIL_INDEX_MSG(tires, static_cast<int>(vehicle::Tires::Count), "unknown tires");
    tires_ = static_cast<vehicle::Tires>(tires);
}

double DHVehicle::surface_friction(int surface, int tires, double speed, double water) {
    vehicle::SurfaceGrip grip = vehicle::surface_grip(surface, static_cast<vehicle::Tires>(tires));
    grip.water = std::max(water, 0.0);
    return grip.mu * vehicle::water_grip(grip, speed);
}

void DHVehicle::set_tire_model(int model) {
    ERR_FAIL_COND(model < 0 || model > static_cast<int>(vehicle::TireModel::Measured));
    params_.tire.model = static_cast<vehicle::TireModel>(model);
    rebuild_sim();
}

void DHVehicle::set_powered(bool powered) {
    params_.powered = powered;
    rebuild_sim();
}

void DHVehicle::set_gear_ratios(const PackedFloat32Array& ratios) {
    ERR_FAIL_COND_MSG(ratios.is_empty() || ratios.size() > 8, "a gearbox has 1 to 8 forward gears");
    std::vector<double> gears;
    for (int64_t i = 0; i < ratios.size(); ++i) {
        const double ratio = ratios[i];
        ERR_FAIL_COND_MSG(!std::isfinite(ratio) || ratio < 0.2 || ratio > 20.0 || (i > 0 && ratio >= gears.back()),
                          "gear ratios must fall from first to top, 20 to 0.2");
        gears.push_back(ratio);
    }
    params_.gearbox.forward_ratios = gears;
    rebuild_sim();
}

PackedFloat32Array DHVehicle::get_gear_ratios() const {
    PackedFloat32Array ratios;
    for (const double ratio : params_.gearbox.forward_ratios) {
        ratios.push_back(static_cast<float>(ratio));
    }
    return ratios;
}

void DHVehicle::set_engine(double idle_rpm, double redline_rpm, const PackedFloat32Array& torques) {
    ERR_FAIL_COND_MSG(!std::isfinite(idle_rpm) || !std::isfinite(redline_rpm) || idle_rpm < 200.0 || redline_rpm > 20000.0 ||
                          redline_rpm < 2.0 * idle_rpm,
                      "an engine idles at 200 rpm or more, and redlines at twice that or more, up to 20000");
    ERR_FAIL_COND_MSG(torques.size() != vehicle::kCurvePoints, "a torque curve has 6 points");
    std::vector<double> curve;
    for (int64_t i = 0; i < torques.size(); ++i) {
        ERR_FAIL_COND_MSG(!std::isfinite(torques[i]) || torques[i] < 0.0 || torques[i] > 100000.0, "torque out of range");
        curve.push_back(torques[i]);
    }
    vehicle::set_engine(params_.engine, idle_rpm, redline_rpm, curve);
    vehicle::match_shift_points(params_.gearbox, redline_rpm);
    rebuild_sim();
}

void DHVehicle::set_solid_axles(bool solid) {
    params_.solid_axles = solid;
    rebuild_sim();
}

void DHVehicle::set_front_locked(bool locked) {
    params_.front_locked = locked;
    rebuild_sim();
}

void DHVehicle::set_locked_differential(bool locked) {
    params_.differential = locked ? vehicle::Differential::Locked : vehicle::Differential::Open;
    rebuild_sim();
}

void DHVehicle::set_limited_slip(bool limited) {
    params_.differential = limited ? vehicle::Differential::LimitedSlip : vehicle::Differential::Open;
    rebuild_sim();
}

bool DHVehicle::get_limited_slip() const {
    return params_.differential == vehicle::Differential::LimitedSlip;
}

double DHVehicle::get_brake_heat(int axle) const {
    ERR_FAIL_INDEX_V(axle, 2, 0.0);
    return sim_.telemetry().brake_heat[static_cast<std::size_t>(axle)];
}

bool DHVehicle::get_locked_differential() const {
    return params_.differential == vehicle::Differential::Locked;
}

void DHVehicle::set_wheel_collision_mask(uint32_t mask) {
    wheel_collision_mask_ = mask;
    wheel_query_->set_collision_mask(mask);
}

// Simple tunables: each maps onto a VehicleParams field (with optional unit
// conversion) and rebuilds the sim. Values must be finite and in range.
#define DH_PARAM_IMPL(name, field, lo, hi, to_internal, from_internal)                      \
    void DHVehicle::set_##name(double value) {                                              \
        ERR_FAIL_COND_MSG(!std::isfinite(value) || value < (lo) || value > (hi),            \
                          "DHVehicle." #name " out of range [" #lo ", " #hi "].");          \
        field = (to_internal);                                                              \
        rebuild_sim();                                                                      \
    }                                                                                       \
    double DHVehicle::get_##name() const { return (from_internal); }

#define DH_PLAIN(name, field, lo, hi) DH_PARAM_IMPL(name, field, lo, hi, value, field)
#define DH_DEGREES(name, field, lo, hi) DH_PARAM_IMPL(name, field, lo, hi, value * kDegToRad, field / kDegToRad)

DH_PLAIN(wheelbase, params_.wheelbase, 1.0, 6.0)
DH_PLAIN(track_width, params_.track_width, 0.8, 3.0)
DH_PLAIN(wheel_radius, params_.wheel_radius, 0.15, 1.0)
DH_PLAIN(wheel_inertia, params_.wheel_inertia, 0.05, 10000.0)
DH_PLAIN(mount_height, mount_height_, -2.0, 2.0)
DH_PLAIN(axle_offset, axle_offset_, -2.0, 2.0)
DH_PLAIN(rest_length, params_.suspension.rest_length, 0.05, 1.5)
DH_PLAIN(travel, params_.suspension.travel, 0.02, 1.0)
DH_PLAIN(spring_rate, params_.suspension.spring_rate, 1000.0, 5000000.0)
DH_PLAIN(bump_damping, params_.suspension.bump_damping, 0.0, 1000000.0)
DH_PLAIN(rebound_damping, params_.suspension.rebound_damping, 0.0, 1000000.0)
DH_PLAIN(final_drive, params_.gearbox.final_drive, 0.5, 20.0)
DH_PLAIN(reverse_ratio, params_.gearbox.reverse_ratio, 0.2, 20.0)
DH_PLAIN(front_weight, params_.front_weight, 0.1, 0.9)
DH_PLAIN(front_give, params_.front_give, 0.0, 0.2)
DH_PLAIN(front_drive, params_.front_drive, 0.0, 1.0)
DH_PLAIN(front_anti_roll, params_.front_anti_roll, 0.0, 5000000.0)
DH_PLAIN(rear_anti_roll, params_.rear_anti_roll, 0.0, 5000000.0)
DH_PLAIN(grip_scale, params_.grip_scale, 0.05, 5.0)
DH_PLAIN(peak_slip_ratio, params_.tire.peak_slip_ratio, 0.01, 1.0)
DH_DEGREES(peak_slip_angle_deg, params_.tire.peak_slip_angle, 1.0, 45.0)
DH_PLAIN(sliding_grip, params_.tire.sliding_grip, 0.1, 1.0)
DH_PLAIN(engine_torque_scale, params_.engine.torque_scale, 0.0, 50.0)
DH_PLAIN(converter_multiplier, params_.engine.converter_multiplier, 1.0, 4.0)
DH_PLAIN(engine_brake_torque, params_.engine.engine_brake_torque, 0.0, 500.0)
DH_PLAIN(wheelspin_limit, params_.wheelspin_limit, 0.0, 10.0)
DH_PLAIN(brake_torque_front, params_.max_brake_torque_front, 0.0, 200000.0)
DH_PLAIN(brake_torque_rear, params_.max_brake_torque_rear, 0.0, 200000.0)
DH_PLAIN(handbrake_torque, params_.handbrake_torque, 0.0, 200000.0)
DH_DEGREES(max_steer_deg, params_.steering.max_angle, 1.0, 60.0)
DH_PLAIN(drag_area, params_.drag_area, 0.0, 10.0)
DH_PLAIN(front_roll_center, params_.front_roll_center, 0.0, 1.0)
DH_PLAIN(rear_roll_center, params_.rear_roll_center, 0.0, 1.0)
DH_PLAIN(front_roll_steer, params_.front_roll_steer, -1.0, 1.0)
DH_PLAIN(rear_roll_steer, params_.rear_roll_steer, -1.0, 1.0)
DH_PLAIN(cornering_stiffness, params_.tire.cornering_stiffness, 1.0, 60.0)
DH_PLAIN(relaxation_length, params_.relaxation_length, 0.0, 3.0)
DH_PLAIN(nominal_load, params_.tire.nominal_load, 500.0, 100000.0)
DH_PLAIN(tread_width, tread_width_, 0.05, 1.6)
DH_PLAIN(tire_rate, params_.tire_spring.rate, 0.0, 5000000.0)
DH_PLAIN(tire_damping, params_.tire_spring.damping, 0.0, 100000.0)
DH_PLAIN(gas_rise, params_.suspension.gas_rise, 0.0, 10.0)
DH_PLAIN(bump_stop_rate, params_.suspension.bump_stop_rate, 1000.0, 5000000.0)
DH_DEGREES(rear_steer_deg, params_.rear_steering.max_angle, 0.0, 45.0)

#undef DH_PLAIN
#undef DH_DEGREES
#undef DH_PARAM_IMPL

void DHVehicle::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_driver_input", "throttle", "brake", "steer", "handbrake"),
                         &DHVehicle::set_driver_input);
    ClassDB::bind_method(D_METHOD("set_rear_steer", "steer", "automatic"), &DHVehicle::set_rear_steer);
    ClassDB::bind_method(D_METHOD("get_rear_steer"), &DHVehicle::get_rear_steer);
    ClassDB::bind_method(D_METHOD("get_auto_rear_steer"), &DHVehicle::get_auto_rear_steer);
    ClassDB::bind_method(D_METHOD("get_rear_steer_angle"), &DHVehicle::get_rear_steer_angle);
    ClassDB::bind_method(D_METHOD("get_wheel_squash", "wheel"), &DHVehicle::get_wheel_squash);
    ClassDB::bind_method(D_METHOD("get_shock", "wheel"), &DHVehicle::get_shock);
    ClassDB::bind_method(D_METHOD("set_top", "heights", "caged"), &DHVehicle::set_top);
    ClassDB::bind_method(D_METHOD("has_top"), &DHVehicle::has_top);
    ClassDB::bind_static_method("DHVehicle", D_METHOD("top_of", "heights", "vertices", "indices", "to_car", "size"), &DHVehicle::top_of);
    ClassDB::bind_method(D_METHOD("flatten", "current", "to_car", "from", "to"), &DHVehicle::flatten);
    ClassDB::bind_static_method("DHVehicle", D_METHOD("top_place", "column", "size"), &DHVehicle::top_place);
    ClassDB::bind_integer_constant(get_class_static(), StringName(), "TOP_ACROSS", damage::kTopAcross);
    ClassDB::bind_integer_constant(get_class_static(), StringName(), "TOP_ALONG", damage::kTopAlong);
    ClassDB::bind_method(D_METHOD("get_top_crush"), &DHVehicle::get_top_crush);
    ClassDB::bind_method(D_METHOD("get_roof_drop"), &DHVehicle::get_roof_drop);
    ClassDB::bind_method(D_METHOD("get_top_state"), &DHVehicle::get_top_state);
    ClassDB::bind_method(D_METHOD("set_top_state", "bytes"), &DHVehicle::set_top_state);
    ClassDB::bind_method(D_METHOD("reset_dynamics"), &DHVehicle::reset_dynamics);
    ClassDB::bind_method(D_METHOD("get_forward_speed"), &DHVehicle::get_forward_speed);
    ClassDB::bind_method(D_METHOD("get_ground_relative_speed"), &DHVehicle::get_ground_relative_speed);
    ClassDB::bind_method(D_METHOD("get_wheel_collider_id", "wheel"), &DHVehicle::get_wheel_collider_id);
    ClassDB::bind_method(D_METHOD("get_engine_rpm"), &DHVehicle::get_engine_rpm);
    ClassDB::bind_method(D_METHOD("get_gear"), &DHVehicle::get_gear);
    ClassDB::bind_method(D_METHOD("is_wheel_in_contact", "wheel"), &DHVehicle::is_wheel_in_contact);
    ClassDB::bind_method(D_METHOD("is_spring_broken", "wheel"), &DHVehicle::is_spring_broken);
    ClassDB::bind_method(D_METHOD("get_body_twist"), &DHVehicle::get_body_twist);
    ClassDB::bind_method(D_METHOD("get_wheel_load", "wheel"), &DHVehicle::get_wheel_load);
    ClassDB::bind_method(D_METHOD("get_wheel_slip", "wheel"), &DHVehicle::get_wheel_slip);
    ClassDB::bind_method(D_METHOD("get_wheel_slide", "wheel"), &DHVehicle::get_wheel_slide);
    ClassDB::bind_method(D_METHOD("get_wheel_bump", "wheel"), &DHVehicle::get_wheel_bump);
    ClassDB::bind_method(D_METHOD("get_wheel_surface", "wheel"), &DHVehicle::get_wheel_surface);
    ClassDB::bind_method(D_METHOD("get_wheel_contact_point", "wheel"), &DHVehicle::get_wheel_contact_point);
    ClassDB::bind_method(D_METHOD("get_wheel_transform", "wheel"), &DHVehicle::get_wheel_transform);
    ClassDB::bind_static_method("DHVehicle", D_METHOD("consume_sim_time_usec"), &DHVehicle::consume_sim_time_usec);

#define DH_BIND(name)                                                                   \
    ClassDB::bind_method(D_METHOD("set_" #name, "value"), &DHVehicle::set_##name);      \
    ClassDB::bind_method(D_METHOD("get_" #name), &DHVehicle::get_##name);               \
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, #name), "set_" #name, "get_" #name);

    ADD_GROUP("Geometry", "");
    DH_BIND(wheelbase)
    DH_BIND(track_width)
    DH_BIND(wheel_radius)
    DH_BIND(wheel_inertia)
    DH_BIND(mount_height)
    DH_BIND(axle_offset)
    ADD_GROUP("Suspension", "");
    DH_BIND(rest_length)
    DH_BIND(travel)
    DH_BIND(spring_rate)
    DH_BIND(bump_damping)
    DH_BIND(rebound_damping)
    DH_BIND(front_weight)
    DH_BIND(final_drive)
    DH_BIND(reverse_ratio)
    DH_BIND(front_give)
    DH_BIND(front_drive)
    DH_BIND(front_anti_roll)
    DH_BIND(rear_anti_roll)
    DH_BIND(front_roll_center)
    DH_BIND(rear_roll_center)
    DH_BIND(front_roll_steer)
    DH_BIND(rear_roll_steer)
    ADD_GROUP("Tires", "");
    DH_BIND(grip_scale)
    DH_BIND(peak_slip_ratio)
    DH_BIND(peak_slip_angle_deg)
    DH_BIND(sliding_grip)
    DH_BIND(cornering_stiffness)
    DH_BIND(relaxation_length)
    DH_BIND(nominal_load)
    ADD_GROUP("Soft Tires", "");
    DH_BIND(tread_width)
    DH_BIND(tire_rate)
    DH_BIND(tire_damping)
    DH_BIND(gas_rise)
    DH_BIND(bump_stop_rate)
    DH_BIND(rear_steer_deg)
    ClassDB::bind_method(D_METHOD("set_solid_axles", "solid"), &DHVehicle::set_solid_axles);
    ClassDB::bind_method(D_METHOD("get_solid_axles"), &DHVehicle::get_solid_axles);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "solid_axles"), "set_solid_axles", "get_solid_axles");
    ClassDB::bind_method(D_METHOD("set_front_locked", "locked"), &DHVehicle::set_front_locked);
    ClassDB::bind_method(D_METHOD("get_front_locked"), &DHVehicle::get_front_locked);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "front_locked"), "set_front_locked", "get_front_locked");
    ADD_GROUP("Tires", "");
    ClassDB::bind_method(D_METHOD("set_tire_model", "model"), &DHVehicle::set_tire_model);
    ClassDB::bind_method(D_METHOD("get_tire_model"), &DHVehicle::get_tire_model);
    ADD_PROPERTY(PropertyInfo(Variant::INT, "tire_model", PROPERTY_HINT_ENUM, "Simple,Measured"),
                 "set_tire_model", "get_tire_model");
    ClassDB::bind_method(D_METHOD("set_tires", "tires"), &DHVehicle::set_tires);
    ClassDB::bind_method(D_METHOD("get_tires"), &DHVehicle::get_tires);
    ADD_PROPERTY(PropertyInfo(Variant::INT, "tires", PROPERTY_HINT_ENUM, "All-terrain,Dirt,Mud,Slicks,Rain,Snow"),
                 "set_tires", "get_tires");
    ClassDB::bind_static_method("DHVehicle", D_METHOD("surface_friction", "surface", "tires", "speed", "water"),
                                &DHVehicle::surface_friction, DEFVAL(0.0), DEFVAL(0.0));
    ADD_GROUP("Drivetrain", "");
    DH_BIND(engine_torque_scale)
    DH_BIND(converter_multiplier)
    DH_BIND(engine_brake_torque)
    DH_BIND(wheelspin_limit)
    DH_BIND(brake_torque_front)
    DH_BIND(brake_torque_rear)
    DH_BIND(handbrake_torque)
    DH_BIND(max_steer_deg)
    DH_BIND(drag_area)
#undef DH_BIND
    ClassDB::bind_method(D_METHOD("set_powered", "powered"), &DHVehicle::set_powered);
    ClassDB::bind_method(D_METHOD("get_powered"), &DHVehicle::get_powered);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "powered"), "set_powered", "get_powered");
    ClassDB::bind_method(D_METHOD("set_gear_ratios", "ratios"), &DHVehicle::set_gear_ratios);
    ClassDB::bind_method(D_METHOD("get_gear_ratios"), &DHVehicle::get_gear_ratios);
    ADD_PROPERTY(PropertyInfo(Variant::PACKED_FLOAT32_ARRAY, "gear_ratios"), "set_gear_ratios", "get_gear_ratios");
    ClassDB::bind_method(D_METHOD("set_engine", "idle_rpm", "redline_rpm", "torques"), &DHVehicle::set_engine);
    ClassDB::bind_method(D_METHOD("get_idle_rpm"), &DHVehicle::get_idle_rpm);
    ClassDB::bind_method(D_METHOD("get_redline_rpm"), &DHVehicle::get_redline_rpm);
    ClassDB::bind_method(D_METHOD("get_upshift_rpm"), &DHVehicle::get_upshift_rpm);
    ClassDB::bind_method(D_METHOD("set_locked_differential", "locked"), &DHVehicle::set_locked_differential);
    ClassDB::bind_method(D_METHOD("get_locked_differential"), &DHVehicle::get_locked_differential);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "locked_differential"), "set_locked_differential",
                 "get_locked_differential");
    ClassDB::bind_method(D_METHOD("set_limited_slip", "limited"), &DHVehicle::set_limited_slip);
    ClassDB::bind_method(D_METHOD("get_limited_slip"), &DHVehicle::get_limited_slip);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "limited_slip", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_EDITOR), "set_limited_slip",
                 "get_limited_slip");
    ClassDB::bind_method(D_METHOD("get_brake_heat", "axle"), &DHVehicle::get_brake_heat);
    ADD_GROUP("Wheel Rays", "");
    ClassDB::bind_method(D_METHOD("set_wheel_collision_mask", "mask"), &DHVehicle::set_wheel_collision_mask);
    ClassDB::bind_method(D_METHOD("get_wheel_collision_mask"), &DHVehicle::get_wheel_collision_mask);
    ADD_PROPERTY(PropertyInfo(Variant::INT, "wheel_collision_mask", PROPERTY_HINT_LAYERS_3D_PHYSICS),
                 "set_wheel_collision_mask", "get_wheel_collision_mask");

    ClassDB::bind_method(D_METHOD("get_driver_input"), &DHVehicle::get_driver_input);
    ClassDB::bind_method(D_METHOD("set_gear_request", "gear"), &DHVehicle::set_gear_request);
    ClassDB::bind_method(D_METHOD("set_driving_help", "on"), &DHVehicle::set_driving_help);
    ClassDB::bind_method(D_METHOD("get_driving_help"), &DHVehicle::get_driving_help);
    ClassDB::bind_method(D_METHOD("get_gear_request"), &DHVehicle::get_gear_request);
    ClassDB::bind_method(D_METHOD("can_engage", "gear"), &DHVehicle::can_engage);
    ClassDB::bind_integer_constant(get_class_static(), StringName(), "GEAR_AUTOMATIC", vehicle::kAutomatic);
    ClassDB::bind_method(D_METHOD("set_damage_enabled", "enabled"), &DHVehicle::set_damage_enabled);
    ClassDB::bind_method(D_METHOD("get_damage_enabled"), &DHVehicle::get_damage_enabled);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "damage_enabled"), "set_damage_enabled", "get_damage_enabled");
    ClassDB::bind_method(D_METHOD("get_zone_health", "zone"), &DHVehicle::get_zone_health);
    ClassDB::bind_method(D_METHOD("is_alive"), &DHVehicle::is_alive);
    ClassDB::bind_method(D_METHOD("apply_impact", "local_point", "impulse"), &DHVehicle::apply_impact);
    ClassDB::bind_method(D_METHOD("reset_damage"), &DHVehicle::reset_damage);
    ClassDB::bind_method(D_METHOD("get_damage_state"), &DHVehicle::get_damage_state);
    ClassDB::bind_method(D_METHOD("set_damage_state", "bytes"), &DHVehicle::set_damage_state);
    ClassDB::bind_method(D_METHOD("set_crumple_zones", "enabled"), &DHVehicle::set_crumple_zones);
    ClassDB::bind_method(D_METHOD("get_crumple_zones"), &DHVehicle::get_crumple_zones);
    ADD_PROPERTY(PropertyInfo(Variant::BOOL, "crumple_zones"), "set_crumple_zones", "get_crumple_zones");
    ClassDB::bind_method(D_METHOD("set_body_strength", "strength"), &DHVehicle::set_body_strength);
    ClassDB::bind_method(D_METHOD("get_body_strength"), &DHVehicle::get_body_strength);
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "body_strength"), "set_body_strength", "get_body_strength");
    ClassDB::bind_method(D_METHOD("set_body_size", "size"), &DHVehicle::set_body_size);
    ClassDB::bind_method(D_METHOD("get_body_size"), &DHVehicle::get_body_size);
    ADD_PROPERTY(PropertyInfo(Variant::VECTOR2, "body_size"), "set_body_size", "get_body_size");
    ClassDB::bind_method(D_METHOD("get_crushed_share", "face"), &DHVehicle::get_crushed_share);
    ClassDB::bind_method(D_METHOD("get_dent", "face", "along"), &DHVehicle::get_dent);
    ADD_SIGNAL(MethodInfo("impacted", PropertyInfo(Variant::VECTOR3, "local_point"),
                          PropertyInfo(Variant::VECTOR3, "local_normal"), PropertyInfo(Variant::FLOAT, "impulse"),
                          PropertyInfo(Variant::FLOAT, "damage")));
    ADD_SIGNAL(MethodInfo("destroyed"));
    // Something drove over it: where, m^3 pressed flat, health lost.
    ADD_SIGNAL(MethodInfo("flattened", PropertyInfo(Variant::VECTOR3, "local_point"), PropertyInfo(Variant::FLOAT, "volume"),
                          PropertyInfo(Variant::FLOAT, "damage")));
}

}  // namespace dh
