// SPDX-License-Identifier: GPL-3.0-or-later
// Small vector maths for the simulation: metres, Y up, right-handed, forward
// is -Z and right is +X, the same as the Godot game and native/core.
#pragma once

#include <algorithm>
#include <cmath>

namespace dh::game {

constexpr double kPi = 3.14159265358979323846;
constexpr double kInfinity = 1e300;

constexpr double to_radians(double degrees) { return degrees * kPi / 180.0; }
constexpr double to_degrees(double radians) { return radians * 180.0 / kPi; }

inline double mix(double a, double b, double t) { return a + (b - a) * t; }
inline double sign_of(double v) { return v > 0.0 ? 1.0 : (v < 0.0 ? -1.0 : 0.0); }

// Remainder that is never negative.
inline double wrap(double value, double length) {
    const double r = std::fmod(value, length);
    return r < 0.0 ? r + length : r;
}
// The shortest way round a loop from `from` to `to`, in [-length/2, length/2).
inline double wrapped_difference(double to, double from, double length) {
    return wrap(to - from + length * 0.5, length) - length * 0.5;
}
inline double smooth_between(double edge0, double edge1, double v) {
    const double t = std::clamp((v - edge0) / (edge1 - edge0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

struct Vec3 {
    double x = 0.0, y = 0.0, z = 0.0;

    Vec3 operator+(const Vec3& o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec3 operator-(const Vec3& o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec3 operator*(double s) const { return {x * s, y * s, z * s}; }
    Vec3 operator-() const { return {-x, -y, -z}; }
    Vec3& operator+=(const Vec3& o) { return *this = *this + o; }
    Vec3& operator-=(const Vec3& o) { return *this = *this - o; }
    Vec3& operator*=(double s) { return *this = *this * s; }

    double dot(const Vec3& o) const { return x * o.x + y * o.y + z * o.z; }
    Vec3 cross(const Vec3& o) const { return {y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x}; }
    double length() const { return std::sqrt(dot(*this)); }
    double distance_to(const Vec3& o) const { return (*this - o).length(); }
    // Zero stays zero.
    Vec3 normalized() const {
        const double l = length();
        return l > 1e-12 ? *this * (1.0 / l) : Vec3{};
    }
    // This vector without its part along the unit vector `n`.
    Vec3 slide(const Vec3& n) const { return *this - n * dot(n); }
    Vec3 flat() const { return {x, 0.0, z}; }
    bool finite() const { return std::isfinite(x) && std::isfinite(y) && std::isfinite(z); }
};

constexpr Vec3 kUp{0.0, 1.0, 0.0};

inline Vec3 mix(const Vec3& a, const Vec3& b, double t) { return a + (b - a) * t; }

struct Quat {
    double x = 0.0, y = 0.0, z = 0.0, w = 1.0;

    static Quat about(const Vec3& unit_axis, double angle) {
        const double s = std::sin(angle * 0.5);
        return {unit_axis.x * s, unit_axis.y * s, unit_axis.z * s, std::cos(angle * 0.5)};
    }
    // Turned so that -Z points along `ahead` and +Y as near `up` as it can.
    static Quat facing(const Vec3& ahead, const Vec3& up);

    Quat operator*(const Quat& o) const {
        return {w * o.x + x * o.w + y * o.z - z * o.y, w * o.y - x * o.z + y * o.w + z * o.x,
                w * o.z + x * o.y - y * o.x + z * o.w, w * o.w - x * o.x - y * o.y - z * o.z};
    }
    Quat inverse() const { return {-x, -y, -z, w}; }
    double dot(const Quat& o) const { return x * o.x + y * o.y + z * o.z + w * o.w; }
    Quat normalized() const {
        const double l = std::sqrt(dot(*this));
        return l > 1e-12 ? Quat{x / l, y / l, z / l, w / l} : Quat{};
    }
    Vec3 rotate(const Vec3& v) const {
        const Vec3 q{x, y, z};
        const Vec3 t = q.cross(v) * 2.0;
        return v + t * w + q.cross(t);
    }
    Vec3 right() const { return rotate({1.0, 0.0, 0.0}); }
    Vec3 up() const { return rotate({0.0, 1.0, 0.0}); }
    Vec3 forward() const { return rotate({0.0, 0.0, -1.0}); }
};

// Shortest-way spherical blend.
Quat slerp(const Quat& a, const Quat& b, double t);

struct Transform {
    Vec3 origin;
    Quat rotation;

    Vec3 apply(const Vec3& local) const { return origin + rotation.rotate(local); }
    Vec3 to_local(const Vec3& world) const { return rotation.inverse().rotate(world - origin); }
    Transform operator*(const Transform& o) const { return {apply(o.origin), (rotation * o.rotation).normalized()}; }
    Transform inverse() const {
        const Quat r = rotation.inverse();
        return {r.rotate(-origin), r};
    }
    Transform moved(const Vec3& by) const { return {origin + by, rotation}; }
};

// Angle that turns `from` onto `to`, positive counterclockwise about `axis`.
inline double signed_angle(const Vec3& from, const Vec3& to, const Vec3& axis) {
    const Vec3 c = from.cross(to);
    const double angle = std::atan2(c.length(), from.dot(to));
    return c.dot(axis) < 0.0 ? -angle : angle;
}

}  // namespace dh::game
