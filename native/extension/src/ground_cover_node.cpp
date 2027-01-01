// SPDX-License-Identifier: GPL-3.0-or-later
#include "ground_cover_node.hpp"

#include <algorithm>
#include <limits>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

using namespace godot;

namespace dh {

bool DHGroundCover::set_noise(const PackedByteArray& pixels) {
    const bool ok = cover_.set_noise(pixels.ptr(), static_cast<std::size_t>(pixels.size()));
    ERR_FAIL_COND_V_MSG(!ok, false, "the noise has the wrong size");
    return true;
}

void DHGroundCover::set_track(const Ref<DHTrackPath>& path, double reach) {
    ERR_FAIL_COND(path.is_null());
    cover_.set_track(path->path(), reach);
}

bool DHGroundCover::set_trodden(const PackedByteArray& rgb, const Vector2i& size, const Vector2& corner, double pixel) {
    const bool ok =
        cover_.set_trodden(rgb.ptr(), static_cast<std::size_t>(rgb.size()), size.x, size.y, corner.x, corner.y, pixel);
    ERR_FAIL_COND_V_MSG(!ok, false, "the plan has the wrong size");
    return true;
}

Vector4 DHGroundCover::rooted(const Vector3& at, double chance) const {
    const auto root = cover_.root(at.x, at.z, chance);
    if (!root) {
        return Vector4(0.0f, 0.0f, 0.0f, std::numeric_limits<real_t>::infinity());
    }
    return Vector4(at.x, static_cast<real_t>(root->height), at.z, static_cast<real_t>(root->worn));
}

TypedArray<Dictionary> DHGroundCover::grow(const Rect2& area, double piece, bool snowy) const {
    TypedArray<Dictionary> out;
    for (const track::GroundCover::Bed& bed :
         cover_.grow({area.position.x, area.position.y, area.size.x, area.size.y}, piece, snowy)) {
        PackedFloat32Array buffer;
        buffer.resize(static_cast<int64_t>(bed.plants.size()));
        std::copy(bed.plants.begin(), bed.plants.end(), buffer.ptrw());
        Dictionary one;
        one["kind"] = static_cast<int>(bed.kind);
        one["middle"] = Vector3(static_cast<real_t>(bed.x), 0.0f, static_cast<real_t>(bed.z));
        one["buffer"] = buffer;
        out.push_back(one);
    }
    return out;
}

void DHGroundCover::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_noise", "pixels"), &DHGroundCover::set_noise);
    ClassDB::bind_method(D_METHOD("set_track", "path", "reach"), &DHGroundCover::set_track);
    ClassDB::bind_method(D_METHOD("set_trodden", "rgb", "size", "corner", "pixel"), &DHGroundCover::set_trodden);
    ClassDB::bind_method(D_METHOD("cover", "square"), &DHGroundCover::cover);
    ClassDB::bind_method(D_METHOD("rooted", "at", "chance"), &DHGroundCover::rooted);
    ClassDB::bind_method(D_METHOD("unmown", "flat", "beyond"), &DHGroundCover::unmown);
    ClassDB::bind_method(D_METHOD("herb_at", "flat", "worn", "beyond", "wild", "chance"), &DHGroundCover::herb_at);
    ClassDB::bind_method(D_METHOD("grow", "area", "piece", "snowy"), &DHGroundCover::grow);
}

}  // namespace dh
