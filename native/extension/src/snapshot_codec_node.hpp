// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

namespace dh {

// Script access to dh::net's compact body encoding (see snapshot_codec.hpp).
// Per body: position, rotation (x, y, z, w in `rotations`), linear and
// angular velocity, and 6 caller-defined bytes in `extras`.
class DHSnapshotCodec : public godot::RefCounted {
    GDCLASS(DHSnapshotCodec, godot::RefCounted)

public:
    static godot::PackedByteArray encode(const godot::PackedVector3Array& positions,
                                         const godot::PackedFloat32Array& rotations,
                                         const godot::PackedVector3Array& linear,
                                         const godot::PackedVector3Array& angular,
                                         const godot::PackedByteArray& extras);
    // Returns {positions, rotations, linear, angular, extras}, or an empty
    // Dictionary if the bytes are malformed.
    static godot::Dictionary decode(const godot::PackedByteArray& bytes);
    static int body_size();

protected:
    static void _bind_methods();
};

}  // namespace dh
