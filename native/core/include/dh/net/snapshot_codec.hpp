// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <vector>

namespace dh::net {

// One rigid body as the host sees it, for replication.
struct BodyState {
    std::array<float, 3> position{};          // m, world
    std::array<float, 4> rotation{0, 0, 0, 1};  // unit quaternion x, y, z, w
    std::array<float, 3> linear_velocity{};   // m/s
    std::array<float, 3> angular_velocity{};  // rad/s
    std::array<std::uint8_t, 6> extra{};      // caller-defined (wheel visuals, flags)
};

// Bytes per encoded body.
constexpr std::size_t kEncodedBodySize = 6 + 4 + 6 + 6 + 6;
// Positions are stored as signed 16-bit at this resolution: +-256 m at ~7.8 mm.
constexpr float kPositionScale = 128.0f;
constexpr float kPositionLimit = 255.99f;
// Snapshot sanity limit so a hostile packet can't make us allocate much.
constexpr std::size_t kMaxBodies = 64;

// Little-endian, bounds-checked writer/reader. The reader never reads past
// its buffer; a short or malformed packet makes it report failure.
class ByteWriter {
public:
    void u8(std::uint8_t v) { bytes_.push_back(v); }
    void u16(std::uint16_t v);
    void u32(std::uint32_t v);
    void f32(float v);
    const std::vector<std::uint8_t>& bytes() const { return bytes_; }

private:
    std::vector<std::uint8_t> bytes_;
};

class ByteReader {
public:
    ByteReader(const std::uint8_t* data, std::size_t size) : data_(data), size_(size) {}
    bool u8(std::uint8_t& v);
    bool u16(std::uint16_t& v);
    bool u32(std::uint32_t& v);
    bool f32(float& v);
    std::size_t remaining() const { return size_ - pos_; }

private:
    const std::uint8_t* data_;
    std::size_t size_;
    std::size_t pos_ = 0;
};

// IEEE 754 half precision (round to nearest, saturating to +-65504).
std::uint16_t float_to_half(float value);
float half_to_float(std::uint16_t half);

// Smallest-three quaternion: 2 bits for the dropped component, 3 x 10 bits.
std::uint32_t pack_quaternion(const std::array<float, 4>& q);
std::array<float, 4> unpack_quaternion(std::uint32_t packed);

void encode_body(const BodyState& body, ByteWriter& out);
bool decode_body(ByteReader& in, BodyState& body);

// A list of bodies: u8 count, then each body.
std::vector<std::uint8_t> encode_bodies(const std::vector<BodyState>& bodies);
// nullopt on any malformed input (wrong size, too many bodies, NaNs).
std::optional<std::vector<BodyState>> decode_bodies(const std::uint8_t* data, std::size_t size);

}  // namespace dh::net
