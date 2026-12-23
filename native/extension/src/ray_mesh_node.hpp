// SPDX-License-Identifier: GPL-3.0-or-later
// DHRayMesh: turns a mesh surface's arrays into what the ray traced lighting
// needs to know about each triangle (see scripts/render/ray_scene.gd).
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace dh {

class DHRayMesh : public godot::Object {
    GDCLASS(DHRayMesh, godot::Object)

public:
    // Returns [indices, triangles]: 32-bit indices, and 8 bytes a triangle
    // (its normal as two snorm16 on an octahedron, its mean colour as RGBA8).
    // Triangles that are clear all over (vertex alpha 0) are left out when
    // `drop_clear` is set. Empty `indices` means a plain triangle list.
    static godot::Array pack(const godot::PackedVector3Array& vertices, const godot::PackedInt32Array& indices,
                             const godot::PackedColorArray& colors, bool drop_clear);

protected:
    static void _bind_methods();
};

}  // namespace dh
