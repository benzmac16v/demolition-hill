// SPDX-License-Identifier: GPL-3.0-or-later
#include "ground_map.hpp"

#include <algorithm>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace dh {

void DHGroundMap::set_path(const Ref<DHTrackPath>& path) {
    ERR_FAIL_COND(path.is_null());
    ground_.path = path->path();
}

void DHGroundMap::set_kind(int kind) {
    switch (kind) {
        case CLAY: ground_.kind = vehicle::clay_ground(); break;
        case PAVED: ground_.kind = vehicle::paved_ground(); break;
        case SNOW: ground_.kind = vehicle::snow_ground(); break;
        default: ERR_FAIL_MSG("unknown ground kind");
    }
}

void DHGroundMap::set_groove(double center, double half_width, double fade) {
    ERR_FAIL_COND(!(half_width >= 0.0) || !(fade >= 0.0));
    ground_.groove_center = center;
    ground_.groove_half_width = half_width;
    ground_.groove_fade = fade;
}

void DHGroundMap::set_damp_map(const PackedFloat32Array& values, int columns) {
    ERR_FAIL_COND(columns < 1 || values.size() % columns != 0);
    ground_.damp.assign(values.ptr(), values.ptr() + values.size());
    for (float& v : ground_.damp) {
        v = v >= 0.0f ? std::min(v, 1.0f) : 0.0f;  // also clears NaN
    }
    ground_.damp_columns = columns;
    ground_.damp_rows = static_cast<int>(values.size() / columns);
}

int DHGroundMap::get_surface(const Vector3& position) const {
    return ground_.sample(position.x, position.z).surface;
}

double DHGroundMap::get_friction(const Vector3& position) const {
    return ground_.sample(position.x, position.z).grip.mu;
}

void DHGroundMap::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_path", "path"), &DHGroundMap::set_path);
    ClassDB::bind_method(D_METHOD("set_kind", "kind"), &DHGroundMap::set_kind);
    ClassDB::bind_method(D_METHOD("set_groove", "center", "half_width", "fade"), &DHGroundMap::set_groove);
    ClassDB::bind_method(D_METHOD("set_damp_map", "values", "columns"), &DHGroundMap::set_damp_map);
    ClassDB::bind_method(D_METHOD("get_surface", "position"), &DHGroundMap::get_surface);
    ClassDB::bind_method(D_METHOD("get_friction", "position"), &DHGroundMap::get_friction);
    BIND_ENUM_CONSTANT(CLAY);
    BIND_ENUM_CONSTANT(PAVED);
    BIND_ENUM_CONSTANT(SNOW);
}

}  // namespace dh
