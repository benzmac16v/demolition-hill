// SPDX-License-Identifier: GPL-3.0-or-later
// DHCrush: static helpers exposing dh::damage crush deformation to GDScript.
// They work on a mesh's packed arrays in car space (see DamageVisuals).
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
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
    // The same, folding the metal in long rounded waves: for the modelled cars.
    static godot::PackedVector3Array fold(const godot::PackedVector3Array& current,
                                          const godot::PackedVector3Array& original, const godot::Vector3& point,
                                          const godot::Vector3& direction, double depth, double radius, int seed,
                                          double half_length);
    // Copies `colors`, clearing alpha (lamp glow) where the hit pressed harder
    // than `threshold` (0..1).
    static godot::PackedColorArray break_colors(const godot::PackedVector3Array& vertices,
                                                const godot::PackedColorArray& colors, const godot::Vector3& point,
                                                const godot::Vector3& direction, double depth, double radius,
                                                double threshold);
    // Between `before` (weight 0) and `crushed` (weight 1), vertex by vertex: for
    // things that give less than the metal round them.
    static godot::PackedVector3Array give(const godot::PackedVector3Array& before,
                                          const godot::PackedVector3Array& crushed,
                                          const godot::PackedFloat32Array& weights);
    // What a drawn body's displacements must be scaled by, strip by strip, to match
    // `dents` (metres; front, rear, left, right, five strips each), and doing it
    // to any part, no deeper than `depths` strip by strip. `half` is the car's half
    // width and length.
    static godot::PackedFloat32Array fit_outline(const godot::PackedVector3Array& current,
                                                 const godot::PackedVector3Array& original,
                                                 const godot::Transform3D& to_car, const godot::PackedFloat32Array& dents,
                                                 const godot::Vector2& half, double slack);
    static godot::PackedVector3Array apply_fit(const godot::PackedVector3Array& current,
                                               const godot::PackedVector3Array& original,
                                               const godot::Transform3D& to_car, const godot::PackedFloat32Array& fit,
                                               const godot::PackedFloat32Array& depths, const godot::Vector2& half);
    // `current` with no vertex further than `most` from its undamaged place, or
    // empty if none was.
    static godot::PackedVector3Array hold_near(const godot::PackedVector3Array& current,
                                               const godot::PackedVector3Array& original, double most);
    // Smooth normals for an indexed (or, with no indices, sequential) triangle list.
    static godot::PackedVector3Array normals(const godot::PackedVector3Array& vertices,
                                             const godot::PackedInt32Array& indices);
    // Re-orthogonalises packed tangents (4 floats each) to new normals.
    static godot::PackedFloat32Array align_tangents(const godot::PackedFloat32Array& tangents,
                                                    const godot::PackedVector3Array& normals);

    // Returns `wear` (one value per vertex) worn further by a rub; see
    // dh::damage::apply_scrape.
    static godot::PackedFloat32Array scrape(const godot::PackedFloat32Array& wear,
                                            const godot::PackedVector3Array& vertices,
                                            const godot::PackedVector3Array& normals, const godot::Vector3& point,
                                            const godot::Vector3& direction, double length, double width,
                                            double amount);
    // The paint shader's CUSTOM0 bytes (RGBA8 per vertex): R panel bend
    // (current against undamaged normals), G wear.
    static godot::PackedByteArray damage_mask(const godot::PackedVector3Array& normals,
                                              const godot::PackedVector3Array& original_normals,
                                              const godot::PackedFloat32Array& wear, double bend_scale);

    // The vertices named by `which`, moved into the car's space.
    static godot::PackedVector3Array picked(const godot::PackedVector3Array& vertices,
                                            const godot::PackedInt32Array& which, const godot::Transform3D& to_car);
    // `indices`, each `by` higher: for joining one mesh on to another.
    static godot::PackedInt32Array shifted(const godot::PackedInt32Array& indices, int by);

protected:
    static void _bind_methods();
};

}  // namespace dh
