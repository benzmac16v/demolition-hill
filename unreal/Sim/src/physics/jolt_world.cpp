// SPDX-License-Identifier: GPL-3.0-or-later
// The physics world on Jolt. The settings, shapes, friction rules and the
// way contact impulses are estimated follow Godot 4.8's own use of Jolt
// (modules/jolt_physics, MIT), because the game's handling and damage were
// tuned on that.
#include <Jolt/Jolt.h>

#include <Jolt/Core/Factory.h>
#include <Jolt/Core/JobSystemSingleThreaded.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Body/BodyFilter.h>
#include <Jolt/Physics/Collision/CastResult.h>
#include <Jolt/Physics/Collision/CollideShape.h>
#include <Jolt/Physics/Collision/CollisionCollectorImpl.h>
#include <Jolt/Physics/Collision/EstimateCollisionResponse.h>
#include <Jolt/Physics/Collision/GroupFilterTable.h>
#include <Jolt/Physics/Collision/RayCast.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/ConvexHullShape.h>
#include <Jolt/Physics/Collision/Shape/CylinderShape.h>
#include <Jolt/Physics/Collision/Shape/MeshShape.h>
#include <Jolt/Physics/Collision/Shape/OffsetCenterOfMassShape.h>
#include <Jolt/Physics/Collision/Shape/StaticCompoundShape.h>
#include <Jolt/Physics/Collision/ShapeCast.h>
#include <Jolt/Physics/Constraints/PointConstraint.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/RegisterTypes.h>

#include <mutex>

#include "dhsim/physics/world.hpp"

namespace dh::game {
namespace {

constexpr float kGravity = 9.8f;           // Godot's default
constexpr double kShapeMargin = 0.04;      // rounding of edges, m...
constexpr double kMarginShare = 0.08;      // ...but no more than this of the thinnest side
constexpr float kBounceThreshold = 1.0f;   // m/s
constexpr unsigned kEstimateIterations = 5;
constexpr JPH::uint kMaxBodies = 1024;
constexpr JPH::uint kMaxPairs = 8192;
constexpr JPH::uint kMaxContacts = 8192;
constexpr JPH::uint kStepMemory = 16 * 1024 * 1024;

constexpr JPH::ObjectLayer kFixed = 0;
constexpr JPH::ObjectLayer kMoving = 1;

JPH::Vec3 to_jolt(const Vec3& v) {
    return {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)};
}
JPH::RVec3 to_jolt_r(const Vec3& v) {
    return {static_cast<JPH::Real>(v.x), static_cast<JPH::Real>(v.y), static_cast<JPH::Real>(v.z)};
}
JPH::Quat to_jolt(const Quat& q) {
    return JPH::Quat(static_cast<float>(q.x), static_cast<float>(q.y), static_cast<float>(q.z), static_cast<float>(q.w)).Normalized();
}
// JPH::RVec3 is the same type as JPH::Vec3 in single precision.
Vec3 from_jolt(JPH::Vec3Arg v) {
    return {static_cast<double>(v.GetX()), static_cast<double>(v.GetY()), static_cast<double>(v.GetZ())};
}
Quat from_jolt(JPH::QuatArg q) {
    return {static_cast<double>(q.GetX()), static_cast<double>(q.GetY()), static_cast<double>(q.GetZ()), static_cast<double>(q.GetW())};
}

class BroadLayers final : public JPH::BroadPhaseLayerInterface {
public:
    JPH::uint GetNumBroadPhaseLayers() const override { return 2; }
    JPH::BroadPhaseLayer GetBroadPhaseLayer(JPH::ObjectLayer layer) const override {
        return JPH::BroadPhaseLayer(static_cast<JPH::BroadPhaseLayer::Type>(layer));
    }
#if defined(JPH_EXTERNAL_PROFILE) || defined(JPH_PROFILE_ENABLED)
    const char* GetBroadPhaseLayerName(JPH::BroadPhaseLayer) const override { return "layer"; }
#endif
};

class LayerVsBroad final : public JPH::ObjectVsBroadPhaseLayerFilter {
public:
    bool ShouldCollide(JPH::ObjectLayer a, JPH::BroadPhaseLayer b) const override {
        return a == kMoving || b == JPH::BroadPhaseLayer(kMoving);
    }
};

class LayerVsLayer final : public JPH::ObjectLayerPairFilter {
public:
    bool ShouldCollide(JPH::ObjectLayer a, JPH::ObjectLayer b) const override { return a == kMoving || b == kMoving; }
};

void start_jolt_once() {
    static std::once_flag once;
    std::call_once(once, [] {
        JPH::RegisterDefaultAllocator();
        JPH::Factory::sInstance = new JPH::Factory();  // lives as long as the program
        JPH::RegisterTypes();
    });
}

float rounding(const Vec3& half) {
    return static_cast<float>(std::min(kShapeMargin, kMarginShare * std::min({half.x, half.y, half.z})));
}

JPH::ShapeRefC build_part(const ShapePart& part) {
    JPH::ShapeSettings::ShapeResult result;
    if (part.points.empty()) {
        result = JPH::BoxShapeSettings(to_jolt(part.half_size), rounding(part.half_size)).Create();
    } else {
        JPH::Array<JPH::Vec3> points;
        Vec3 low = part.points.front();
        Vec3 high = low;
        for (const Vec3& p : part.points) {
            points.push_back(to_jolt(p));
            low = {std::min(low.x, p.x), std::min(low.y, p.y), std::min(low.z, p.z)};
            high = {std::max(high.x, p.x), std::max(high.y, p.y), std::max(high.z, p.z)};
        }
        result = JPH::ConvexHullShapeSettings(points, rounding((high - low) * 0.5)).Create();
    }
    if (result.HasError()) {
        return nullptr;
    }
    // 0 means "ask the body".
    result.Get()->SetUserData(static_cast<JPH::uint64>(part.surface + 1));
    return result.Get();
}

JPH::ShapeRefC build_shape(const std::vector<ShapePart>& parts, const std::vector<Triangle>& triangles) {
    JPH::StaticCompoundShapeSettings compound;
    JPH::uint count = 0;
    for (const ShapePart& part : parts) {
        if (const JPH::ShapeRefC shape = build_part(part)) {
            compound.AddShape(to_jolt(part.at.origin), to_jolt(part.at.rotation), shape);
            ++count;
        }
    }
    if (!triangles.empty()) {
        JPH::TriangleList list;
        for (const Triangle& t : triangles) {
            list.push_back(JPH::Triangle(to_jolt(t.a), to_jolt(t.b), to_jolt(t.c)));
        }
        const auto mesh = JPH::MeshShapeSettings(std::move(list)).Create();
        if (!mesh.HasError()) {
            compound.AddShape(JPH::Vec3::sZero(), JPH::Quat::sIdentity(), mesh.Get());
            ++count;
        }
    }
    if (count == 0) {
        return nullptr;
    }
    const auto result = compound.Create();
    return result.HasError() ? nullptr : JPH::ShapeRefC(result.Get());
}

class JoltWorld final : public World, private JPH::ContactListener {
public:
    JoltWorld();

    BodyId add_static(const StaticDesc& desc) override;
    BodyId add_body(const BodyDesc& desc) override;
    void add_ball_joint(BodyId a, BodyId b, const Vec3& world_point) override;
    void step(double dt) override;
    bool is_static(BodyId id) const override { return at(id).fixed; }
    bool is_kinematic(BodyId id) const override {
        return !at(id).fixed && bodies().GetMotionType(at(id).jolt) == JPH::EMotionType::Kinematic;
    }
    bool forbids_reverse(BodyId id) const override { return at(id).forbids_reverse; }
    Transform transform(BodyId id) const override;
    Vec3 linear_velocity(BodyId id) const override { return from_jolt(bodies().GetLinearVelocity(at(id).jolt)); }
    Vec3 angular_velocity(BodyId id) const override { return from_jolt(bodies().GetAngularVelocity(at(id).jolt)); }
    Vec3 point_velocity(BodyId id, const Vec3& p) const override {
        return from_jolt(bodies().GetPointVelocity(at(id).jolt, to_jolt_r(p)));
    }
    void set_transform(BodyId id, const Transform& xf) override {
        bodies().SetPositionAndRotation(at(id).jolt, to_jolt_r(xf.origin), to_jolt(xf.rotation), JPH::EActivation::Activate);
    }
    void set_velocity(BodyId id, const Vec3& linear, const Vec3& angular) override {
        bodies().SetLinearAndAngularVelocity(at(id).jolt, to_jolt(linear), to_jolt(angular));
    }
    void add_force(BodyId id, const Vec3& force, const Vec3& p) override {
        bodies().AddForce(at(id).jolt, to_jolt(force), to_jolt_r(p), JPH::EActivation::Activate);
    }
    void add_central_force(BodyId id, const Vec3& force) override {
        bodies().AddForce(at(id).jolt, to_jolt(force), JPH::EActivation::Activate);
    }
    void set_kinematic(BodyId id, bool kinematic) override {
        bodies().SetMotionType(at(id).jolt, kinematic ? JPH::EMotionType::Kinematic : JPH::EMotionType::Dynamic,
                               JPH::EActivation::Activate);
    }
    void move_kinematic(BodyId id, const Transform& target, double dt) override {
        bodies().MoveKinematic(at(id).jolt, to_jolt_r(target.origin), to_jolt(target.rotation), static_cast<float>(dt));
    }
    bool is_sleeping(BodyId id) const override { return !bodies().IsActive(at(id).jolt); }
    void set_sleeping(BodyId id, bool sleeping) override {
        if (sleeping) {
            bodies().DeactivateBody(at(id).jolt);
        } else {
            bodies().ActivateBody(at(id).jolt);
        }
    }
    const std::vector<Contact>& contacts(BodyId id) const override { return at(id).contacts; }
    SweepHit sweep_wheel(const Transform& from, double radius, double width, const Vec3& motion,
                         BodyId ignore) const override;
    BodyId ray(const Vec3& from, const Vec3& to, const std::vector<BodyId>& ignore, Vec3* point) const override;
    bool overlaps_moving_body(const Transform& where, const Vec3& half_size, BodyId ignore) const override;

private:
    struct Entry {
        JPH::BodyID jolt;
        bool fixed = false;
        bool reports = false;
        bool forbids_reverse = false;
        int surface = 0;
        std::shared_ptr<const vehicle::GroundMap> ground;
        std::vector<Contact> contacts;
    };

    const Entry& at(BodyId id) const { return entries_[static_cast<std::size_t>(id)]; }
    Entry& at(BodyId id) { return entries_[static_cast<std::size_t>(id)]; }
    // Everything runs on one thread, so nothing needs locking.
    JPH::BodyInterface& bodies() { return system_.GetBodyInterfaceNoLock(); }
    const JPH::BodyInterface& bodies() const { return system_.GetBodyInterfaceNoLock(); }
    BodyId add(JPH::BodyCreationSettings& settings, Entry entry);

    void OnContactAdded(const JPH::Body& a, const JPH::Body& b, const JPH::ContactManifold& manifold,
                        JPH::ContactSettings& settings) override {
        record(a, b, manifold, settings);
    }
    void OnContactPersisted(const JPH::Body& a, const JPH::Body& b, const JPH::ContactManifold& manifold,
                            JPH::ContactSettings& settings) override {
        record(a, b, manifold, settings);
    }
    void record(const JPH::Body& a, const JPH::Body& b, const JPH::ContactManifold& manifold,
                const JPH::ContactSettings& settings);

    BroadLayers broad_layers_;
    LayerVsBroad layer_vs_broad_;
    LayerVsLayer layer_vs_layer_;
    JPH::TempAllocatorImplWithMallocFallback memory_{kStepMemory};
    JPH::JobSystemSingleThreaded jobs_{JPH::cMaxPhysicsJobs};
    JPH::PhysicsSystem system_;
    std::vector<Entry> entries_;
    mutable JPH::RefConst<JPH::Shape> wheel_shape_;  // the last wheel size asked for
    mutable double wheel_radius_ = 0.0;
    mutable double wheel_width_ = 0.0;
};

JoltWorld::JoltWorld() {
    system_.Init(kMaxBodies, 0, kMaxPairs, kMaxContacts, broad_layers_, layer_vs_broad_, layer_vs_layer_);
    // The rest of Jolt's defaults are the values Godot sets.
    JPH::PhysicsSettings settings;
    settings.mMinVelocityForRestitution = kBounceThreshold;
    system_.SetPhysicsSettings(settings);
    system_.SetGravity(JPH::Vec3(0.0f, -kGravity, 0.0f));
    system_.SetContactListener(this);
    system_.SetCombineFriction([](const JPH::Body& a, const JPH::SubShapeID&, const JPH::Body& b, const JPH::SubShapeID&) {
        return std::min(a.GetFriction(), b.GetFriction());
    });
    system_.SetCombineRestitution([](const JPH::Body& a, const JPH::SubShapeID&, const JPH::Body& b, const JPH::SubShapeID&) {
        return std::clamp(a.GetRestitution() + b.GetRestitution(), 0.0f, 1.0f);
    });
}

BodyId JoltWorld::add(JPH::BodyCreationSettings& settings, Entry entry) {
    const auto id = static_cast<BodyId>(entries_.size());
    settings.mUserData = static_cast<JPH::uint64>(id);
    settings.mEnhancedInternalEdgeRemoval = true;
    entry.jolt = bodies().CreateAndAddBody(settings, entry.fixed ? JPH::EActivation::DontActivate : JPH::EActivation::Activate);
    if (entry.jolt.IsInvalid()) {
        return kNoBody;
    }
    entries_.push_back(std::move(entry));
    return id;
}

BodyId JoltWorld::add_static(const StaticDesc& desc) {
    const JPH::ShapeRefC shape = build_shape(desc.parts, desc.triangles);
    if (shape == nullptr) {
        return kNoBody;
    }
    JPH::BodyCreationSettings settings(shape, JPH::RVec3::sZero(), JPH::Quat::sIdentity(), JPH::EMotionType::Static, kFixed);
    settings.mFriction = static_cast<float>(desc.friction);
    settings.mRestitution = static_cast<float>(desc.bounce);
    Entry entry;
    entry.fixed = true;
    entry.surface = desc.surface;
    entry.ground = desc.ground;
    return add(settings, std::move(entry));
}

BodyId JoltWorld::add_body(const BodyDesc& desc) {
    const JPH::ShapeRefC raw = build_shape(desc.parts, {});
    if (raw == nullptr) {
        return kNoBody;
    }
    const auto centred = JPH::OffsetCenterOfMassShapeSettings(to_jolt(desc.center_of_mass) - raw->GetCenterOfMass(), raw).Create();
    if (centred.HasError()) {
        return kNoBody;
    }
    JPH::BodyCreationSettings settings(centred.Get(), to_jolt_r(desc.start.origin), to_jolt(desc.start.rotation),
                                       JPH::EMotionType::Dynamic, kMoving);
    settings.mFriction = static_cast<float>(desc.friction);
    settings.mRestitution = static_cast<float>(desc.bounce);
    settings.mLinearDamping = 0.0f;  // drag is the vehicle's own business
    settings.mAngularDamping = 0.0f;
    settings.mMaxLinearVelocity = 500.0f;
    settings.mMaxAngularVelocity = static_cast<float>(to_radians(2700.0));
    settings.mAllowSleeping = desc.can_sleep;
    settings.mMotionQuality = desc.fast ? JPH::EMotionQuality::LinearCast : JPH::EMotionQuality::Discrete;
    settings.mUseManifoldReduction = !desc.reports_contacts;
    settings.mAllowDynamicOrKinematic = true;
    settings.mOverrideMassProperties = JPH::EOverrideMassProperties::CalculateInertia;
    settings.mMassPropertiesOverride.mMass = static_cast<float>(desc.mass);
    Entry entry;
    entry.reports = desc.reports_contacts;
    entry.forbids_reverse = desc.forbids_reverse;
    entry.surface = desc.surface;
    return add(settings, std::move(entry));
}

void JoltWorld::add_ball_joint(BodyId a, BodyId b, const Vec3& world_point) {
    JPH::Ref<JPH::GroupFilterTable> filter = new JPH::GroupFilterTable(2);
    filter->DisableCollision(0, 1);
    const auto group = static_cast<JPH::CollisionGroup::GroupID>(a);
    bodies().SetCollisionGroup(at(a).jolt, JPH::CollisionGroup(filter, group, 0));
    bodies().SetCollisionGroup(at(b).jolt, JPH::CollisionGroup(filter, group, 1));
    JPH::PointConstraintSettings settings;
    settings.mPoint1 = settings.mPoint2 = to_jolt_r(world_point);
    system_.AddConstraint(bodies().CreateConstraint(&settings, at(a).jolt, at(b).jolt));
}

void JoltWorld::step(double dt) {
    for (Entry& entry : entries_) {
        entry.contacts.clear();
    }
    system_.Update(static_cast<float>(dt), 1, &memory_, &jobs_);
}

Transform JoltWorld::transform(BodyId id) const {
    JPH::RVec3 position;
    JPH::Quat rotation;
    bodies().GetPositionAndRotation(at(id).jolt, position, rotation);
    return {from_jolt(position), from_jolt(rotation)};
}

void JoltWorld::record(const JPH::Body& a, const JPH::Body& b, const JPH::ContactManifold& manifold,
                       const JPH::ContactSettings& settings) {
    const auto ia = static_cast<BodyId>(a.GetUserData());
    const auto ib = static_cast<BodyId>(b.GetUserData());
    if (!at(ia).reports && !at(ib).reports) {
        return;
    }
    JPH::CollisionEstimationResult estimate;
    JPH::EstimateCollisionResponse(a, b, manifold, estimate, settings.mCombinedFriction, settings.mCombinedRestitution,
                                   kBounceThreshold, kEstimateIterations);
    const JPH::uint count = manifold.mRelativeContactPointsOn1.size();
    const JPH::Vec3 rub = count == 0 ? JPH::Vec3::sZero()
                                     : (estimate.mTangent1 * estimate.mFrictionImpulse1 +
                                        estimate.mTangent2 * estimate.mFrictionImpulse2) / static_cast<float>(count);
    const Vec3 normal = from_jolt(manifold.mWorldSpaceNormal);  // out of a, into b
    for (JPH::uint i = 0; i < count; ++i) {
        const double impulse = static_cast<double>((manifold.mWorldSpaceNormal * estimate.mContactImpulse[i] + rub).Length());
        if (at(ia).reports) {
            at(ia).contacts.push_back({ib, from_jolt(manifold.GetWorldSpaceContactPointOn1(i)), -normal, impulse});
        }
        if (at(ib).reports) {
            at(ib).contacts.push_back({ia, from_jolt(manifold.GetWorldSpaceContactPointOn2(i)), normal, impulse});
        }
    }
}

SweepHit JoltWorld::sweep_wheel(const Transform& from, double radius, double width, const Vec3& motion, BodyId ignore) const {
    if (wheel_shape_ == nullptr || wheel_radius_ != radius || wheel_width_ != width) {
        const float edge = rounding({radius, width * 0.5, radius});
        wheel_shape_ = JPH::CylinderShapeSettings(static_cast<float>(width * 0.5), static_cast<float>(radius), edge).Create().Get();
        wheel_radius_ = radius;
        wheel_width_ = width;
    }
    // Jolt's cylinders stand on end: lay it on the axle.
    const Quat lying = from.rotation * Quat::about({0.0, 0.0, 1.0}, kPi * 0.5);
    const JPH::RShapeCast cast(wheel_shape_, JPH::Vec3::sOne(),
                               JPH::RMat44::sRotationTranslation(to_jolt(lying), to_jolt_r(from.origin)), to_jolt(motion));
    JPH::ShapeCastSettings settings;
    settings.mReturnDeepestPoint = true;
    JPH::ClosestHitCollisionCollector<JPH::CastShapeCollector> hits;
    const JPH::IgnoreSingleBodyFilter not_self(ignore == kNoBody ? JPH::BodyID() : at(ignore).jolt);
    const JPH::RVec3 base = to_jolt_r(from.origin);
    system_.GetNarrowPhaseQueryNoLock().CastShape(cast, settings, base, hits, {}, {}, not_self);

    SweepHit hit;
    if (!hits.HadHit()) {
        return hit;
    }
    const JPH::ShapeCastResult& found = hits.mHit;
    const JPH::BodyLockInterfaceNoLock& lock = system_.GetBodyLockInterfaceNoLock();
    const JPH::Body* body = lock.TryGetBody(found.mBodyID2);
    if (body == nullptr) {
        return hit;
    }
    hit.hit = true;
    hit.fraction = static_cast<double>(found.mFraction);
    hit.point = from.origin + from_jolt(found.mContactPointOn2);
    hit.normal = -from_jolt(found.mPenetrationAxis).normalized();
    hit.body = static_cast<BodyId>(body->GetUserData());
    const Entry& entry = at(hit.body);
    const JPH::uint64 own = body->GetShape()->GetSubShapeUserData(found.mSubShapeID2);
    hit.surface = own > 0 ? static_cast<int>(own) - 1 : entry.surface;
    hit.ground = own > 0 ? nullptr : entry.ground.get();
    return hit;
}

BodyId JoltWorld::ray(const Vec3& from, const Vec3& to, const std::vector<BodyId>& ignore, Vec3* point) const {
    JPH::IgnoreMultipleBodiesFilter filter;
    for (const BodyId id : ignore) {
        filter.IgnoreBody(at(id).jolt);
    }
    const JPH::RRayCast cast(to_jolt_r(from), to_jolt(to - from));
    JPH::RayCastResult result;
    if (!system_.GetNarrowPhaseQueryNoLock().CastRay(cast, result, {}, {}, filter)) {
        return kNoBody;
    }
    if (point != nullptr) {
        *point = mix(from, to, static_cast<double>(result.mFraction));
    }
    return static_cast<BodyId>(bodies().GetUserData(result.mBodyID));
}

bool JoltWorld::overlaps_moving_body(const Transform& where, const Vec3& half_size, BodyId ignore) const {
    const JPH::BoxShape box(to_jolt(half_size), rounding(half_size));
    box.SetEmbedded();
    JPH::AnyHitCollisionCollector<JPH::CollideShapeCollector> hits;
    const JPH::IgnoreSingleBodyFilter not_self(ignore == kNoBody ? JPH::BodyID() : at(ignore).jolt);
    const JPH::SpecifiedObjectLayerFilter moving(kMoving);
    system_.GetNarrowPhaseQueryNoLock().CollideShape(
        &box, JPH::Vec3::sOne(), JPH::RMat44::sRotationTranslation(to_jolt(where.rotation), to_jolt_r(where.origin)),
        JPH::CollideShapeSettings(), to_jolt_r(where.origin), hits, {}, moving, not_self);
    return hits.HadHit();
}

}  // namespace

std::unique_ptr<World> make_jolt_world() {
    start_jolt_once();
    return std::make_unique<JoltWorld>();
}

}  // namespace dh::game
