// SPDX-License-Identifier: GPL-3.0-or-later
#include "crush_node.hpp"

#include <cmath>
#include <vector>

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

namespace {

using Bend = double (*)(damage::Float3*, const damage::Float3*, std::size_t, const damage::CrushHit&,
                        const damage::CrushParams&);

// Empty if the hit moved nothing.
PackedVector3Array bent(Bend bend, const PackedVector3Array& current, const PackedVector3Array& original,
                        const damage::CrushHit& hit, double half_length) {
    PackedVector3Array out = current;
    if (original.size() != current.size() || current.is_empty()) {
        return out;
    }
    damage::CrushParams params;
    params.half_length = half_length > 0.5 ? half_length : 2.7;
    auto* v = reinterpret_cast<damage::Float3*>(out.ptrw());
    const auto* o = reinterpret_cast<const damage::Float3*>(original.ptr());
    return bend(v, o, static_cast<std::size_t>(out.size()), hit, params) > 0.0 ? out : PackedVector3Array();
}

}  // namespace

PackedVector3Array DHCrush::crush(const PackedVector3Array& current, const PackedVector3Array& original,
                                  const Vector3& point, const Vector3& direction, double depth, double radius,
                                  int seed, double half_length) {
    return bent(damage::apply_crush, current, original, make_hit(point, direction, depth, radius, seed), half_length);
}

PackedVector3Array DHCrush::fold(const PackedVector3Array& current, const PackedVector3Array& original,
                                 const Vector3& point, const Vector3& direction, double depth, double radius,
                                 int seed, double half_length) {
    return bent(damage::apply_fold, current, original, make_hit(point, direction, depth, radius, seed), half_length);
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

PackedVector3Array DHCrush::give(const PackedVector3Array& before, const PackedVector3Array& crushed,
                                 const PackedFloat32Array& weights) {
    ERR_FAIL_COND_V(before.size() != crushed.size() || before.size() != weights.size(), before);
    PackedVector3Array out = before;
    Vector3* to = out.ptrw();
    const Vector3* from = crushed.ptr();
    const float* weight = weights.ptr();
    for (int64_t i = 0; i < out.size(); ++i) {
        to[i] += (from[i] - to[i]) * weight[i];
    }
    return out;
}

namespace {

// A part's vertices in the car's space.
std::vector<damage::Float3> in_car(const PackedVector3Array& vertices, const Transform3D& to_car) {
    std::vector<damage::Float3> out;
    out.reserve(static_cast<std::size_t>(vertices.size()));
    for (const Vector3& v : vertices) {
        out.push_back(f3(to_car.xform(v)));
    }
    return out;
}

bool usable(const PackedVector3Array& current, const PackedVector3Array& original, const PackedFloat32Array& strips,
            const Vector2& half) {
    return current.size() == original.size() && strips.size() == static_cast<int64_t>(damage::OutlineFit{}.size()) &&
           half.is_finite() && half.x > 0.1f && half.y > 0.1f;
}

damage::OutlineFit strips_of(const PackedFloat32Array& values) {
    damage::OutlineFit out{};
    for (std::size_t i = 0; i < out.size(); ++i) {
        out[i] = static_cast<double>(values[static_cast<int64_t>(i)]);
    }
    return out;
}

}  // namespace

PackedFloat32Array DHCrush::fit_outline(const PackedVector3Array& current, const PackedVector3Array& original,
                                        const Transform3D& to_car, const PackedFloat32Array& dents, const Vector2& half,
                                        double slack) {
    PackedFloat32Array out;
    ERR_FAIL_COND_V(!usable(current, original, dents, half), out);
    const auto now = in_car(current, to_car);
    const auto before = in_car(original, to_car);
    for (const double share : damage::fit_outline(now.data(), before.data(), now.size(), strips_of(dents),
                                                  static_cast<double>(half.y), static_cast<double>(half.x), slack)) {
        out.push_back(static_cast<float>(share));
    }
    return out;
}

PackedVector3Array DHCrush::apply_fit(const PackedVector3Array& current, const PackedVector3Array& original,
                                      const Transform3D& to_car, const PackedFloat32Array& fit,
                                      const PackedFloat32Array& depths, const Vector2& half) {
    ERR_FAIL_COND_V(!usable(current, original, fit, half) || depths.size() != fit.size(), current);
    auto now = in_car(current, to_car);
    const auto before = in_car(original, to_car);
    damage::apply_fit(now.data(), before.data(), now.size(), strips_of(fit), strips_of(depths),
                      static_cast<double>(half.y), static_cast<double>(half.x));
    const Transform3D back = to_car.affine_inverse();
    PackedVector3Array out = current;
    Vector3* v = out.ptrw();
    for (std::size_t i = 0; i < now.size(); ++i) {
        v[i] = back.xform(Vector3(now[i].x, now[i].y, now[i].z));
    }
    return out;
}

PackedVector3Array DHCrush::hold_near(const PackedVector3Array& current, const PackedVector3Array& original, double most) {
    ERR_FAIL_COND_V(current.size() != original.size(), original);
    PackedVector3Array out = current;
    const std::size_t strays =
        damage::hold_near(reinterpret_cast<damage::Float3*>(out.ptrw()),
                          reinterpret_cast<const damage::Float3*>(original.ptr()), static_cast<std::size_t>(out.size()), most);
    return strays > 0 ? out : PackedVector3Array();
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

PackedFloat32Array DHCrush::scrape(const PackedFloat32Array& wear, const PackedVector3Array& vertices,
                                   const PackedVector3Array& normals, const Vector3& point, const Vector3& direction,
                                   double length, double width, double amount) {
    PackedFloat32Array out = wear;
    if (out.size() != vertices.size() || normals.size() != vertices.size() || vertices.is_empty()) {
        return out;
    }
    damage::ScrapeHit hit;
    hit.point = f3(point);
    hit.direction = f3(direction);
    hit.length = length;
    hit.width = width;
    hit.amount = amount;
    damage::apply_scrape(out.ptrw(), reinterpret_cast<const damage::Float3*>(vertices.ptr()),
                         reinterpret_cast<const damage::Float3*>(normals.ptr()),
                         static_cast<std::size_t>(vertices.size()), hit);
    return out;
}

PackedByteArray DHCrush::damage_mask(const PackedVector3Array& normals, const PackedVector3Array& original_normals,
                                     const PackedFloat32Array& wear, double bend_scale) {
    PackedByteArray out;
    if (original_normals.size() != normals.size()) {
        return out;
    }
    out.resize(normals.size() * 4);
    if (normals.is_empty()) {
        return out;
    }
    const float* scrape = wear.size() == normals.size() ? wear.ptr() : nullptr;
    damage::pack_damage_mask(reinterpret_cast<const damage::Float3*>(normals.ptr()),
                             reinterpret_cast<const damage::Float3*>(original_normals.ptr()), scrape,
                             static_cast<std::size_t>(normals.size()), bend_scale, out.ptrw());
    return out;
}

PackedVector3Array DHCrush::picked(const PackedVector3Array& vertices, const PackedInt32Array& which,
                                   const Transform3D& to_car) {
    PackedVector3Array out;
    out.resize(which.size());
    Vector3* to = out.ptrw();
    const Vector3* from = vertices.ptr();
    const std::int32_t* place = which.ptr();
    for (int64_t i = 0; i < which.size(); ++i) {
        ERR_FAIL_INDEX_V(place[i], vertices.size(), PackedVector3Array());
        to[i] = to_car.xform(from[place[i]]);
    }
    return out;
}

PackedInt32Array DHCrush::shifted(const PackedInt32Array& indices, int by) {
    PackedInt32Array out = indices;
    std::int32_t* to = out.ptrw();
    for (int64_t i = 0; i < out.size(); ++i) {
        to[i] += by;
    }
    return out;
}

void DHCrush::_bind_methods() {
    ClassDB::bind_static_method("DHCrush", D_METHOD("picked", "vertices", "which", "to_car"), &DHCrush::picked);
    ClassDB::bind_static_method("DHCrush", D_METHOD("shifted", "indices", "by"), &DHCrush::shifted);
    ClassDB::bind_static_method("DHCrush",
                                D_METHOD("crush", "current", "original", "point", "direction", "depth", "radius",
                                         "seed", "half_length"),
                                &DHCrush::crush);
    ClassDB::bind_static_method("DHCrush",
                                D_METHOD("fold", "current", "original", "point", "direction", "depth", "radius",
                                         "seed", "half_length"),
                                &DHCrush::fold);
    ClassDB::bind_static_method(
        "DHCrush", D_METHOD("break_colors", "vertices", "colors", "point", "direction", "depth", "radius", "threshold"),
        &DHCrush::break_colors);
    ClassDB::bind_static_method("DHCrush", D_METHOD("give", "before", "crushed", "weights"), &DHCrush::give);
    ClassDB::bind_static_method(
        "DHCrush", D_METHOD("fit_outline", "current", "original", "to_car", "dents", "half", "slack"), &DHCrush::fit_outline);
    ClassDB::bind_static_method("DHCrush", D_METHOD("apply_fit", "current", "original", "to_car", "fit", "depths", "half"),
                                &DHCrush::apply_fit);
    ClassDB::bind_static_method("DHCrush", D_METHOD("hold_near", "current", "original", "most"), &DHCrush::hold_near);
    ClassDB::bind_static_method("DHCrush", D_METHOD("normals", "vertices", "indices"), &DHCrush::normals);
    ClassDB::bind_static_method("DHCrush",
                                D_METHOD("scrape", "wear", "vertices", "normals", "point", "direction", "length",
                                         "width", "amount"),
                                &DHCrush::scrape);
    ClassDB::bind_static_method("DHCrush", D_METHOD("damage_mask", "normals", "original_normals", "wear", "bend_scale"),
                                &DHCrush::damage_mask);
    ClassDB::bind_static_method("DHCrush", D_METHOD("align_tangents", "tangents", "normals"),
                                &DHCrush::align_tangents);
}

}  // namespace dh
