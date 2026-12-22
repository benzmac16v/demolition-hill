// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <cmath>
#include <vector>

#include "dh/damage/crush.hpp"

using dh::damage::CrushHit;
using dh::damage::CrushParams;
using dh::damage::Float3;

namespace {

// A flat side panel facing +X at x = 1, spanning the car's length (z) and
// a door's height (y), 5 cm apart.
std::vector<Float3> side_panel() {
    std::vector<Float3> v;
    for (int iz = -54; iz <= 54; ++iz) {
        for (int iy = -6; iy <= 6; ++iy) {
            v.push_back({1.0f, static_cast<float>(iy) * 0.05f, static_cast<float>(iz) * 0.05f});
        }
    }
    return v;
}

// The nose: a panel facing -Z at z = -2.7, the car's width by its height.
std::vector<Float3> nose_panel() {
    std::vector<Float3> v;
    for (int ix = -20; ix <= 20; ++ix) {
        for (int iy = -6; iy <= 6; ++iy) {
            v.push_back({static_cast<float>(ix) * 0.05f, static_cast<float>(iy) * 0.05f, -2.7f});
        }
    }
    return v;
}

const Float3* nearest(const std::vector<Float3>& v, const std::vector<Float3>& original, Float3 at, std::size_t* index) {
    double best = 1e9;
    for (std::size_t i = 0; i < original.size(); ++i) {
        const double d = std::hypot(original[i].x - at.x, original[i].y - at.y, original[i].z - at.z);
        if (d < best) {
            best = d;
            *index = i;
        }
    }
    return &v[*index];
}

CrushHit door_hit(double depth) {
    CrushHit hit;
    hit.point = {1.0f, 0.0f, 0.0f};
    hit.direction = {-1.0f, 0.0f, 0.0f};
    hit.depth = depth;
    hit.radius = 0.7;
    hit.seed = 9;
    return hit;
}

}  // namespace

TEST_SUITE("Crush") {
    TEST_CASE("a side hit pushes the contact area in along the hit") {
        // Arrange
        auto original = side_panel();
        auto v = original;
        CrushParams params;
        params.crease_amount = 0.0;

        // Act
        dh::damage::apply_crush(v.data(), original.data(), v.size(), door_hit(0.15), params);

        // Assert
        std::size_t i = 0;
        const Float3* contact = nearest(v, original, {1.0f, 0.0f, 0.0f}, &i);
        CHECK(contact->x == doctest::Approx(0.85).epsilon(0.02));
        CHECK(contact->z == doctest::Approx(0.0).epsilon(0.001));
    }

    TEST_CASE("metal out of the hit's reach is untouched") {
        // Arrange
        auto original = side_panel();
        auto v = original;

        // Act
        dh::damage::apply_crush(v.data(), original.data(), v.size(), door_hit(0.2), CrushParams{});

        // Assert: 2 m along the car from a 0.7 m wide hit.
        std::size_t i = 0;
        const Float3* far = nearest(v, original, {1.0f, 0.0f, 2.0f}, &i);
        CHECK(far->x == doctest::Approx(1.0));
    }

    TEST_CASE("repeated hits never crush the cabin past its limit") {
        // Arrange
        auto original = side_panel();
        auto v = original;
        CrushParams params;

        // Act
        for (int k = 0; k < 30; ++k) {
            dh::damage::apply_crush(v.data(), original.data(), v.size(), door_hit(0.3), params);
        }

        // Assert
        double worst = 0.0;
        for (std::size_t i = 0; i < v.size(); ++i) {
            if (std::fabs(original[i].z) < 0.5) {
                worst = std::max(worst, static_cast<double>(std::hypot(v[i].x - original[i].x, v[i].y - original[i].y, v[i].z - original[i].z)));
            }
        }
        CHECK(worst <= params.cabin_limit + 1e-4);
        CHECK(worst > params.cabin_limit * 0.9);
    }

    TEST_CASE("a frontal hit crumples the whole nose, not just a patch") {
        // Arrange
        auto original = nose_panel();
        auto v = original;
        CrushHit hit;
        hit.point = {0.0f, 0.0f, -2.72f};
        hit.direction = {0.0f, 0.0f, 1.0f};
        hit.depth = 0.3;
        hit.radius = 0.7;
        CrushParams params;
        params.crease_amount = 0.0;

        // Act
        dh::damage::apply_crush(v.data(), original.data(), v.size(), hit, params);

        // Assert: the corner 0.85 m off centre still moves back a good way.
        std::size_t i = 0;
        const Float3* centre = nearest(v, original, {0.0f, 0.0f, -2.7f}, &i);
        const double centre_move = centre->z + 2.7;
        const Float3* corner = nearest(v, original, {0.85f, 0.0f, -2.7f}, &i);
        const double corner_move = corner->z + 2.7;
        CHECK(centre_move > 0.25);
        CHECK(corner_move > centre_move * 0.3);
    }

    TEST_CASE("a frontal hit tents the hood up instead of just shortening it") {
        // Arrange: a hood panel, 30 cm above the hit, running back from the nose.
        std::vector<Float3> original;
        for (int ix = -15; ix <= 15; ++ix) {
            for (int iz = 0; iz <= 30; ++iz) {
                original.push_back({static_cast<float>(ix) * 0.05f, 0.3f, -2.7f + static_cast<float>(iz) * 0.05f});
            }
        }
        auto v = original;
        CrushHit hit;
        hit.point = {0.0f, 0.0f, -2.72f};
        hit.direction = {0.0f, 0.0f, 1.0f};
        hit.depth = 0.4;
        hit.radius = 0.9;

        // Act
        dh::damage::apply_crush(v.data(), original.data(), v.size(), hit, CrushParams{});

        // Assert: parts of the hood rise well above where it was.
        float highest = 0.0f;
        for (const Float3& p : v) {
            highest = std::max(highest, p.y);
        }
        CHECK(highest > 0.38f);
    }

    TEST_CASE("creases make the crush uneven across the panel") {
        // Arrange
        auto original = side_panel();
        auto smooth = original;
        auto creased = original;
        CrushParams flat;
        flat.crease_amount = 0.0;
        CrushParams folded;

        // Act
        dh::damage::apply_crush(smooth.data(), original.data(), smooth.size(), door_hit(0.1), flat);
        dh::damage::apply_crush(creased.data(), original.data(), creased.size(), door_hit(0.1), folded);

        // Assert: along the dent's centre line, creased depth departs from smooth.
        double difference = 0.0;
        for (std::size_t i = 0; i < original.size(); ++i) {
            if (std::fabs(original[i].y) < 0.01 && std::fabs(original[i].z) < 0.4) {
                difference = std::max(difference, static_cast<double>(std::fabs(creased[i].x - smooth[i].x)));
            }
        }
        CHECK(difference > 0.02);
    }

    TEST_CASE("the same hit always crushes the same way") {
        // Arrange
        auto original = side_panel();
        auto a = original;
        auto b = original;

        // Act
        dh::damage::apply_crush(a.data(), original.data(), a.size(), door_hit(0.2), CrushParams{});
        dh::damage::apply_crush(b.data(), original.data(), b.size(), door_hit(0.2), CrushParams{});

        // Assert
        bool same = true;
        for (std::size_t i = 0; i < a.size(); ++i) {
            same = same && a[i].x == b[i].x && a[i].y == b[i].y && a[i].z == b[i].z;
        }
        CHECK(same);
    }

    TEST_CASE("crush weight is full at the contact and zero far away") {
        // Arrange
        const CrushHit hit = door_hit(0.2);

        // Act / Assert
        CHECK(dh::damage::crush_weight({1.0f, 0.0f, 0.0f}, hit) == doctest::Approx(1.0));
        CHECK(dh::damage::crush_weight({1.0f, 0.0f, 2.5f}, hit) == doctest::Approx(0.0));
    }

    TEST_CASE("normals of a clockwise quad face outward and follow a dent") {
        // Arrange: two clockwise triangles (seen from +Y) in the y = 0 plane.
        std::vector<Float3> v = {{0, 0, 0}, {0, 0, 1}, {1, 0, 0}, {1, 0, 1}};
        const int indices[] = {0, 2, 1, 1, 2, 3};
        std::vector<Float3> n(4);

        // Act
        dh::damage::compute_normals(v.data(), v.size(), indices, 6, true, n.data());
        const float flat_y = n[0].y;
        v[3].y = -0.5f;  // dent one corner
        dh::damage::compute_normals(v.data(), v.size(), indices, 6, true, n.data());

        // Assert
        CHECK(flat_y == doctest::Approx(1.0));
        CHECK(n[3].y < 0.99f);
    }
}
