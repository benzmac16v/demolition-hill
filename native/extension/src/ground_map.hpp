// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "dh/vehicle/ruts.hpp"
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

    // Lets the ground give way under tires from here on: once it's all set.
    // Nothing happens on pavement.
    void make_ruts(bool raining);
    bool has_ruts() const { return ruts_.any(); }
    // m below the track as built; negative on what's heaped up.
    double get_rut_depth(const godot::Vector3& position) const;
    // One physics tick of wet mud sliding back.
    void settle_ruts(double delta) { ruts_.settle(delta); }
    // Guests drive on the host's ground: their own wheels don't change it.
    void set_ruts_from_host(bool from_host) { from_host_ = from_host; }

    // For drawing: depths in metres as 32-bit floats, get_rut_columns() to a
    // row, empty unless something has changed since the last call.
    godot::PackedByteArray take_rut_map();
    int get_rut_columns() const { return ruts_.columns(); }
    int get_rut_rows() const { return ruts_.rows(); }
    // Whether it's laid out from above, over `get_rut_area` (x and z), or
    // along the lap.
    bool are_ruts_from_above() const { return ruts_.from_above(); }
    godot::Rect2 get_rut_area() const;

    // Host to guests; see dh::vehicle::Ruts.
    godot::PackedByteArray tell_ruts();
    void tell_ruts_anew() { ruts_.tell_anew(); }
    bool hear_ruts(const godot::PackedByteArray& news);

    const vehicle::GroundMap& ground() const { return ground_; }
    const vehicle::Ruts& ruts() const { return ruts_; }
    // What wheels press; null if it isn't theirs to change.
    vehicle::Ruts* ruts_to_press() { return ruts_.any() && !from_host_ ? &ruts_ : nullptr; }

protected:
    static void _bind_methods();

private:
    vehicle::GroundMap ground_;
    vehicle::Ruts ruts_;
    bool from_host_ = false;
};

}  // namespace dh

VARIANT_ENUM_CAST(dh::DHGroundMap::Kind);
