// SPDX-License-Identifier: GPL-3.0-or-later
// DHVehicle's crumple zones: finds what presses into the metal round the
// car's rigid core and pushes back with dh::damage::Crumple's force.
//
// Walls, the truck and the trailer are found with short rays out through the
// crushable metal, close enough together that a post can't slip between them. Other cars are checked against their own dented outlines,
// so two crushed noses meet where the metal really is.
#include "vehicle_body.hpp"

#include <algorithm>
#include <cmath>

#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/physics_server3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>

using namespace godot;

namespace dh {
namespace {

constexpr double kInsideCore = 0.1;        // m; rays start this far inside the rigid core
constexpr real_t kRowHeights[] = {-0.24f, 0.12f};  // m, car space: bumper and beltline
constexpr int kRaysAcross = 3;             // per strip and row
constexpr real_t kOutlineHalfHeight = 0.36f;
constexpr double kMinFacing = 0.3;         // strips only push on what they roughly face
constexpr real_t kGroundNormal = 0.5f;     // flatter than this is ground: it scuffs, it doesn't fold metal
constexpr double kFriction = 0.4;          // bent steel on steel, paint or concrete
constexpr double kFrictionSpeed = 2.0;     // m/s of sliding at which friction is full
constexpr double kPartingSpeed = 0.4;      // m/s; the most one tick of folding may part two bodies
constexpr double kNearCars = 6.5;          // m between centres at which outlines can touch
constexpr double kBounce = 0.12;           // share of the closing speed a crash gives back
constexpr double kShoveForce = 10e3;       // N; leaning on something isn't a crash
// Torn metal catches: two deep dents that have met drag on each other as they
// part. It only resists, so cars always come free (15 kN is an estimate).
constexpr double kHookForce = 15e3;        // N, with whole faces caught
constexpr double kHookSpeed = 1.0;         // m/s of parting at which it pulls that hard
constexpr double kHookDent = 0.25;         // m; both dents must be this deep
constexpr double kHookReach = 0.15;        // m apart by which they've let go
constexpr double kReportCrash = 800.0;     // N*s; below this a touch isn't reported
constexpr double kReportExtra = 1500.0;    // N*s beyond what was reported at first touch
constexpr int kCrashWindowTicks = 24;
constexpr int kCrashGapTicks = 4;

double inverse_mass_at(PhysicsDirectBodyState3D* state, const Vector3& arm, const Vector3& normal) {
    if (state == nullptr) {
        return 0.0;
    }
    const Vector3 from_com = arm - (state->get_center_of_mass());
    const Vector3 turn = from_com.cross(normal);
    return state->get_inverse_mass() + turn.dot(state->get_inverse_inertia_tensor().xform(turn));
}

}  // namespace

std::vector<DHVehicle*> DHVehicle::crumple_cars_;

void DHVehicle::set_crumple_zones(bool enabled) {
    crumple_zones_ = enabled;
}

void DHVehicle::set_body_strength(double strength) {
    ERR_FAIL_COND(!std::isfinite(strength) || strength < 0.1 || strength > 10.0);
    body_strength_ = strength;
    remake_body();
}

void DHVehicle::set_body_size(const Vector2& size) {
    ERR_FAIL_COND(!size.is_finite() || size.x < 0.8f || size.x > 5.0f || size.y < 1.6f || size.y > 20.0f);
    body_size_ = size;
    remake_body();
}

// Whole metal of the car's own size and strength.
void DHVehicle::remake_body() {
    const double strength = body_strength_;
    damage::CrumpleParams metal;
    damage::DamageParams hurt;
    const double longer = body_size_.y / 5.4f;
    const double wider = body_size_.x / 2.0f;
    metal.half_length *= longer;
    metal.half_width *= wider;
    hurt.half_length *= longer;
    hurt.half_width *= wider;
    hurt.wheel_x = params_.track_width * 0.5;
    hurt.wheel_z = params_.wheelbase * 0.5;
    hurt.damage_per_impulse /= strength;
    damage_ = damage::DamageModel(hurt);
    for (damage::CrumpleLaw* law : {&metal.front, &metal.rear, &metal.side}) {
        law->yield_force *= strength;
        law->stiffness *= strength;
    }
    crumple_ = damage::Crumple(metal);
}

double DHVehicle::get_crushed_share(int face) const {
    ERR_FAIL_INDEX_V(face, damage::kFaceCount, 0.0);
    return crumple_.crushed_share(face);
}

double DHVehicle::get_dent(int face, double along) const {
    ERR_FAIL_INDEX_V(face, damage::kFaceCount, 0.0);
    return crumple_.dent_at(face, along);
}

void DHVehicle::join_crumple_cars(bool joined) {
    auto it = std::find(crumple_cars_.begin(), crumple_cars_.end(), this);
    if (joined && it == crumple_cars_.end()) {
        crumple_cars_.push_back(this);
    } else if (!joined && it != crumple_cars_.end()) {
        crumple_cars_.erase(it);
    }
}

void DHVehicle::press_crumple_zones(PhysicsDirectSpaceState3D* space, PhysicsDirectBodyState3D* self,
                                    const Transform3D& xf, double delta) {
    press_on_cars(self, xf, delta);
    press_on_world(space, self, xf, delta);
}

void DHVehicle::push_apart(const std::vector<CrumplePush>& pushes, double share, double delta) {
    double total = 0.0;
    double closing = 0.0;
    Vector3 point;
    Vector3 normal;
    for (const CrumplePush& push : pushes) {
        total += push.force;
        closing += push.closing * push.force;
        point += push.point * static_cast<real_t>(push.force);
        normal += push.normal * static_cast<real_t>(push.force);
    }
    if (!(total > 0.0)) {
        return;
    }
    closing /= total;
    point *= static_cast<real_t>(1.0 / total);
    normal.normalize();
    // At racing speed a tick is a tenth of the whole crash; without this the
    // last one overshoots and throws the cars back.
    const CrumplePush& first = pushes.front();
    double inverse_mass = inverse_mass_at(first.self, point - first.self->get_transform().origin, normal);
    if (first.other != nullptr) {
        inverse_mass += inverse_mass_at(first.other, point - first.other->get_transform().origin, normal);
    }
    const double needed = share * (std::max(0.0, closing) + kPartingSpeed) / (std::max(inverse_mass, 1e-9) * delta);
    const double ease = std::min(1.0, needed / total);
    for (CrumplePush push : pushes) {
        push.force *= ease;
        apply_push(push, delta);
    }
}

void DHVehicle::apply_push(const CrumplePush& push, double delta) {
    // `push.normal` points out of the other body, into this one.
    PhysicsDirectBodyState3D* self = push.self;
    const Vector3 arm = push.point - self->get_transform().origin;
    Vector3 slide = self->get_velocity_at_local_position(arm);
    Vector3 other_arm;
    if (push.other != nullptr) {
        other_arm = push.point - push.other->get_transform().origin;
        slide -= push.other->get_velocity_at_local_position(other_arm);
    }
    slide -= push.normal * slide.dot(push.normal);
    const double sliding = slide.length();
    Vector3 force = push.normal * static_cast<real_t>(push.force);
    if (sliding > 1e-3) {
        force -= slide * static_cast<real_t>(kFriction * push.force * std::min(1.0, sliding / kFrictionSpeed) / sliding);
    }
    apply_force(force, arm);
    if (push.other_body != nullptr) {
        push.other_body->apply_force(-force, other_arm);
        // A knocked car takes a moment to settle on its tires.
        const auto knock = [&](DHVehicle* car, PhysicsDirectBodyState3D* state, const Vector3& at, const Vector3& by) {
            car->shake(state->get_transform().basis.xform_inv(at),
                       static_cast<double>(by.length()) * delta * static_cast<double>(state->get_inverse_mass()));
        };
        knock(this, self, arm, force);
        if (push.other_car != nullptr && push.other_car->crumple_zones_) {
            knock(push.other_car, push.other, other_arm, -force);
        }
    }
    const double inverse_mass = inverse_mass_at(self, arm, push.normal) + inverse_mass_at(push.other, other_arm, push.normal);
    note_crash(push.other_id, push.point, push.normal, push.force, push.closing, inverse_mass, delta);
    if (push.other_car != nullptr) {
        push.other_car->note_crash(static_cast<int64_t>(get_instance_id()), push.point, -push.normal, push.force,
                                   push.closing, inverse_mass, delta);
    }
}

void DHVehicle::press_on_cars(PhysicsDirectBodyState3D* self, const Transform3D& xf, double delta) {
    const Vector3 up = xf.basis.get_column(1);
    for (DHVehicle* other : crumple_cars_) {
        if (other == this || other->get_world_3d() != get_world_3d()) {
            continue;
        }
        PhysicsDirectBodyState3D* state = PhysicsServer3D::get_singleton()->body_get_direct_state(other->get_rid());
        if (state == nullptr) {
            continue;
        }
        const Transform3D other_xf = state->get_transform();
        if (other_xf.origin.distance_squared_to(xf.origin) > kNearCars * kNearCars) {
            continue;
        }
        const Transform3D to_other = other_xf.affine_inverse() * xf;
        // Each car's strips carry half the load; a car moved by the network
        // doesn't press back, so then these carry it all.
        pushes_.clear();
        const double share = other->is_freeze_enabled() ? 1.0 : 0.5;
        for (int node = 0; node < damage::kCrumpleNodes; ++node) {
            const int face = damage::Crumple::face_of(node);
            double x = 0.0, z = 0.0, nx = 0.0, nz = 0.0;
            crumple_.node_outline(node, x, z);
            damage::Crumple::face_normal(face, nx, nz);
            // From well inside this car, so it still starts outside the other
            // one's undamaged outline when both noses are crushed flat.
            const double length = face == damage::kFaceLeft || face == damage::kFaceRight ? 1.0 : 2.0;
            const Vector3 outer(static_cast<real_t>(x), 0.0f, static_cast<real_t>(z));
            const Vector3 out(static_cast<real_t>(nx), 0.0f, static_cast<real_t>(nz));
            const Vector3 from = to_other.xform(outer - out * static_cast<real_t>(length));
            const Vector3 to = to_other.xform(outer);
            const damage::OutlineHit hit = damage::enter_outline(other->crumple_, from.x, from.z, to.x, to.z);
            if (!hit.hit) {
                continue;
            }
            const Vector3 at = from.lerp(to, static_cast<real_t>(hit.fraction));
            // Overlapping in height, too: a car on another's roof isn't nose to nose.
            if (std::fabs(at.y) > 2.0f * kOutlineHalfHeight) {
                continue;
            }
            double other_nx = 0.0, other_nz = 0.0;
            damage::Crumple::face_normal(hit.face, other_nx, other_nz);
            const Vector3 normal = other_xf.basis.xform(
                Vector3(static_cast<real_t>(other_nx), 0.0f, static_cast<real_t>(other_nz))).normalized();
            const double facing = -static_cast<double>(normal.dot(xf.basis.xform(out)));
            const double overlap = (1.0 - hit.fraction) * length - crumple_.dent(node);
            if (facing < kMinFacing || overlap <= -kHookReach) {
                continue;
            }
            const Vector3 point = other_xf.xform(at) - up * (at.y * 0.5f);  // half way between their heights
            const double closing = -static_cast<double>(
                (self->get_velocity_at_local_position(point - xf.origin) -
                 state->get_velocity_at_local_position(point - other_xf.origin)).dot(normal));
            if (overlap <= 0.0) {
                if (closing < 0.0 && std::min(crumple_.dent(node), other->crumple_.dent_at(hit.face, hit.along)) > kHookDent) {
                    const Vector3 pull = normal * static_cast<real_t>(
                        kHookForce / damage::kNodesPerFace * share * std::min(1.0, -closing / kHookSpeed));
                    apply_force(-pull, point - xf.origin);
                    other->apply_force(pull, point - other_xf.origin);
                }
                continue;
            }
            // The two give way in series, near enough half each.
            const double mine = crumple_.press(node, crumple_.dent(node) + overlap * 0.5, closing);
            // From the shallower of the strip and the spot between strips, or a
            // deep neighbour would drag it in a bit further every tick.
            const int their_node = other->crumple_.nearest_node(hit.face, hit.along);
            const double their_dent = std::min(other->crumple_.dent(their_node), other->crumple_.dent_at(hit.face, hit.along));
            const double theirs = other->crumple_.press(their_node, their_dent + overlap * 0.5, closing);
            const double force = 0.5 * (mine + theirs) * facing * share;
            if (force > 0.0) {
                pushes_.push_back({self, state, other, other, static_cast<int64_t>(other->get_instance_id()), point,
                                   normal, force, closing});
            }
        }
        push_apart(pushes_, share, delta);
    }
}

void DHVehicle::press_on_world(PhysicsDirectSpaceState3D* space, PhysicsDirectBodyState3D* self, const Transform3D& xf,
                               double delta) {
    // One box first: nearly always there's nothing within the metal's reach.
    crumple_query_->set_transform(xf);
    const TypedArray<Dictionary> near_by = space->intersect_shape(crumple_query_, 8);
    bool worth_looking = false;
    for (int i = 0; i < near_by.size(); ++i) {
        const Dictionary found = near_by[i];
        const DHVehicle* car = Object::cast_to<DHVehicle>(static_cast<Object*>(found["collider"]));
        worth_looking = worth_looking || car == nullptr || !car->crumple_zones_;
    }
    if (!worth_looking) {
        return;
    }
    pushes_.clear();
    // The strips at the corners say how far apart those of a face are.
    double outer_x = 0.0, outer_z = 0.0, unused = 0.0;
    crumple_.node_outline(damage::kFaceFront * damage::kNodesPerFace, outer_x, unused);
    crumple_.node_outline(damage::kFaceLeft * damage::kNodesPerFace, unused, outer_z);
    for (int node = 0; node < damage::kCrumpleNodes; ++node) {
        const int face = damage::Crumple::face_of(node);
        double x = 0.0, z = 0.0, nx = 0.0, nz = 0.0;
        crumple_.node_outline(node, x, z);
        damage::Crumple::face_normal(face, nx, nz);
        const double length = crumple_.depth(node) + kInsideCore;
        const Vector3 out(static_cast<real_t>(nx), 0.0f, static_cast<real_t>(nz));
        double deepest = 0.0;
        Dictionary touched;
        // Rays at the strip and a third of the way to its neighbours, in two rows.
        const bool end = face == damage::kFaceFront || face == damage::kFaceRear;
        const double apart = 2.0 * (end ? std::fabs(outer_x) : std::fabs(outer_z)) / (damage::kNodesPerFace - 1.0);
        for (int ray = 0; ray < 2 * kRaysAcross; ++ray) {
            const int aside = ray / 2 - kRaysAcross / 2;
            const int place = node % damage::kNodesPerFace;
            if ((aside < 0 && place == 0) || (aside > 0 && place == damage::kNodesPerFace - 1)) {
                continue;  // off the corner
            }
            const double along = apart * aside / kRaysAcross;
            const real_t height = kRowHeights[ray % 2];
            const Vector3 outer(static_cast<real_t>(end ? x + along : x), height, static_cast<real_t>(end ? z : z + along));
            const Vector3 from = xf.xform(outer - out * static_cast<real_t>(length));
            crumple_ray_->set_from(from);
            crumple_ray_->set_to(xf.xform(outer));
            const Dictionary hit = space->intersect_ray(crumple_ray_);
            if (hit.is_empty()) {
                continue;
            }
            const double pushed = length - static_cast<double>(from.distance_to(hit["position"]));
            if (pushed > deepest) {
                deepest = pushed;
                touched = hit;
            }
        }
        if (touched.is_empty()) {
            continue;
        }
        Object* collider = touched["collider"];
        DHVehicle* car = Object::cast_to<DHVehicle>(collider);
        if (car != nullptr && car->crumple_zones_) {
            continue;  // see press_on_cars
        }
        Vector3 normal = touched["normal"];
        const Vector3 out_world = xf.basis.xform(out);
        const double facing = -static_cast<double>(normal.dot(out_world));
        if (facing < kMinFacing) {
            continue;
        }
        const Vector3 point = touched["position"];
        RigidBody3D* body = Object::cast_to<RigidBody3D>(collider);
        PhysicsDirectBodyState3D* state =
            body != nullptr ? PhysicsServer3D::get_singleton()->body_get_direct_state(body->get_rid()) : nullptr;
        Vector3 relative = self->get_velocity_at_local_position(point - xf.origin);
        if (state != nullptr) {
            relative -= state->get_velocity_at_local_position(point - state->get_transform().origin);
        }
        const double closing = -static_cast<double>(relative.dot(normal));
        const double force = crumple_.press(node, deepest, closing, normal.y < kGroundNormal) * facing;
        if (force > 0.0) {
            pushes_.push_back({self, state, body, car, static_cast<int64_t>(touched["collider_id"]), point, normal,
                               force, closing});
        }
    }
    // Usually one thing at a time; sort out a wall and the truck together.
    std::stable_sort(pushes_.begin(), pushes_.end(),
                     [](const CrumplePush& a, const CrumplePush& b) { return a.other_id < b.other_id; });
    for (auto from = pushes_.begin(); from != pushes_.end();) {
        const auto to = std::find_if(from, pushes_.end(),
                                     [from](const CrumplePush& p) { return p.other_id != from->other_id; });
        push_apart(std::vector<CrumplePush>(from, to), 1.0, delta);
        from = to;
    }
}

void DHVehicle::note_crash(int64_t other_id, const Vector3& point, const Vector3& normal, double force, double closing,
                           double inverse_mass, double delta) {
    if (!damage_enabled_) {
        return;
    }
    auto it = std::find_if(crashes_.begin(), crashes_.end(), [other_id](const Crash& c) { return c.other_id == other_id; });
    if (it == crashes_.end()) {
        crashes_.push_back({});
        it = std::prev(crashes_.end());
        it->other_id = other_id;
        it->wall = Object::cast_to<RigidBody3D>(ObjectDB::get_instance(static_cast<uint64_t>(other_id))) == nullptr;
    }
    const Transform3D to_local = get_global_transform().affine_inverse();
    const double impulse = std::max(0.0, force) * delta;
    it->weighted_point += to_local.xform(point) * static_cast<real_t>(impulse);
    it->weighted_normal += to_local.basis.xform(normal) * static_cast<real_t>(impulse);
    it->weight += impulse;
    it->tick_impulse += impulse;
    it->quiet = 0;
    if (!it->reported && inverse_mass > 0.0) {
        it->mass = std::max(it->mass, 1.0 / inverse_mass);
        it->expected = std::max(it->expected, std::max(0.0, closing) * (1.0 + kBounce) / inverse_mass);
    }
}

// A crash is reported as it starts, sized by the momentum it's about to stop:
// sound, sparks and damage can't wait for the metal to finish folding. If it
// turns out harder (someone piles in from behind) the rest follows later.
void DHVehicle::report_crashes(double delta) {
    for (auto it = crashes_.begin(); it != crashes_.end();) {
        Crash& c = *it;
        ++c.ticks;
        ++c.quiet;
        c.measured += std::max(0.0, c.tick_impulse - kShoveForce * delta);
        c.tick_impulse = 0.0;
        if (!c.reported) {
            c.reported = true;
            if (c.expected >= kReportCrash) {
                report_crash(c, c.expected);
                c.credited = c.expected;
            }
        }
        const bool over = c.quiet >= kCrashGapTicks;
        if (over || c.ticks >= kCrashWindowTicks) {
            const double extra = c.measured - c.credited;
            if (extra > kReportExtra) {
                report_crash(c, extra);
            }
            c.credited = std::max(0.0, -extra);
            c.measured = 0.0;
            c.ticks = 0;
        }
        it = over ? crashes_.erase(it) : std::next(it);
    }
}

void DHVehicle::report_crash(Crash& crash, double impulse) {
    if (!(crash.weight > 0.0)) {
        return;
    }
    const real_t inverse = static_cast<real_t>(1.0 / crash.weight);
    const Vector3 point = crash.weighted_point * inverse;
    const Vector3 normal = (crash.weighted_normal * inverse).normalized();
    crash.weight = 0.0;
    crash.weighted_point = Vector3();
    crash.weighted_normal = Vector3();
    const double dealt = take_hit(point, impulse, crash.wall && std::fabs(normal.y) < kGroundNormal, crash.mass);
    emit_signal("impacted", point, normal, impulse, dealt);
}

bool DHVehicle::add_to_crash(int64_t other_id, double impulse) {
    auto it = std::find_if(crashes_.begin(), crashes_.end(), [other_id](const Crash& c) { return c.other_id == other_id; });
    if (it == crashes_.end()) {
        return false;
    }
    it->tick_impulse += impulse;
    return true;
}

void DHVehicle::setup_crumple_zones() {
    crumple_shape_.instantiate();
    const damage::CrumpleParams& p = crumple_.params();
    crumple_shape_->set_size(Vector3(static_cast<real_t>(p.half_width * 2.0), 0.5f, static_cast<real_t>(p.half_length * 2.0)));
    TypedArray<RID> exclude;
    exclude.push_back(get_rid());
    crumple_query_.instantiate();
    crumple_query_->set_shape(crumple_shape_);
    crumple_query_->set_exclude(exclude);
    crumple_query_->set_collision_mask(get_collision_mask());
    crumple_ray_.instantiate();
    crumple_ray_->set_exclude(exclude);
    crumple_ray_->set_collision_mask(get_collision_mask());
}

}  // namespace dh
