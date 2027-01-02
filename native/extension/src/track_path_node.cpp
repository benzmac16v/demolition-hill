// SPDX-License-Identifier: GPL-3.0-or-later
#include "track_path_node.hpp"

#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace dh {

bool DHTrackPath::set_path(const Vector2& start, double heading, const PackedFloat64Array& segments, double width,
                           double bank) {
    ERR_FAIL_COND_V(segments.size() % 2 != 0, false);
    std::vector<track::PathSegment> pieces;
    for (int64_t i = 0; i < segments.size(); i += 2) {
        pieces.push_back({segments[i], segments[i + 1]});
    }
    const bool ok = path_.set({start.x, start.y}, heading, pieces, width, bank);
    ERR_FAIL_COND_V_MSG(!ok, false, "the track doesn't close into a loop");
    return true;
}

Vector3 DHTrackPath::point(double along, double lateral) const {
    const track::Point p = path_.point(along, lateral);
    return Vector3(static_cast<real_t>(p.x), static_cast<real_t>(path_.height(along, lateral)), static_cast<real_t>(p.z));
}

Vector3 DHTrackPath::direction(double along) const {
    const track::Point d = path_.direction(along);
    return Vector3(static_cast<real_t>(d.x), 0.0f, static_cast<real_t>(d.z));
}

Vector3 DHTrackPath::normal(double along, double lateral) const {
    constexpr double kStep = 0.5;
    const Vector3 ahead = point(along + kStep, lateral) - point(along - kStep, lateral);
    const Vector3 right = point(along, lateral + kStep) - point(along, lateral - kStep);
    return right.cross(ahead).normalized();
}

Vector2 DHTrackPath::locate(const Vector3& position, double hint) const {
    const track::Spot s = path_.locate(position.x, position.z, hint);
    return Vector2(static_cast<real_t>(s.along), static_cast<real_t>(s.lateral));
}

PackedVector3Array DHTrackPath::get_sags() const {
    PackedVector3Array sags;
    for (const track::Sag& s : path_.sags()) {
        sags.push_back(Vector3(static_cast<real_t>(s.along), static_cast<real_t>(s.angle), static_cast<real_t>(s.lift)));
    }
    return sags;
}

double DHTrackPath::clearance(const Vector3& position, double along) const {
    track::Spot other;
    return path_.other_stretch(position.x, position.z, along, other);
}

void DHTrackPath::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_path", "start", "heading", "segments", "width", "bank"), &DHTrackPath::set_path);
    ClassDB::bind_method(D_METHOD("get_lap_length"), &DHTrackPath::get_lap_length);
    ClassDB::bind_method(D_METHOD("point", "along", "lateral"), &DHTrackPath::point);
    ClassDB::bind_method(D_METHOD("direction", "along"), &DHTrackPath::direction);
    ClassDB::bind_method(D_METHOD("normal", "along", "lateral"), &DHTrackPath::normal);
    ClassDB::bind_method(D_METHOD("curvature", "along"), &DHTrackPath::curvature);
    ClassDB::bind_method(D_METHOD("bank", "along"), &DHTrackPath::bank);
    ClassDB::bind_method(D_METHOD("lift", "along"), &DHTrackPath::lift);
    ClassDB::bind_method(D_METHOD("get_sags"), &DHTrackPath::get_sags);
    ClassDB::bind_method(D_METHOD("locate", "position", "hint"), &DHTrackPath::locate, DEFVAL(-1.0));
    ClassDB::bind_method(D_METHOD("clearance", "position", "along"), &DHTrackPath::clearance);
    ClassDB::bind_method(D_METHOD("encloses", "position"), &DHTrackPath::encloses);
    ClassDB::bind_method(D_METHOD("distance_to_turn", "along"), &DHTrackPath::distance_to_turn);
    ClassDB::bind_method(D_METHOD("speed_limit", "along", "lateral", "grip", "braking"), &DHTrackPath::speed_limit);
}

}  // namespace dh
