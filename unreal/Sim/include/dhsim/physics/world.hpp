// SPDX-License-Identifier: GPL-3.0-or-later
// What the game needs from a rigid body engine, and no more. The one
// implementation is Jolt (jolt_world.cpp), set up the way Godot sets it up;
// keeping it behind this interface leaves the door open for another.
#pragma once

#include <cstdint>
#include <memory>
#include <vector>

#include "dhsim/math.hpp"

namespace dh::vehicle {
struct GroundMap;
}

namespace dh::game {

using BodyId = std::int32_t;
constexpr BodyId kNoBody = -1;

// One convex piece of a body: a box, or the hull of some points.
struct ShapePart {
    Vec3 half_size;           // box, unless there are points
    std::vector<Vec3> points;  // hull
    Transform at;
    int surface = -1;  // dh::vehicle::Surface under a wheel; -1 = the body's own
};

struct Triangle {
    Vec3 a, b, c;
};

struct StaticDesc {
    std::vector<ShapePart> parts;
    std::vector<Triangle> triangles;  // thin sheets, solid from both sides
    double friction = 1.0;
    double bounce = 0.0;
    int surface = 0;
    // Grip that varies from place to place; wins over `surface`.
    std::shared_ptr<const vehicle::GroundMap> ground;
};

struct BodyDesc {
    std::vector<ShapePart> parts;
    double mass = 1.0;
    Vec3 center_of_mass;
    double friction = 1.0;
    double bounce = 0.0;
    bool can_sleep = true;
    bool fast = false;  // swept, so it can't pass through a wall in one step
    bool reports_contacts = false;
    int surface = 0;
    bool forbids_reverse = false;  // braking on top of it never selects reverse
    Transform start;
};

struct SweepHit {
    bool hit = false;
    Vec3 point;
    Vec3 normal;  // away from the ground
    double fraction = 1.0;
    BodyId body = kNoBody;
    int surface = 0;
    const vehicle::GroundMap* ground = nullptr;
};

// One contact point of a body in the last step.
struct Contact {
    BodyId other = kNoBody;
    Vec3 point;          // world
    Vec3 normal;         // world, pointing into the body
    double impulse = 0.0;  // N*s
};

class World {
public:
    virtual ~World() = default;

    virtual BodyId add_static(const StaticDesc& desc) = 0;
    virtual BodyId add_body(const BodyDesc& desc) = 0;
    // A ball joint. The two bodies stop colliding with each other.
    virtual void add_ball_joint(BodyId a, BodyId b, const Vec3& world_point) = 0;

    virtual void step(double dt) = 0;

    virtual bool is_static(BodyId id) const = 0;
    virtual bool is_kinematic(BodyId id) const = 0;
    virtual bool forbids_reverse(BodyId id) const = 0;
    virtual Transform transform(BodyId id) const = 0;
    virtual Vec3 linear_velocity(BodyId id) const = 0;  // of the centre of mass
    virtual Vec3 angular_velocity(BodyId id) const = 0;
    virtual Vec3 point_velocity(BodyId id, const Vec3& world_point) const = 0;
    virtual void set_transform(BodyId id, const Transform& xf) = 0;
    virtual void set_velocity(BodyId id, const Vec3& linear, const Vec3& angular) = 0;
    // Applied over the next step only.
    virtual void add_force(BodyId id, const Vec3& force, const Vec3& world_point) = 0;
    virtual void add_central_force(BodyId id, const Vec3& force) = 0;
    // Moved by hand: pushes others, is pushed by nothing.
    virtual void set_kinematic(BodyId id, bool kinematic) = 0;
    // Carries a kinematic body to `target` over the next step.
    virtual void move_kinematic(BodyId id, const Transform& target, double dt) = 0;
    virtual bool is_sleeping(BodyId id) const = 0;
    virtual void set_sleeping(BodyId id, bool sleeping) = 0;

    // Contacts of the last step, for bodies that report them.
    virtual const std::vector<Contact>& contacts(BodyId id) const = 0;

    // Slides a wheel (a cylinder, axle along `at`'s X) along `motion` until it
    // touches something other than `ignore`.
    virtual SweepHit sweep_wheel(const Transform& at, double radius, double width, const Vec3& motion,
                                 BodyId ignore) const = 0;
    // The first body on the way from `from` to `to`, or kNoBody.
    virtual BodyId ray(const Vec3& from, const Vec3& to, const std::vector<BodyId>& ignore, Vec3* point = nullptr) const = 0;
    // Whether a box touches any body that can move, other than `ignore`.
    virtual bool overlaps_moving_body(const Transform& at, const Vec3& half_size, BodyId ignore) const = 0;
};

std::unique_ptr<World> make_jolt_world();

}  // namespace dh::game
