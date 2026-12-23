// SPDX-License-Identifier: GPL-3.0-or-later
#include "ray_mesh_node.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

using namespace godot;

namespace dh {

namespace {

constexpr float kClear = 0.02f;

std::uint32_t snorm16(float v) {
    return static_cast<std::uint16_t>(static_cast<std::int16_t>(std::lround(std::clamp(v, -1.0f, 1.0f) * 32767.0f)));
}

std::uint32_t unorm8(float v) { return static_cast<std::uint32_t>(std::lround(std::clamp(v, 0.0f, 1.0f) * 255.0f)); }

std::uint32_t pack_normal(const Vector3& normal) {
    const float x = static_cast<float>(normal.x);
    const float y = static_cast<float>(normal.y);
    const float z = static_cast<float>(normal.z);
    const float sum = std::fabs(x) + std::fabs(y) + std::fabs(z);
    if (!(sum > 0.0f)) {
        return snorm16(0.0f) | (snorm16(1.0f) << 16);
    }
    float u = x / sum;
    float v = y / sum;
    if (z < 0.0f) {
        const float folded = (1.0f - std::fabs(v)) * (u >= 0.0f ? 1.0f : -1.0f);
        v = (1.0f - std::fabs(u)) * (v >= 0.0f ? 1.0f : -1.0f);
        u = folded;
    }
    return snorm16(u) | (snorm16(v) << 16);
}

}  // namespace

Array DHRayMesh::pack(const PackedVector3Array& vertices, const PackedInt32Array& indices,
                      const PackedColorArray& colors, bool drop_clear) {
    const int64_t corners = indices.is_empty() ? vertices.size() : indices.size();
    const bool colored = colors.size() == vertices.size();
    PackedByteArray index_bytes;
    PackedByteArray triangle_bytes;
    index_bytes.resize(corners / 3 * 12);
    triangle_bytes.resize(corners / 3 * 8);
    auto* index_out = reinterpret_cast<std::uint32_t*>(index_bytes.ptrw());
    auto* triangle_out = reinterpret_cast<std::uint32_t*>(triangle_bytes.ptrw());
    int64_t kept = 0;
    for (int64_t i = 0; i + 2 < corners; i += 3) {
        int64_t at[3];
        bool valid = true;
        for (int64_t k = 0; k < 3; ++k) {
            at[k] = indices.is_empty() ? i + k : indices[i + k];
            valid = valid && at[k] >= 0 && at[k] < vertices.size();
        }
        if (!valid) {
            continue;
        }
        Color mean(1.0f, 1.0f, 1.0f, 1.0f);
        if (colored) {
            const Color &a = colors[at[0]], &b = colors[at[1]], &c = colors[at[2]];
            if (drop_clear && std::max({a.a, b.a, c.a}) < kClear) {
                continue;
            }
            mean = (a + b + c) * (1.0f / 3.0f);
        }
        const Vector3 origin = vertices[at[0]];
        // Clockwise is the front, as Godot draws it.
        const Vector3 normal = (vertices[at[2]] - origin).cross(vertices[at[1]] - origin);
        for (int64_t k = 0; k < 3; ++k) {
            index_out[kept * 3 + k] = static_cast<std::uint32_t>(at[k]);
        }
        triangle_out[kept * 2] = pack_normal(normal);
        triangle_out[kept * 2 + 1] =
            unorm8(mean.r) | (unorm8(mean.g) << 8) | (unorm8(mean.b) << 16) | (unorm8(mean.a) << 24);
        ++kept;
    }
    index_bytes.resize(kept * 12);
    triangle_bytes.resize(kept * 8);
    return Array::make(index_bytes, triangle_bytes);
}

void DHRayMesh::_bind_methods() {
    ClassDB::bind_static_method("DHRayMesh", D_METHOD("pack", "vertices", "indices", "colors", "drop_clear"),
                                &DHRayMesh::pack);
}

}  // namespace dh
