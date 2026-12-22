// SPDX-License-Identifier: GPL-3.0-or-later
#include "snapshot_codec_node.hpp"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include "dh/net/snapshot_codec.hpp"

using namespace godot;

namespace dh {

PackedByteArray DHSnapshotCodec::encode(const PackedVector3Array& positions, const PackedFloat32Array& rotations,
                                        const PackedVector3Array& linear, const PackedVector3Array& angular,
                                        const PackedByteArray& extras) {
    const int64_t n = positions.size();
    ERR_FAIL_COND_V_MSG(rotations.size() != n * 4 || linear.size() != n || angular.size() != n ||
                            extras.size() != n * 6,
                        PackedByteArray(), "DHSnapshotCodec.encode: per-body arrays must match");
    ERR_FAIL_COND_V_MSG(n > static_cast<int64_t>(net::kMaxBodies), PackedByteArray(),
                        "DHSnapshotCodec.encode: too many bodies");
    std::vector<net::BodyState> bodies(static_cast<std::size_t>(n));
    for (int64_t i = 0; i < n; ++i) {
        net::BodyState& b = bodies[static_cast<std::size_t>(i)];
        b.position = {positions[i].x, positions[i].y, positions[i].z};
        b.rotation = {rotations[i * 4], rotations[i * 4 + 1], rotations[i * 4 + 2], rotations[i * 4 + 3]};
        b.linear_velocity = {linear[i].x, linear[i].y, linear[i].z};
        b.angular_velocity = {angular[i].x, angular[i].y, angular[i].z};
        for (int64_t k = 0; k < 6; ++k) {
            b.extra[static_cast<std::size_t>(k)] = extras[i * 6 + k];
        }
    }
    const std::vector<std::uint8_t> bytes = net::encode_bodies(bodies);
    PackedByteArray out;
    out.resize(static_cast<int64_t>(bytes.size()));
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        out.set(static_cast<int64_t>(i), bytes[i]);
    }
    return out;
}

Dictionary DHSnapshotCodec::decode(const PackedByteArray& bytes) {
    const auto bodies = net::decode_bodies(bytes.ptr(), static_cast<std::size_t>(bytes.size()));
    if (!bodies.has_value()) {
        return Dictionary();
    }
    PackedVector3Array positions, linear, angular;
    PackedFloat32Array rotations;
    PackedByteArray extras;
    for (const net::BodyState& b : *bodies) {
        positions.push_back(Vector3(b.position[0], b.position[1], b.position[2]));
        for (float c : b.rotation) rotations.push_back(c);
        linear.push_back(Vector3(b.linear_velocity[0], b.linear_velocity[1], b.linear_velocity[2]));
        angular.push_back(Vector3(b.angular_velocity[0], b.angular_velocity[1], b.angular_velocity[2]));
        for (std::uint8_t e : b.extra) extras.push_back(e);
    }
    Dictionary result;
    result["positions"] = positions;
    result["rotations"] = rotations;
    result["linear"] = linear;
    result["angular"] = angular;
    result["extras"] = extras;
    return result;
}

int DHSnapshotCodec::body_size() {
    return static_cast<int>(net::kEncodedBodySize);
}

void DHSnapshotCodec::_bind_methods() {
    ClassDB::bind_static_method("DHSnapshotCodec", D_METHOD("encode", "positions", "rotations", "linear", "angular", "extras"),
                                &DHSnapshotCodec::encode);
    ClassDB::bind_static_method("DHSnapshotCodec", D_METHOD("decode", "bytes"), &DHSnapshotCodec::decode);
    ClassDB::bind_static_method("DHSnapshotCodec", D_METHOD("body_size"), &DHSnapshotCodec::body_size);
}

}  // namespace dh
