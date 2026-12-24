// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "dh/vehicle/surface.hpp"
#include "track_path_node.hpp"

namespace dh {

// Where the grip is on a circuit. Set as "dh_ground_map" metadata on the
// ground body; DHVehicle then asks it what each wheel stands on. Positions
// are in the body's own space.
class DHGroundMap : public godot::RefCounted {
    GDCLASS(DHGroundMap, godot::RefCounted)

public:
    enum Kind { CLAY, PAVED, SNOW };

    void set_path(const godot::Ref<DHTrackPath>& path);
    void set_kind(int kind);
    // `center`, `half_width` and `fade` in metres (see dh::vehicle::GroundMap).
    void set_groove(double center, double half_width, double fade);
    // Dampness 0..1, `columns` values from inner to outer wall per row.
    void set_damp_map(const godot::PackedFloat32Array& values, int columns);

    int get_surface(const godot::Vector3& position) const;
    double get_friction(const godot::Vector3& position, int tires = 0, double speed = 0.0) const;

    const vehicle::GroundMap& ground() const { return ground_; }

protected:
    static void _bind_methods();

private:
    vehicle::GroundMap ground_;
};

}  // namespace dh

VARIANT_ENUM_CAST(dh::DHGroundMap::Kind);
