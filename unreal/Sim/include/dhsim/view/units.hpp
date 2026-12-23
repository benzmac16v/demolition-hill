// SPDX-License-Identifier: GPL-3.0-or-later
// The one place that knows how the simulation's space (metres, Y up, nose
// toward -Z, right-handed) maps onto Unreal's (centimetres, Z up, nose toward
// +X, left-handed). Forward stays forward and right stays right, so a
// counter-clockwise triangle still looks counter-clockwise.
#pragma once

#include "dhsim/math.hpp"

namespace dh::game::units {

constexpr double kCentimetres = 100.0;

inline Vec3 direction_to_unreal(const Vec3& v) { return {-v.z, v.x, v.y}; }
inline Vec3 direction_from_unreal(const Vec3& v) { return {v.y, v.z, -v.x}; }
inline Vec3 to_unreal(const Vec3& metres) { return direction_to_unreal(metres) * kCentimetres; }
inline Vec3 from_unreal(const Vec3& centimetres) { return direction_from_unreal(centimetres) * (1.0 / kCentimetres); }

// The axis is carried over like any direction, and the turn goes the other
// way round because the hands are swapped.
inline Quat to_unreal(const Quat& q) { return {q.z, -q.x, -q.y, q.w}; }
inline Quat from_unreal(const Quat& q) { return {-q.y, -q.z, q.x, q.w}; }

}  // namespace dh::game::units
