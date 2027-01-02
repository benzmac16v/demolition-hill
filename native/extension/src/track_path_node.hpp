// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "dh/track/track_path.hpp"

namespace dh {

// The shape of a circuit (see dh::track::TrackPath), in the track's space.
// Spots on it are Vector2(metres along the lap, metres right of the centreline).
// Sags are Vector3(metres along the lap, rad the slope turned, m raised).
class DHTrackPath : public godot::RefCounted {
    GDCLASS(DHTrackPath, godot::RefCounted)

public:
    // `segments` is length, curvature, length, curvature...
    bool set_path(const godot::Vector2& start, double heading, const godot::PackedFloat64Array& segments, double width,
                  double bank);
    double get_lap_length() const { return path_.lap(); }
    godot::Vector3 point(double along, double lateral) const;
    godot::Vector3 direction(double along) const;
    godot::Vector3 normal(double along, double lateral) const;
    double curvature(double along) const { return path_.curvature(along); }
    double bank(double along) const { return path_.bank(along); }
    double lift(double along) const { return path_.lift(along); }
    godot::PackedVector3Array get_sags() const;
    godot::Vector2 locate(const godot::Vector3& position, double hint) const;
    double clearance(const godot::Vector3& position, double along) const;
    bool encloses(const godot::Vector3& position) const { return path_.encloses(position.x, position.z); }
    double distance_to_turn(double along) const { return path_.distance_to_turn(along); }
    double speed_limit(double along, double lateral, double grip, double braking) const {
        return path_.speed_limit(along, lateral, grip, braking);
    }

    const track::TrackPath& path() const { return path_; }

protected:
    static void _bind_methods();

private:
    track::TrackPath path_;
};

}  // namespace dh
