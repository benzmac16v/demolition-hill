// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/view/chase_camera.hpp"

namespace dh::game {
namespace {

constexpr double kDistance = 7.5;
constexpr double kHeight = 2.4;
constexpr double kLookAhead = 4.0;
constexpr double kSharpness = 6.0;
constexpr double kSpeedFov = 0.4;  // extra degrees per m/s
constexpr double kCutDistance = 30.0;
// Ahead of every body style's windscreen.
constexpr Vec3 kHood{0.0, 0.72, -1.75};
constexpr double kWallRoom = 0.8;
constexpr double kClimb = 0.45;  // up for every metre it can't go back

}  // namespace

const ChaseCamera::View& ChaseCamera::update(double dt, const Transform& car, const Vec3& velocity) {
    if (mode == Mode::Hood) {
        view_ = {{car.apply(kHood), car.rotation}, base_fov + 10.0};
        return view_;
    }
    const Vec3 forward = car.rotation.forward().flat().normalized();
    const Vec3 travel = velocity.flat();
    Vec3 desired = forward.length() > 0.5 ? forward : heading_;  // standing on its nose
    if (travel.length() > 3.0 && travel.dot(forward) > 0.0) {
        desired = mix(forward, travel.normalized(), 0.5).normalized();
    }
    const double blend = 1.0 - std::exp(-kSharpness * dt);
    heading_ = Quat::about(kUp, signed_angle(heading_, desired, kUp) * blend).rotate(heading_).normalized();

    const Vec3 goal = inside(car.origin - heading_ * kDistance + kUp * kHeight);
    Vec3& at = view_.at.origin;
    at = at.distance_to(goal) < kCutDistance ? mix(at, goal, blend) : goal;
    view_.at.rotation = Quat::facing(car.origin + heading_ * kLookAhead + kUp * 0.8 - at, kUp);
    view_.fov = mix(view_.fov, base_fov + travel.length() * kSpeedFov, blend);
    return view_;
}

Vec3 ChaseCamera::inside(const Vec3& goal) const {
    if (arena == nullptr) {
        return goal;
    }
    const Spot at = arena->locate(goal);
    const double over = at.lateral - (arena->half_width() - kWallRoom);
    if (over <= 0.0) {
        return goal;
    }
    const Vec3 within = arena->point_at(at.along, at.lateral - over);
    return {within.x, goal.y + over * kClimb, within.z};
}

}  // namespace dh::game
