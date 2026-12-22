// SPDX-License-Identifier: GPL-3.0-or-later
// DHCrush: static helpers exposing dh::damage crush deformation to GDScript.
// They work on a mesh's packed arrays in car space (see DamageVisuals).
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace dh {

class DHCrush : public godot::Object {
    GDCLASS(DHCrush, godot::Object)

public:
    // Returns `current` deformed by one hit, bounded by `original`, or an
    // empty array when the hit does not reach this mesh (nothing to rebuild).
    static godot::PackedVector3Array crush(const godot::PackedVector3Array& current,
                                           const godot::PackedVector3Array& original, const godot::Vector3& point,
                                           const godot::Vector3& direction, double depth, double radius, int seed,
                                           double half_length);
    // Copies `colors`, clearing alpha (lamp glow) where the hit pressed harder
    // than `threshold` (0..1).
    static godot::PackedColorArray break_colors(const godot::PackedVector3Array& vertices,
                                                const godot::PackedColorArray& colors, const godot::Vector3& point,
                                                const godot::Vector3& direction, double depth, double radius,
                                                double threshold);
    // Smooth normals for an indexed (or, with no indices, sequential) triangle list.
    static godot::PackedVector3Array normals(const godot::PackedVector3Array& vertices,
                                             const godot::PackedInt32Array& indices);
    // Re-orthogonalises packed tangents (4 floats each) to new normals.
    static godot::PackedFloat32Array align_tangents(const godot::PackedFloat32Array& tangents,
                                                    const godot::PackedVector3Array& normals);

protected:
    static void _bind_methods();
};

}  // namespace dh
