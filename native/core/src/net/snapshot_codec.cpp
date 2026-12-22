// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/net/snapshot_codec.hpp"
#include <algorithm>
#include <cmath>
#include <cstring>

namespace dh::net {

void ByteWriter::u16(std::uint16_t v) {
    u8(static_cast<std::uint8_t>(v & 0xFFu));
    u8(static_cast<std::uint8_t>(v >> 8));
}

void ByteWriter::u32(std::uint32_t v) {
    u16(static_cast<std::uint16_t>(v & 0xFFFFu));
    u16(static_cast<std::uint16_t>(v >> 16));
}

void ByteWriter::f32(float v) {
    std::uint32_t bits = 0;
    std::memcpy(&bits, &v, sizeof bits);
    u32(bits);
}

bool ByteReader::u8(std::uint8_t& v) {
    if (pos_ >= size_) {
        return false;
    }
    v = data_[pos_++];
    return true;
}

bool ByteReader::u16(std::uint16_t& v) {
    std::uint8_t lo = 0, hi = 0;
    if (!u8(lo) || !u8(hi)) {
        return false;
    }
    v = static_cast<std::uint16_t>(lo | (hi << 8));
    return true;
}

bool ByteReader::u32(std::uint32_t& v) {
    std::uint16_t lo = 0, hi = 0;
    if (!u16(lo) || !u16(hi)) {
        return false;
    }
    v = static_cast<std::uint32_t>(lo) | (static_cast<std::uint32_t>(hi) << 16);
    return true;
}

bool ByteReader::f32(float& v) {
    std::uint32_t bits = 0;
    if (!u32(bits)) {
        return false;
    }
    std::memcpy(&v, &bits, sizeof v);
    return true;
}

std::uint16_t float_to_half(float value) {
    if (std::isnan(value)) {
        return 0x7E00u;
    }
    std::uint32_t bits = 0;
    std::memcpy(&bits, &value, sizeof bits);
    const std::uint16_t sign = static_cast<std::uint16_t>((bits >> 16) & 0x8000u);
    const float magnitude = std::fabs(value);
    if (magnitude >= 65504.0f) {
        return static_cast<std::uint16_t>(sign | 0x7BFFu);  // saturate
    }
    if (magnitude < 6.103515625e-05f) {  // subnormal half
        const auto mant = static_cast<std::uint16_t>(std::lround(magnitude / 5.9604644775390625e-08f));
        return static_cast<std::uint16_t>(sign | mant);
    }
    int exponent = 0;
    const float fraction = std::frexp(magnitude, &exponent);  // magnitude = fraction * 2^exponent, fraction in [0.5,1)
    auto mant = static_cast<std::uint32_t>(std::lround((fraction * 2.0f - 1.0f) * 1024.0f));
    int half_exp = exponent - 1 + 15;
    if (mant == 1024u) {  // rounding carried into the exponent
        mant = 0;
        ++half_exp;
    }
    if (half_exp >= 31) {
        return static_cast<std::uint16_t>(sign | 0x7BFFu);
    }
    return static_cast<std::uint16_t>(sign | (static_cast<std::uint32_t>(half_exp) << 10) | mant);
}

float half_to_float(std::uint16_t half) {
    const bool negative = (half & 0x8000u) != 0;
    const int exponent = (half >> 10) & 0x1F;
    const int mant = half & 0x3FF;
    float value = 0.0f;
    if (exponent == 0) {
        value = static_cast<float>(mant) * 5.9604644775390625e-08f;
    } else if (exponent == 31) {
        value = mant == 0 ? 65504.0f : 0.0f;  // never produce inf/NaN from the wire
    } else {
        value = std::ldexp(1.0f + static_cast<float>(mant) / 1024.0f, exponent - 15);
    }
    return negative ? -value : value;
}

namespace {
constexpr float kQuatRange = 0.70710678f;  // other components of a unit quat are within +-1/sqrt(2)

std::uint32_t quantize10(float v) {
    const float t = std::clamp((v / kQuatRange + 1.0f) * 0.5f, 0.0f, 1.0f);
    return static_cast<std::uint32_t>(std::lround(t * 1023.0f));
}

float dequantize10(std::uint32_t q) {
    return (static_cast<float>(q) / 1023.0f * 2.0f - 1.0f) * kQuatRange;
}

std::int16_t quantize_position(float v) {
    const float clamped = std::clamp(std::isfinite(v) ? v : 0.0f, -kPositionLimit, kPositionLimit);
    return static_cast<std::int16_t>(std::lround(clamped * kPositionScale));
}
}  // namespace

std::uint32_t pack_quaternion(const std::array<float, 4>& raw) {
    std::array<float, 4> q = raw;
    float length = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
    if (!(length > 1e-6f) || !std::isfinite(length)) {
        q = {0.0f, 0.0f, 0.0f, 1.0f};
        length = 1.0f;
    }
    std::size_t largest = 0;
    for (std::size_t i = 1; i < 4; ++i) {
        if (std::fabs(q[i]) > std::fabs(q[largest])) {
            largest = i;
        }
    }
    const float sign = q[largest] < 0.0f ? -1.0f : 1.0f;  // q and -q are the same rotation
    std::uint32_t packed = static_cast<std::uint32_t>(largest) << 30;
    int shift = 20;
    for (std::size_t i = 0; i < 4; ++i) {
        if (i == largest) {
            continue;
        }
        packed |= quantize10(q[i] / length * sign) << shift;
        shift -= 10;
    }
    return packed;
}

std::array<float, 4> unpack_quaternion(std::uint32_t packed) {
    const std::size_t largest = packed >> 30;
    std::array<float, 4> q{};
    float sum = 0.0f;
    int shift = 20;
    for (std::size_t i = 0; i < 4; ++i) {
        if (i == largest) {
            continue;
        }
        q[i] = dequantize10((packed >> shift) & 0x3FFu);
        sum += q[i] * q[i];
        shift -= 10;
    }
    q[largest] = std::sqrt(std::max(0.0f, 1.0f - sum));
    return q;
}

void encode_body(const BodyState& body, ByteWriter& out) {
    for (float p : body.position) {
        out.u16(static_cast<std::uint16_t>(quantize_position(p)));
    }
    out.u32(pack_quaternion(body.rotation));
    for (float v : body.linear_velocity) {
        out.u16(float_to_half(v));
    }
    for (float w : body.angular_velocity) {
        out.u16(float_to_half(w));
    }
    for (std::uint8_t b : body.extra) {
        out.u8(b);
    }
}

bool decode_body(ByteReader& in, BodyState& body) {
    for (float& p : body.position) {
        std::uint16_t raw = 0;
        if (!in.u16(raw)) {
            return false;
        }
        p = static_cast<float>(static_cast<std::int16_t>(raw)) / kPositionScale;
    }
    std::uint32_t quat = 0;
    if (!in.u32(quat)) {
        return false;
    }
    body.rotation = unpack_quaternion(quat);
    for (float& v : body.linear_velocity) {
        std::uint16_t raw = 0;
        if (!in.u16(raw)) {
            return false;
        }
        v = half_to_float(raw);
    }
    for (float& w : body.angular_velocity) {
        std::uint16_t raw = 0;
        if (!in.u16(raw)) {
            return false;
        }
        w = half_to_float(raw);
    }
    for (std::uint8_t& b : body.extra) {
        if (!in.u8(b)) {
            return false;
        }
    }
    return true;
}

std::vector<std::uint8_t> encode_bodies(const std::vector<BodyState>& bodies) {
    ByteWriter out;
    const std::size_t count = std::min(bodies.size(), kMaxBodies);
    out.u8(static_cast<std::uint8_t>(count));
    for (std::size_t i = 0; i < count; ++i) {
        encode_body(bodies[i], out);
    }
    return out.bytes();
}

std::optional<std::vector<BodyState>> decode_bodies(const std::uint8_t* data, std::size_t size) {
    if (data == nullptr || size == 0) {
        return std::nullopt;
    }
    ByteReader in(data, size);
    std::uint8_t count = 0;
    in.u8(count);
    if (count > kMaxBodies || in.remaining() != count * kEncodedBodySize) {
        return std::nullopt;
    }
    std::vector<BodyState> bodies(count);
    for (BodyState& body : bodies) {
        if (!decode_body(in, body)) {
            return std::nullopt;
        }
    }
    return bodies;
}

}  // namespace dh::net
