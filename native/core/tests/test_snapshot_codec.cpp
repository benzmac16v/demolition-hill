// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>
#include <cmath>
#include <limits>
#include <vector>
#include "dh/net/snapshot_codec.hpp"

using namespace dh::net;

namespace {

BodyState moving_car() {
    BodyState s;
    s.position = {41.25f, 0.83f, -88.5f};
    const float half = 0.6f;  // yawed ~69 degrees
    s.rotation = {0.0f, std::sin(half), 0.0f, std::cos(half)};
    s.linear_velocity = {-3.5f, 0.1f, 11.2f};
    s.angular_velocity = {0.0f, 0.35f, -0.02f};
    s.extra = {10, 20, 30, 40, 128, 3};
    return s;
}

double quaternion_angle(const std::array<float, 4>& a, const std::array<float, 4>& b) {
    const double dot = std::fabs(a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]);
    return 2.0 * std::acos(std::min(1.0, dot));
}

}  // namespace

TEST_SUITE("snapshot codec") {
    TEST_CASE("a body round-trips within quantization error") {
        // Arrange
        const BodyState original = moving_car();

        // Act
        const auto bytes = encode_bodies({original});
        const auto decoded = decode_bodies(bytes.data(), bytes.size());

        // Assert
        REQUIRE(decoded.has_value());
        REQUIRE(decoded->size() == 1);
        const BodyState& b = decoded->front();
        for (std::size_t i = 0; i < 3; ++i) {
            CHECK(std::fabs(b.position[i] - original.position[i]) < 0.005f);
            CHECK(b.linear_velocity[i] == doctest::Approx(original.linear_velocity[i]).epsilon(0.01));
        }
        CHECK(quaternion_angle(b.rotation, original.rotation) < 0.005);
        CHECK(b.extra == original.extra);
    }

    TEST_CASE("an encoded body is compact") {
        // Arrange / Act
        const auto bytes = encode_bodies({moving_car(), moving_car()});

        // Assert
        CHECK(bytes.size() == 1 + 2 * kEncodedBodySize);
        CHECK(kEncodedBodySize <= 28);
    }

    TEST_CASE("positions outside the arena are clamped, not wrapped") {
        // Arrange
        BodyState far = moving_car();
        far.position = {1000.0f, -1000.0f, 0.0f};

        // Act
        const auto bytes = encode_bodies({far});
        const auto decoded = decode_bodies(bytes.data(), bytes.size());

        // Assert
        REQUIRE(decoded.has_value());
        CHECK(decoded->front().position[0] == doctest::Approx(kPositionLimit).epsilon(0.001));
        CHECK(decoded->front().position[1] == doctest::Approx(-kPositionLimit).epsilon(0.001));
    }

    TEST_CASE("every rotation axis survives smallest-three packing") {
        // Arrange: rotations where each component in turn is the largest.
        const std::vector<std::array<float, 4>> rotations = {
            {0.9f, 0.1f, 0.3f, 0.3f}, {0.1f, -0.9f, 0.3f, 0.3f}, {0.2f, 0.1f, 0.95f, -0.2f}, {0.0f, 0.0f, 0.0f, -1.0f}};

        for (auto q : rotations) {
            const float n = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
            for (float& c : q) c /= n;

            // Act
            const auto back = unpack_quaternion(pack_quaternion(q));

            // Assert
            CHECK(quaternion_angle(back, q) < 0.005);
        }
    }

    TEST_CASE("half floats round-trip common values and never decode to inf or NaN") {
        // Arrange / Act / Assert
        for (float v : {0.0f, 1.0f, -1.0f, 11.2f, -0.02f, 0.35f, 1000.0f}) {
            CHECK(half_to_float(float_to_half(v)) == doctest::Approx(v).epsilon(0.002).scale(0.001));
        }
        CHECK(half_to_float(float_to_half(1.0e9f)) == doctest::Approx(65504.0f));
        CHECK(std::isfinite(half_to_float(0x7C00u)));  // half +inf on the wire
        CHECK(std::isfinite(half_to_float(0x7E01u)));  // half NaN on the wire
    }

    TEST_CASE("non-finite input encodes to something finite") {
        // Arrange
        BodyState bad = moving_car();
        bad.position[0] = std::numeric_limits<float>::quiet_NaN();
        bad.rotation = {0.0f, 0.0f, 0.0f, 0.0f};

        // Act
        const auto bytes = encode_bodies({bad});
        const auto decoded = decode_bodies(bytes.data(), bytes.size());

        // Assert
        REQUIRE(decoded.has_value());
        CHECK(decoded->front().position[0] == 0.0f);
        CHECK(quaternion_angle(decoded->front().rotation, {0, 0, 0, 1}) < 0.005);
    }

    TEST_CASE("truncated, oversized and empty packets are rejected") {
        // Arrange
        auto bytes = encode_bodies({moving_car(), moving_car()});

        // Act / Assert
        CHECK_FALSE(decode_bodies(bytes.data(), bytes.size() - 1).has_value());
        auto extra = bytes;
        extra.push_back(0);
        CHECK_FALSE(decode_bodies(extra.data(), extra.size()).has_value());
        CHECK_FALSE(decode_bodies(nullptr, 0).has_value());
        std::vector<std::uint8_t> lying_count = {200};
        CHECK_FALSE(decode_bodies(lying_count.data(), lying_count.size()).has_value());
    }

    TEST_CASE("the reader refuses to read past its buffer") {
        // Arrange
        const std::uint8_t two[] = {1, 2};
        ByteReader in(two, sizeof two);
        std::uint32_t value = 0;

        // Act / Assert
        CHECK_FALSE(in.u32(value));
    }
}
