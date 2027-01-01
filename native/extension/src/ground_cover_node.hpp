// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include "dh/track/ground_cover.hpp"
#include "track_path_node.hpp"

namespace dh {

// Finds where the grass and weeds of PhotoCover stand (see dh::track::GroundCover).
class DHGroundCover : public godot::RefCounted {
    GDCLASS(DHGroundCover, godot::RefCounted)

public:
    bool set_noise(const godot::PackedByteArray& pixels);
    void set_track(const godot::Ref<DHTrackPath>& path, double reach);
    bool set_trodden(const godot::PackedByteArray& rgb, const godot::Vector2i& size, const godot::Vector2& corner,
                     double pixel);
    void cover(const godot::Vector2i& square) { cover_.cover(square.x, square.y); }
    // A point on the ground with how worn it is there in w, infinite where
    // nothing grows.
    godot::Vector4 rooted(const godot::Vector3& at, double chance) const;
    double unmown(const godot::Vector2& flat, double beyond) const { return cover_.unmown(flat.x, flat.y, beyond); }
    // A Kind, KINDS for none.
    int herb_at(const godot::Vector2& flat, double worn, double beyond, double wild, double chance) const {
        return cover_.herb(flat.x, flat.y, worn, beyond, wild, chance);
    }
    // Beds of {kind, middle, buffer}.
    godot::TypedArray<godot::Dictionary> grow(const godot::Rect2& area, double piece, bool snowy) const;

protected:
    static void _bind_methods();

private:
    track::GroundCover cover_;
};

}  // namespace dh
