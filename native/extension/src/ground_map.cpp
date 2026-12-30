// SPDX-License-Identifier: GPL-3.0-or-later
#include "ground_map.hpp"

#include <algorithm>
#include <cstring>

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

double DHGroundMap::get_friction(const Vector3& position, int tires, double speed) const {
    const vehicle::SurfaceGrip grip = ground_.sample(position.x, position.z, static_cast<vehicle::Tires>(tires)).grip;
    return grip.mu * vehicle::water_grip(grip, speed);
}

void DHGroundMap::make_ruts(bool raining) {
    ruts_ = vehicle::Ruts(ground_, raining);
}

double DHGroundMap::get_rut_depth(const Vector3& position) const {
    return ruts_.any() ? ruts_.under(ruts_.place(position.x, position.z).at).depth : 0.0;
}

PackedByteArray DHGroundMap::take_rut_map() {
    PackedByteArray out;
    if (ruts_.take_changed()) {
        const std::vector<float>& depths = ruts_.depths();
        out.resize(static_cast<int64_t>(depths.size() * sizeof(float)));
        std::memcpy(out.ptrw(), depths.data(), depths.size() * sizeof(float));
    }
    return out;
}

Rect2 DHGroundMap::get_rut_area() const {
    return Rect2(static_cast<real_t>(ruts_.corner().x), static_cast<real_t>(ruts_.corner().z),
                 static_cast<real_t>(ruts_.width()), static_cast<real_t>(ruts_.length()));
}

PackedByteArray DHGroundMap::tell_ruts() {
    const std::vector<std::uint8_t> news = ruts_.tell();
    PackedByteArray out;
    out.resize(static_cast<int64_t>(news.size()));
    if (!news.empty()) {
        std::memcpy(out.ptrw(), news.data(), news.size());
    }
    return out;
}

bool DHGroundMap::hear_ruts(const PackedByteArray& news) {
    return ruts_.hear(news.ptr(), static_cast<std::size_t>(news.size()));
}

void DHGroundMap::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_path", "path"), &DHGroundMap::set_path);
    ClassDB::bind_method(D_METHOD("set_kind", "kind"), &DHGroundMap::set_kind);
    ClassDB::bind_method(D_METHOD("set_groove", "center", "half_width", "fade"), &DHGroundMap::set_groove);
    ClassDB::bind_method(D_METHOD("set_damp_map", "values", "columns"), &DHGroundMap::set_damp_map);
    ClassDB::bind_method(D_METHOD("get_surface", "position"), &DHGroundMap::get_surface);
    ClassDB::bind_method(D_METHOD("get_friction", "position", "tires", "speed"), &DHGroundMap::get_friction,
                         DEFVAL(0), DEFVAL(0.0));
    ClassDB::bind_method(D_METHOD("make_ruts", "raining"), &DHGroundMap::make_ruts);
    ClassDB::bind_method(D_METHOD("has_ruts"), &DHGroundMap::has_ruts);
    ClassDB::bind_method(D_METHOD("get_rut_depth", "position"), &DHGroundMap::get_rut_depth);
    ClassDB::bind_method(D_METHOD("settle_ruts", "delta"), &DHGroundMap::settle_ruts);
    ClassDB::bind_method(D_METHOD("set_ruts_from_host", "from_host"), &DHGroundMap::set_ruts_from_host);
    ClassDB::bind_method(D_METHOD("take_rut_map"), &DHGroundMap::take_rut_map);
    ClassDB::bind_method(D_METHOD("get_rut_columns"), &DHGroundMap::get_rut_columns);
    ClassDB::bind_method(D_METHOD("get_rut_rows"), &DHGroundMap::get_rut_rows);
    ClassDB::bind_method(D_METHOD("are_ruts_from_above"), &DHGroundMap::are_ruts_from_above);
    ClassDB::bind_method(D_METHOD("get_rut_area"), &DHGroundMap::get_rut_area);
    ClassDB::bind_method(D_METHOD("tell_ruts"), &DHGroundMap::tell_ruts);
    ClassDB::bind_method(D_METHOD("tell_ruts_anew"), &DHGroundMap::tell_ruts_anew);
    ClassDB::bind_method(D_METHOD("hear_ruts", "news"), &DHGroundMap::hear_ruts);
    BIND_ENUM_CONSTANT(CLAY);
    BIND_ENUM_CONSTANT(PAVED);
    BIND_ENUM_CONSTANT(SNOW);
}

}  // namespace dh
