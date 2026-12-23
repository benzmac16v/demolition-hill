// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/math.hpp"

namespace dh::game {

Quat Quat::facing(const Vec3& ahead, const Vec3& up) {
    const Vec3 back = -ahead.normalized();
    Vec3 side = up.cross(back).normalized();
    if (side.length() < 0.5) {  // looking straight up or down
        side = Vec3{1.0, 0.0, 0.0};
    }
    const Vec3 top = back.cross(side);
    // Rotation matrix with columns side, top, back, turned into a quaternion.
    const double trace = side.x + top.y + back.z;
    Quat q;
    if (trace > 0.0) {
        const double s = std::sqrt(trace + 1.0) * 2.0;
        q = {(top.z - back.y) / s, (back.x - side.z) / s, (side.y - top.x) / s, 0.25 * s};
    } else if (side.x > top.y && side.x > back.z) {
        const double s = std::sqrt(1.0 + side.x - top.y - back.z) * 2.0;
        q = {0.25 * s, (top.x + side.y) / s, (back.x + side.z) / s, (top.z - back.y) / s};
    } else if (top.y > back.z) {
        const double s = std::sqrt(1.0 + top.y - side.x - back.z) * 2.0;
        q = {(top.x + side.y) / s, 0.25 * s, (back.y + top.z) / s, (back.x - side.z) / s};
    } else {
        const double s = std::sqrt(1.0 + back.z - side.x - top.y) * 2.0;
        q = {(back.x + side.z) / s, (back.y + top.z) / s, 0.25 * s, (side.y - top.x) / s};
    }
    return q.normalized();
}

Quat slerp(const Quat& a, const Quat& b, double t) {
    double cosine = a.dot(b);
    Quat end = b;
    if (cosine < 0.0) {
        cosine = -cosine;
        end = {-b.x, -b.y, -b.z, -b.w};
    }
    double wa = 1.0 - t;
    double wb = t;
    if (cosine < 0.9995) {
        const double angle = std::acos(cosine);
        const double s = std::sin(angle);
        wa = std::sin(wa * angle) / s;
        wb = std::sin(wb * angle) / s;
    }
    return Quat{a.x * wa + end.x * wb, a.y * wa + end.y * wb, a.z * wa + end.z * wb, a.w * wa + end.w * wb}.normalized();
}

}  // namespace dh::game
