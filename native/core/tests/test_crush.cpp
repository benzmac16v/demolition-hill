// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <algorithm>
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

// How deep a fit may draw metal dented like this, with the game's slack.
dh::damage::OutlineFit depths_of(dh::damage::OutlineFit dents) {
    for (double& dent : dents) dent += 0.05;
    return dents;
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

    TEST_CASE("sheet metal folds without parting or turning over, hit after hit") {
        // Arrange: a hood with a grid of 6 cm, hit three times across the nose.
        constexpr int kAcross = 27, kBack = 25;
        std::vector<Float3> original;
        for (int iz = 0; iz < kBack; ++iz) {
            for (int ix = 0; ix < kAcross; ++ix) {
                original.push_back({static_cast<float>(ix - 13) * 0.06f, 0.35f, -2.7f + static_cast<float>(iz) * 0.06f});
            }
        }
        auto v = original;
        int seed = 3;

        // Act
        for (const float x : {-0.5f, 0.4f, 0.0f}) {
            CrushHit hit;
            hit.point = {x, 0.0f, -2.72f};
            hit.direction = {0.1f, 0.0f, 1.0f};
            hit.depth = 0.38;
            hit.radius = 0.7;
            hit.seed = static_cast<std::uint32_t>(seed++);
            dh::damage::apply_fold(v.data(), original.data(), v.size(), hit, CrushParams{});
        }

        // Assert: neighbours stay neighbours, and next to none of it faces down.
        double longest = 0.0, deepest = 0.0;
        int turned = 0, faces = 0;
        for (int iz = 0; iz + 1 < kBack; ++iz) {
            for (int ix = 0; ix + 1 < kAcross; ++ix) {
                const Float3& a = v[static_cast<std::size_t>(iz * kAcross + ix)];
                const Float3& b = v[static_cast<std::size_t>(iz * kAcross + ix + 1)];
                const Float3& c = v[static_cast<std::size_t>((iz + 1) * kAcross + ix)];
                longest = std::max({longest, static_cast<double>(std::hypot(b.x - a.x, b.y - a.y, b.z - a.z)),
                                    static_cast<double>(std::hypot(c.x - a.x, c.y - a.y, c.z - a.z))});
                turned += (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x) <= 0.0f;
                ++faces;
            }
        }
        for (std::size_t i = 0; i < v.size(); ++i) {
            deepest = std::max(deepest, static_cast<double>(v[i].z - original[i].z));
        }
        CHECK(deepest > 0.35);
        CHECK(longest < 0.06 * 2.0);
        CHECK(turned * 50 <= faces);
    }

    TEST_CASE("folding never crushes the cabin past its limit") {
        // Arrange
        auto original = side_panel();
        auto v = original;
        const CrushParams params;

        // Act
        for (int k = 0; k < 30; ++k) {
            dh::damage::apply_fold(v.data(), original.data(), v.size(), door_hit(0.3), params);
        }

        // Assert
        double worst = 0.0;
        for (std::size_t i = 0; i < v.size(); ++i) {
            if (std::fabs(original[i].z) < 0.5) {
                worst = std::max(worst, static_cast<double>(std::hypot(v[i].x - original[i].x, v[i].y - original[i].y, v[i].z - original[i].z)));
            }
        }
        CHECK(worst <= params.cabin_limit + 1e-4);
        CHECK(worst > params.cabin_limit * 0.8);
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

    TEST_CASE("a side rub wears a long low streak on the side it touched") {
        // Arrange: the +X side panel and its mirror image on the far side.
        auto near = side_panel();
        std::vector<Float3> v = near;
        for (const Float3& p : near) {
            v.push_back({-p.x, p.y, p.z});
        }
        std::vector<Float3> normals(v.size());
        for (std::size_t i = 0; i < v.size(); ++i) {
            normals[i] = {v[i].x > 0.0f ? 1.0f : -1.0f, 0.0f, 0.0f};
        }
        std::vector<float> scrape(v.size(), 0.0f);
        dh::damage::ScrapeHit hit;
        hit.point = {1.0f, 0.0f, 0.0f};
        hit.direction = {-1.0f, 0.0f, 0.0f};

        // Act
        dh::damage::apply_scrape(scrape.data(), v.data(), normals.data(), v.size(), hit);

        // Assert: worn 50 cm along, barely 20 cm up, never on the far side.
        auto wear_at = [&](float x, float y, float z) {
            float best = 0.0f;
            for (std::size_t i = 0; i < v.size(); ++i) {
                if (std::fabs(v[i].x - x) < 0.01f && std::fabs(v[i].y - y) < 0.026f && std::fabs(v[i].z - z) < 0.026f) {
                    best = std::max(best, scrape[i]);
                }
            }
            return best;
        };
        CHECK(wear_at(1.0f, 0.0f, 0.5f) > 0.4f);
        CHECK(wear_at(1.0f, 0.2f, 0.0f) < 0.1f);
        CHECK(wear_at(-1.0f, 0.0f, 0.0f) == 0.0f);
    }

    TEST_CASE("the same rub twice wears no deeper than once") {
        // Arrange
        auto v = side_panel();
        std::vector<Float3> normals(v.size(), Float3{1.0f, 0.0f, 0.0f});
        std::vector<float> once(v.size(), 0.0f);
        dh::damage::ScrapeHit hit;
        hit.point = {1.0f, 0.0f, 0.0f};
        hit.direction = {-1.0f, 0.0f, 0.0f};
        hit.amount = 0.6;
        dh::damage::apply_scrape(once.data(), v.data(), normals.data(), v.size(), hit);
        auto twice = once;

        // Act
        dh::damage::apply_scrape(twice.data(), v.data(), normals.data(), v.size(), hit);

        // Assert
        CHECK(twice == once);
    }

    TEST_CASE("the damage mask packs panel bend and scrape wear into bytes") {
        // Arrange: one normal tilted 30 degrees (half the 60 degree scale),
        // one untouched.
        const float tilt = static_cast<float>(3.14159265358979 / 6.0);
        std::vector<Float3> original{{1.0f, 0.0f, 0.0f}, {1.0f, 0.0f, 0.0f}};
        std::vector<Float3> bent{{std::cos(tilt), std::sin(tilt), 0.0f}, {1.0f, 0.0f, 0.0f}};
        std::vector<float> scrape{0.0f, 1.0f};
        std::vector<std::uint8_t> rgba(8, 7);

        // Act
        dh::damage::pack_damage_mask(bent.data(), original.data(), scrape.data(), 2,
                                     3.14159265358979 / 3.0, rgba.data());

        // Assert
        CHECK(rgba[0] == doctest::Approx(128).epsilon(0.02));
        CHECK(rgba[1] == 0);
        CHECK(rgba[4] == 0);
        CHECK(rgba[5] == 255);
        CHECK(rgba[3] == 0);
    }

    TEST_CASE("a panel shoved over without bending keeps a clean mask") {
        // Arrange: same normals, as after a pure translation.
        std::vector<Float3> normals{{0.0f, 0.0f, -1.0f}, {0.0f, 1.0f, 0.0f}};
        std::vector<std::uint8_t> rgba(8, 7);

        // Act
        dh::damage::pack_damage_mask(normals.data(), normals.data(), nullptr, 2, 1.0, rgba.data());

        // Assert
        CHECK(rgba[0] == 0);
        CHECK(rgba[4] == 0);
    }

    TEST_CASE("one bent vertex among untouched ones is the only one marked") {
        // Arrange
        const std::vector<Float3> original(3, Float3{0.0f, 1.0f, 0.0f});
        auto normals = original;
        normals[1] = {0.6f, 0.8f, 0.0f};
        std::vector<std::uint8_t> rgba(12, 7);

        // Act
        dh::damage::pack_damage_mask(normals.data(), original.data(), nullptr, 3, 1.0, rgba.data());

        // Assert
        CHECK(rgba[0] == 0);
        CHECK(rgba[4] == doctest::Approx(std::acos(0.8) * 255.0).epsilon(0.02));
        CHECK(rgba[8] == 0);
    }

    TEST_CASE("bodywork drawn too deep is fitted to the metal, and stays there") {
        // A nose drawn 0.5 m in where the metal only gave 0.15.
        std::vector<Float3> original;
        for (int x = -4; x <= 4; ++x) {
            for (int z = 0; z <= 10; ++z) {
                original.push_back({static_cast<float>(x) * 0.24f, 0.0f, -2.7f + static_cast<float>(z) * 0.1f});
            }
        }
        auto v = original;
        for (auto& p : v) {
            if (p.z < -2.15f) p.z = -2.2f;
            p.y += 0.1f;
        }
        dh::damage::OutlineFit dents{};
        for (std::size_t i = 0; i < 5; ++i) dents[i] = 0.15;

        const auto fit = dh::damage::fit_outline(v.data(), original.data(), v.size(), dents, 2.7, 1.0, 0.05);
        dh::damage::apply_fit(v.data(), original.data(), v.size(), fit, depths_of(dents), 2.7, 1.0);

        float furthest = 0.0f;
        for (const auto& p : v) furthest = std::min(furthest, p.z);
        CHECK(furthest == doctest::Approx(-2.5).epsilon(0.02));
        CHECK(v[0].y < 0.1f);  // its folds shrink with it
        const auto again = dh::damage::fit_outline(v.data(), original.data(), v.size(), dents, 2.7, 1.0, 0.05);
        CHECK(again[2] == doctest::Approx(1.0).epsilon(0.02));
    }

    TEST_CASE("bodywork that hasn't moved isn't pushed in by a fit") {
        auto original = side_panel();
        auto v = original;
        dh::damage::OutlineFit dents{};
        dents.fill(0.3);

        const auto fit = dh::damage::fit_outline(v.data(), original.data(), v.size(), dents, 2.7, 1.0, 0.05);
        dh::damage::apply_fit(v.data(), original.data(), v.size(), fit, depths_of(dents), 2.7, 1.0);

        for (const double share : fit) CHECK(share == doctest::Approx(1.0));
        CHECK(v[0].x == original[0].x);
    }

    TEST_CASE("a side whose edge stays out isn't pushed deeper by every fit") {
        // Arrange: a door drawn 0.2 m in, with one outer point that only gave 0.03
        // and so says every time that the whole strip is drawn too shallow.
        std::vector<Float3> original{{-1.0f, 0.0f, 0.0f}, {-0.95f, 0.1f, 0.0f}, {-0.95f, 0.2f, 0.1f}};
        auto v = original;
        v[0].x += 0.03f;
        v[1].x += 0.2f;
        v[2].x += 0.2f;
        dh::damage::OutlineFit dents{};
        for (std::size_t i = 10; i < 15; ++i) dents[i] = 0.3;

        // Act
        for (int again = 0; again < 40; ++again) {
            v[0] = {-0.97f, 0.0f, 0.0f};
            const auto fit = dh::damage::fit_outline(v.data(), original.data(), v.size(), dents, 2.7, 1.0, 0.05);
            REQUIRE(fit[12] > 1.5);
            dh::damage::apply_fit(v.data(), original.data(), v.size(), fit, depths_of(dents), 2.7, 1.0);
        }

        // Assert: as deep as the metal and the slack, no deeper.
        CHECK(v[1].x - original[1].x > 0.3f);
        CHECK(v[1].x - original[1].x < 0.3501f);
        CHECK(v[2].x - original[2].x < 0.3501f);
    }

    TEST_CASE("a nose bulging forward isn't pulled further out by a fit") {
        // Arrange
        std::vector<Float3> original{{0.0f, 0.0f, -2.5f}};
        auto v = original;
        v[0].z -= 0.1f;
        dh::damage::OutlineFit fit, dents{};
        fit.fill(1.6);
        dents.fill(0.5);

        // Act
        dh::damage::apply_fit(v.data(), original.data(), v.size(), fit, depths_of(dents), 2.7, 1.0);

        // Assert
        CHECK(v[0].z == doctest::Approx(-2.6));
    }

    TEST_CASE("hold_near brings back strays and broken numbers and leaves the rest") {
        // Arrange
        const std::vector<Float3> original(5, Float3{1.0f, 0.0f, 2.0f});
        auto v = original;
        v[1].x += 0.5f;
        v[2].x += 900.0f;
        v[3].y = std::nanf("");
        v[4].z = INFINITY;

        // Act
        const auto strays = dh::damage::hold_near(v.data(), original.data(), v.size(), 1.3);

        // Assert
        CHECK(strays == 3);
        CHECK(v[1].x == doctest::Approx(1.5));
        CHECK(v[2].x == doctest::Approx(2.3).epsilon(0.01));
        CHECK(v[3].y == 0.0f);
        CHECK(v[4].z == 2.0f);
        CHECK(dh::damage::hold_near(v.data(), original.data(), v.size(), 1.3) == 0);
    }
}
