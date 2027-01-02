// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <array>
#include <cstdint>
#include <vector>

#include <godot_cpp/classes/box_shape3d.hpp>
#include <godot_cpp/classes/cylinder_shape3d.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/rigid_body3d.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include "dh/crew.hpp"
#include "dh/damage/crumple.hpp"
#include "dh/damage/damage_model.hpp"
#include "dh/damage/top_crush.hpp"
#include "dh/vehicle/ruts.hpp"
#include "dh/vehicle/vehicle_sim.hpp"

namespace dh {

class DHGroundMap;

// A drivable car: a Jolt rigid body plus the dh::vehicle simulation.
// Each physics tick it shape-casts a wheel-sized cylinder down from each
// suspension mount (so tires ride up lips and ramp edges), measures the contact patch
// velocity relative to whatever the wheel touches (so cars can ride moving
// bodies like the trailer), runs the vehicle sim and applies the forces,
// with equal and opposite forces on dynamic ground bodies.
//
// Forward is -Z, right is +X, up is +Y. Wheel order: FL, FR, RL, RR.
class DHVehicle : public godot::RigidBody3D {
    GDCLASS(DHVehicle, godot::RigidBody3D)

public:
    DHVehicle();

    // Uses notifications rather than _ready/_physics_process virtuals so a
    // script on the car can override those without disabling the physics.
    void _notification(int what);

    void set_driver_input(double throttle, double brake, double steer, bool handbrake);
    // For cars whose back wheels steer: 1 turns the car right. With `automatic`
    // they turn against the front ones by themselves while it's let go of.
    void set_rear_steer(double steer, bool automatic);
    double get_rear_steer() const { return input_.rear_steer; }
    bool get_auto_rear_steer() const { return input_.auto_rear_steer; }
    // Where the back wheels point now, rad, + = right.
    double get_rear_steer_angle() const { return sim_.rear_steer_angle(); }
    void reset_dynamics();
    // The input currently applied: [throttle, brake, steer, handbrake (0/1)].
    godot::PackedFloat32Array get_driver_input() const;
    // Manual shifting: the gear the driver wants (-1 reverse, 0 neutral,
    // 1-3), or GEAR_AUTOMATIC (the default) to leave it to the car.
    void set_gear_request(int gear);
    int get_gear_request() const { return input_.gear; }
    // Eases off spinning wheels and locked brakes for the driver.
    void set_driving_help(bool on) { input_.help = on; }
    bool get_driving_help() const { return input_.help; }
    // Whether `gear` can be engaged now without over-revving.
    bool can_engage(int gear) const { return sim_.can_engage(gear, forward_speed_); }

    // Telemetry.
    double get_forward_speed() const { return forward_speed_; }
    // Speed along the nose relative to whatever the wheels stand on.
    double get_ground_relative_speed() const { return ground_relative_speed_; }
    double get_engine_rpm() const { return sim_.telemetry().engine_rpm; }
    int get_gear() const { return sim_.telemetry().gear; }
    bool is_wheel_in_contact(int wheel) const;
    bool is_spring_broken(int wheel) const;
    // How far the front of the body leans right of the rear, rad.
    double get_body_twist() const;
    double get_wheel_load(int wheel) const;
    godot::Vector2 get_wheel_slip(int wheel) const;  // (slip ratio, slip angle rad)
    // Slip as a multiple of what the tire grips best at: past 1 it's letting go.
    double get_wheel_slide(int wheel) const;
    // How fast its spring is being squashed, m/s.
    double get_wheel_bump(int wheel) const;
    int get_wheel_surface(int wheel) const;
    godot::Vector3 get_wheel_contact_point(int wheel) const;
    // Instance id of the body under a wheel (0 when airborne).
    int64_t get_wheel_collider_id(int wheel) const;
    // Local transform for a visual wheel: suspension travel, steer and spin.
    godot::Transform3D get_wheel_transform(int wheel) const;

    // Ends the threads that help look round the cars. Call before unloading.
    static void dismiss_crew();

    // Total time spent in vehicle code (all cars) since the last call.
    static int64_t consume_sim_time_usec();

    // Tunables (exposed as properties).
#define DH_PARAM(name)            \
    void set_##name(double value); \
    double get_##name() const;
    DH_PARAM(wheelbase)
    DH_PARAM(track_width)
    DH_PARAM(wheel_radius)
    DH_PARAM(wheel_inertia)
    DH_PARAM(mount_height)
    DH_PARAM(axle_offset)
    DH_PARAM(rest_length)
    DH_PARAM(travel)
    DH_PARAM(spring_rate)
    DH_PARAM(bump_damping)
    DH_PARAM(rebound_damping)
    DH_PARAM(front_weight)
    DH_PARAM(final_drive)
    DH_PARAM(reverse_ratio)
    DH_PARAM(front_give)
    DH_PARAM(front_drive)
    DH_PARAM(front_anti_roll)
    DH_PARAM(rear_anti_roll)
    DH_PARAM(grip_scale)
    DH_PARAM(peak_slip_ratio)
    DH_PARAM(peak_slip_angle_deg)
    DH_PARAM(sliding_grip)
    DH_PARAM(engine_torque_scale)
    DH_PARAM(converter_multiplier)
    DH_PARAM(engine_brake_torque)
    DH_PARAM(wheelspin_limit)
    DH_PARAM(brake_torque_front)
    DH_PARAM(brake_torque_rear)
    DH_PARAM(handbrake_torque)
    DH_PARAM(max_steer_deg)
    DH_PARAM(drag_area)
    DH_PARAM(front_roll_center)
    DH_PARAM(rear_roll_center)
    DH_PARAM(front_roll_steer)
    DH_PARAM(rear_roll_steer)
    DH_PARAM(cornering_stiffness)
    DH_PARAM(relaxation_length)
    DH_PARAM(nominal_load)
    // A truck on huge soft tires and solid axles (vehicle_soft_tires.cpp).
    DH_PARAM(tread_width)
    DH_PARAM(tire_rate)
    DH_PARAM(tire_damping)
    DH_PARAM(gas_rise)
    DH_PARAM(bump_stop_rate)
    DH_PARAM(rear_steer_deg)
#undef DH_PARAM
    // Which set is on the wheels (vehicle::Tires).
    void set_tires(int tires);
    int get_tires() const { return static_cast<int>(tires_); }
    // Peak friction of a set of tires on a surface, for menus and drivers:
    // at a speed (m/s) with so much water on it (mm).
    static double surface_friction(int surface, int tires, double speed = 0.0, double water = 0.0);
    void set_tire_model(int model);
    int get_tire_model() const { return static_cast<int>(params_.tire.model); }
    void set_powered(bool powered);
    bool get_powered() const { return params_.powered; }
    // Forward gears, first to top: 1 to 8 of them, each lower than the last.
    void set_gear_ratios(const godot::PackedFloat32Array& ratios);
    godot::PackedFloat32Array get_gear_ratios() const;
    // The engine: idle and redline, and full-throttle torque (N*m) at each of
    // vehicle::kCurveAt. The automatic's shift points follow.
    void set_engine(double idle_rpm, double redline_rpm, const godot::PackedFloat32Array& torques);
    double get_idle_rpm() const { return params_.engine.idle_rpm; }
    double get_redline_rpm() const { return params_.engine.redline_rpm; }
    double get_upshift_rpm() const { return params_.gearbox.upshift_rpm; }
    void set_locked_differential(bool locked);
    bool get_locked_differential() const;
    // Clutches between the back wheels, as in a factory limited-slip axle.
    // This and locked_differential each switch the other off.
    void set_limited_slip(bool limited);
    bool get_limited_slip() const;
    void set_solid_axles(bool solid);
    bool get_solid_axles() const { return params_.solid_axles; }
    void set_front_locked(bool locked);
    bool get_front_locked() const { return params_.front_locked; }
    // How far a soft tire is squashed on the ground, m.
    double get_wheel_squash(int wheel) const;
    double get_shock(int wheel) const;

    // The bodywork's height at each of TOP_ACROSS x TOP_ALONG places, for
    // trucks to climb on and press flat (dh::damage::TopCrush). `caged`: there's
    // a roll cage under the roof. An empty array takes it away again: wheels
    // then meet the rigid colliders, as those of ordinary cars always do.
    void set_top(const godot::PackedFloat32Array& heights, bool caged);
    bool has_top() const { return top_.built(); }
    // `heights` raised to where a mesh passes over the places. Start with an empty one.
    static godot::PackedFloat32Array top_of(const godot::PackedFloat32Array& heights, const godot::PackedVector3Array& vertices,
                                            const godot::PackedInt32Array& indices, const godot::Transform3D& to_car,
                                            const godot::Vector2& size);
    // Drawn metal, brought down from a get_top_crush() to a later one; empty if that moved nothing.
    godot::PackedVector3Array flatten(const godot::PackedVector3Array& current, const godot::Transform3D& to_car,
                                      const godot::PackedFloat32Array& from, const godot::PackedFloat32Array& to) const;
    static godot::Vector2 top_place(int column, const godot::Vector2& size);
    // How far each place has come down, m.
    godot::PackedFloat32Array get_top_crush() const;
    double get_roof_drop() const { return top_.built() ? top_.roof_drop() : 0.0; }
    godot::PackedByteArray get_top_state() const;
    void set_top_state(const godot::PackedByteArray& bytes);
    double get_brake_heat(int axle) const;  // degrees C; 0 front, 1 rear
    // Damage (gameplay zones, see dh::damage). Collisions are read from the
    // body's contact impulses; disabled bodies (truck, trailer) never take any.
    void set_damage_enabled(bool enabled);
    bool get_damage_enabled() const { return damage_enabled_; }
    double get_zone_health(int zone) const;
    bool is_alive() const { return damage_.alive(); }
    // Applies an impact directly (local point, impulse in N*s). For tests and
    // for replaying host-authoritative impacts on clients later.
    double apply_impact(const godot::Vector3& local_point, double impulse);
    void reset_damage();
    godot::PackedByteArray get_damage_state() const;
    void set_damage_state(const godot::PackedByteArray& bytes);

    // Crushable metal round the rigid collider (see dh::damage::Crumple and
    // vehicle_crumple.cpp). The collision shapes must then cover only the core.
    void set_crumple_zones(bool enabled);
    // How much crushing and hitting the body takes, against a plain sedan.
    // Setting it makes the body whole again.
    void set_body_strength(double strength);
    double get_body_strength() const { return body_strength_; }
    // The undamaged outline: x wide, y long, metres. Set it after the wheels'
    // places, before the car enters the tree. Makes the body whole again.
    void set_body_size(const godot::Vector2& size);
    godot::Vector2 get_body_size() const { return body_size_; }
    bool get_crumple_zones() const { return crumple_zones_; }
    // Faces: 0 front, 1 rear, 2 left, 3 right.
    double get_crushed_share(int face) const;
    // Metres the outline has moved in at a place along a face.
    double get_dent(int face, double along) const;

    void set_wheel_collision_mask(uint32_t mask);
    uint32_t get_wheel_collision_mask() const { return wheel_collision_mask_; }

protected:
    static void _bind_methods();

private:
    struct WheelState {
        bool in_contact = false;
        double compression = 0.0;
        double closing = 0.0;  // m/s, + compressing
        double shock = 0.0;    // m, the shock's part of it on soft tires
        int surface = 0;
        double spin_angle = 0.0;
        godot::Vector3 contact_point;
        int64_t collider_id = 0;
        vehicle::RutFeel rut;
    };

    // What a wheel stands on, and what the ruts there do to it.
    struct Footing {
        vehicle::GroundSample ground;
        godot::Ref<DHGroundMap> map;    // if it's ground that gives way
        godot::Transform3D map_place;   // of the body it belongs to
        vehicle::Ruts::Place at;
        godot::Vector3 uphill;          // m the ground rises per metre, as a vector along it
    };

    struct WheelHit {
        bool hit = false;
        godot::Vector3 point;
        godot::Vector3 normal;
        godot::RID rid;
        int shape = 0;
        int64_t collider_id = 0;
        double compression = 0.0;
    };

    // Something besides the ground that a soft tire is pressed against.
    struct SoftTouch {
        vehicle::TireTouch touch;
        godot::Vector3 point;
        godot::Vector3 normal;              // out of the thing
        godot::RigidBody3D* body = nullptr; // null if it can't move, or pushes back by itself
        DHVehicle* car = nullptr;           // if it has a top to fold
        double grip = 0.0;
    };
    bool is_soft() const { return sim_.has_soft_tires(); }
    godot::Basis axle_tilt(int wheel) const;
    godot::Vector3 hub_of(const godot::Transform3D& xf, const godot::Vector3& up, int wheel) const;
    damage::TopWheel tire_in(const godot::Transform3D& to_car, const godot::Transform3D& xf, const godot::Vector3& up, int wheel) const;
    void keep_off_tops();
    SoftTouch touch_car(godot::PhysicsDirectBodyState3D* self, const godot::Transform3D& xf, const godot::Vector3& up, int wheel) const;
    SoftTouch touch_wall(godot::PhysicsDirectSpaceState3D* space, godot::PhysicsDirectBodyState3D* self,
                         const godot::Transform3D& xf, const godot::Vector3& up, int wheel);
    SoftTouch touch_tire(godot::PhysicsDirectBodyState3D* self, const godot::Transform3D& xf, const godot::Vector3& up, int wheel) const;
    SoftTouch touch_things(godot::PhysicsDirectSpaceState3D* space, godot::PhysicsDirectBodyState3D* self,
                           const godot::Transform3D& xf, const godot::Vector3& up, int wheel);
    void lean_on_things(godot::PhysicsDirectBodyState3D* self, const godot::Transform3D& xf, const godot::Vector3& up, int wheel,
                        const SoftTouch& touch, double force, double delta);
    void press_top(const godot::Transform3D& xf, const godot::Vector3& up, int wheel, const SoftTouch& touch, double force, double delta);
    void be_flattened(const damage::TopPressed& pressed);
    void tell_flattened();
    void join_soft_trucks(bool joined);

    Footing footing_under(const WheelHit& hit, const godot::Vector3& point) const;
    // Sets the wheel down in the ruts. False if it hangs over one.
    bool stand_in_ruts(int wheel, Footing& footing, const WheelHit& hit, double delta);
    // Leaves the wheel's mark. `over_ground`: its velocity there, m/s.
    void press_ruts(int wheel, const Footing& footing, const godot::Vector3& over_ground, double delta);
    // What the world around a car looks like at the start of a physics tick.
    struct Survey {
        uint64_t frame = UINT64_MAX;  // the physics frame it's of
        godot::Transform3D from;      // and where the car was
        int tops = -1;                // tops_changed_ then: whom a soft tire's sweep leaves out
        std::array<WheelHit, vehicle::kWheelCount> wheels{};
        std::vector<int64_t> near_metal;  // ids of bodies within reach of the crumple zones
    };
    // Asking the physics what's under sixteen cars takes longer than all the
    // rest of their simulation, and nothing moves until the tick is over: the
    // first car to tick has it looked up for all of them, side by side.
    static void survey_all();
    void look_around(godot::PhysicsDirectSpaceState3D* space, const godot::Transform3D& xf, bool metal, uint64_t frame);
    bool feels_metal() const { return crumple_zones_ && !is_freeze_enabled(); }
    WheelHit probe_wheel(godot::PhysicsDirectSpaceState3D* space, const godot::Transform3D& xf,
                         const godot::Vector3& up, int wheel);
    // One sweep down of `length` from `from` above the mount.
    WheelHit ray_under_wheel(godot::PhysicsDirectSpaceState3D* space, const godot::Transform3D& xf,
                             const godot::Vector3& up, int wheel);
    WheelHit sweep_wheel(godot::PhysicsDirectSpaceState3D* space, const godot::Transform3D& xf,
                         const godot::Vector3& up, int wheel, double from, double length);

    struct PendingImpact {
        int64_t collider_id = 0;
        double impulse = 0.0;
        godot::Vector3 weighted_point;   // local, impulse-weighted sum
        godot::Vector3 weighted_normal;  // local, impulse-weighted sum
        int ticks = 0;
        bool seen = false;
        bool wall = false;  // it can't move
    };
    // One strip of metal pressed against something this tick.
    struct CrumplePush {
        godot::PhysicsDirectBodyState3D* self;
        godot::PhysicsDirectBodyState3D* other;  // null for static things
        godot::RigidBody3D* other_body;
        DHVehicle* other_car;
        int64_t other_id;
        godot::Vector3 point;
        godot::Vector3 normal;  // out of the other body
        double force;
        double closing;
    };
    // A crash in progress with one other body.
    struct Crash {
        int64_t other_id = 0;
        godot::Vector3 weighted_point;   // local, impulse-weighted sums
        godot::Vector3 weighted_normal;
        double weight = 0.0;
        double tick_impulse = 0.0;
        double measured = 0.0;   // N*s this window
        double credited = 0.0;   // N*s already reported ahead of time
        double expected = 0.0;   // N*s it will take to stop, judged at first touch
        double mass = 0.0;  // kg behind it where it hit: all of the car's only if it's square on
        int ticks = 0;
        int quiet = 0;
        bool reported = false;
        bool wall = false;       // the other one can't move
    };
    void setup_crumple_zones();
    void join_crumple_cars(bool joined);
    void press_crumple_zones(godot::PhysicsDirectSpaceState3D* space, godot::PhysicsDirectBodyState3D* self,
                             const godot::Transform3D& xf, double delta);
    void press_on_cars(godot::PhysicsDirectBodyState3D* self, const godot::Transform3D& xf, double delta);
    void press_on_world(godot::PhysicsDirectSpaceState3D* space, godot::PhysicsDirectBodyState3D* self,
                        const godot::Transform3D& xf, double delta);
    // Applies this tick's pushes against one body, easing them off together if
    // they would do more than stop the two and part them gently.
    void push_apart(const std::vector<CrumplePush>& pushes, double share, double delta);
    void apply_push(const CrumplePush& push, double delta);
    void note_crash(int64_t other_id, const godot::Vector3& point, const godot::Vector3& normal, double force,
                    double closing, double inverse_mass, double delta);
    void report_crashes(double delta);
    void report_crash(Crash& crash, double impulse);
    // Adds a rigid contact's impulse to a crash in progress, if there is one.
    bool add_to_crash(int64_t other_id, double impulse);
    void on_ready();
    void physics_tick(double delta);
    void gather_impacts(godot::PhysicsDirectBodyState3D* state, const godot::Transform3D& xf);
    void flush_impact(const PendingImpact& pending);
    void update_damage_effects();
    double take_hit(const godot::Vector3& local_point, double impulse, bool wall, double mass);
    // Knocked about by another vehicle: the tires near the hit lose their bite
    // for a moment, and it twists the car round more than a rigid box would be.
    void shake(const godot::Vector3& local_point, double speed_change);
    void settle(double delta);
    std::array<double, 2> shaken_{};  // 0..1, front and rear axle
    void rebuild_sim();
    godot::Vector3 mount_local(int wheel) const;
    bool valid_wheel(int wheel) const;

    vehicle::VehicleParams params_;
    vehicle::Tires tires_ = vehicle::Tires::AllTerrain;
    vehicle::VehicleSim sim_;
    vehicle::DriverInput input_;
    double mount_height_ = -0.1;
    double axle_offset_ = 0.0;
    uint32_t wheel_collision_mask_ = 0xFFFFFFFFu;
    double forward_speed_ = 0.0;
    double ground_relative_speed_ = 0.0;
    std::array<WheelState, vehicle::kWheelCount> wheels_{};
    godot::Ref<godot::CylinderShape3D> wheel_shape_;
    godot::Ref<godot::PhysicsShapeQueryParameters3D> wheel_query_;

    static int64_t sim_time_usec_;
    static std::vector<DHVehicle*> in_tree_;
    Survey survey_;

    damage::DamageModel damage_;
    bool damage_enabled_ = true;
    bool was_alive_ = true;
    std::vector<PendingImpact> pending_impacts_;

    bool crumple_zones_ = false;
    damage::Crumple crumple_;
    double body_strength_ = 1.0;
    godot::Vector2 body_size_{2.0f, 5.4f};
    void remake_body();
    std::vector<Crash> crashes_;
    std::vector<CrumplePush> pushes_;  // scratch
    godot::Ref<godot::BoxShape3D> crumple_shape_;
    godot::Ref<godot::PhysicsShapeQueryParameters3D> crumple_query_;
    godot::Ref<godot::PhysicsRayQueryParameters3D> crumple_ray_;
    static std::vector<DHVehicle*> crumple_cars_;

    godot::Ref<godot::PhysicsRayQueryParameters3D> wall_ray_;  // soft tires only
    double tread_width_ = 0.24;  // m, width of the wheel probe cylinder
    damage::TopCrush top_;
    damage::TopPressed flattened_;  // since it was last told
    double flat_side_ = 0.0;
    int flat_quiet_ = 0;
    int tops_kept_off_ = -1;       // the count of tops_changed_ that wheel_query_ leaves out
    static int tops_changed_;
    static std::vector<DHVehicle*> soft_trucks_;
};

}  // namespace dh
