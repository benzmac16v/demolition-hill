// SPDX-License-Identifier: GPL-3.0-or-later
#include "crush_node.hpp"

#include <cmath>

#include <godot_cpp/core/class_db.hpp>

#include "dh/damage/crush.hpp"

using namespace godot;

namespace dh {

namespace {

static_assert(sizeof(Vector3) == sizeof(damage::Float3), "Vector3 must be three floats");

damage::Float3 f3(const Vector3& v) { return {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)}; }

damage::CrushHit make_hit(const Vector3& point, const Vector3& direction, double depth, double radius, int seed) {
    damage::CrushHit hit;
    hit.point = f3(point);
    hit.direction = f3(direction);
    hit.depth = depth;
    hit.radius = radius;
    hit.seed = static_cast<std::uint32_t>(seed);
    return hit;
}

}  // namespace

PackedVector3Array DHCrush::crush(const PackedVector3Array& current, const PackedVector3Array& original,
                                  const Vector3& point, const Vector3& direction, double depth, double radius,
                                  int seed, double half_length) {
    PackedVector3Array out = current;
    if (original.size() != current.size() || current.is_empty()) {
        return out;
    }
    damage::CrushParams params;
    params.half_length = half_length > 0.5 ? half_length : 2.7;
    auto* v = reinterpret_cast<damage::Float3*>(out.ptrw());
    const auto* o = reinterpret_cast<const damage::Float3*>(original.ptr());
    const double moved = damage::apply_crush(v, o, static_cast<std::size_t>(out.size()),
                                             make_hit(point, direction, depth, radius, seed), params);
    return moved > 0.0 ? out : PackedVector3Array();
}

PackedColorArray DHCrush::break_colors(const PackedVector3Array& vertices, const PackedColorArray& colors,
                                       const Vector3& point, const Vector3& direction, double depth,
                                       double radius, double threshold) {
    PackedColorArray out = colors;
    const damage::CrushHit hit = make_hit(point, direction, depth, radius, 1);
    const int64_t count = std::min(vertices.size(), colors.size());
    for (int64_t i = 0; i < count; ++i) {
        if (damage::crush_weight(f3(vertices[i]), hit) > threshold) {
            Color c = out[i];
            c.a = 0.0f;
            out.set(i, c);
        }
    }
    return out;
}

PackedVector3Array DHCrush::normals(const PackedVector3Array& vertices, const PackedInt32Array& indices) {
    PackedVector3Array out;
    out.resize(vertices.size());
    if (vertices.is_empty()) {
        return out;
    }
    damage::compute_normals(reinterpret_cast<const damage::Float3*>(vertices.ptr()),
                            static_cast<std::size_t>(vertices.size()), indices.is_empty() ? nullptr : indices.ptr(),
                            static_cast<std::size_t>(indices.size()), true,
                            reinterpret_cast<damage::Float3*>(out.ptrw()));
    return out;
}

PackedFloat32Array DHCrush::align_tangents(const PackedFloat32Array& tangents, const PackedVector3Array& normals) {
    PackedFloat32Array out = tangents;
    const int64_t count = std::min(tangents.size() / 4, normals.size());
    float* t = out.ptrw();
    for (int64_t i = 0; i < count; ++i) {
        const Vector3 n = normals[i];
        Vector3 tangent(t[i * 4], t[i * 4 + 1], t[i * 4 + 2]);
        tangent = tangent - n * n.dot(tangent);
        if (tangent.length_squared() < 1e-8f) {
            tangent = n.cross(std::fabs(n.y) < 0.9f ? Vector3(0, 1, 0) : Vector3(1, 0, 0));
        }
        tangent.normalize();
        t[i * 4] = tangent.x;
        t[i * 4 + 1] = tangent.y;
        t[i * 4 + 2] = tangent.z;
    }
    return out;
}

void DHCrush::_bind_methods() {
    ClassDB::bind_static_method("DHCrush",
                                D_METHOD("crush", "current", "original", "point", "direction", "depth", "radius",
                                         "seed", "half_length"),
                                &DHCrush::crush);
    ClassDB::bind_static_method(
        "DHCrush", D_METHOD("break_colors", "vertices", "colors", "point", "direction", "depth", "radius", "threshold"),
        &DHCrush::break_colors);
    ClassDB::bind_static_method("DHCrush", D_METHOD("normals", "vertices", "indices"), &DHCrush::normals);
    ClassDB::bind_static_method("DHCrush", D_METHOD("align_tangents", "tangents", "normals"),
                                &DHCrush::align_tangents);
}

}  // namespace dh
