// SPDX-License-Identifier: GPL-3.0-or-later
// Every layout: closed, walled in, banked, and driveable all the way
// (game/tests/test_track_layouts.gd, test_track_ground.gd, test_paved_track.gd).
#include <doctest/doctest.h>

#include <map>

#include "dhsim/track/track.hpp"
#include "helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;
using Surface = dh::vehicle::Surface;

namespace {

constexpr Layout kLayouts[] = {Layout::Oval, Layout::FigureEight, Layout::Road, Layout::Arena};
constexpr double kMidTurn = 100.0 - 22.0 + kPi * 32.0 * 0.5;  // m, on the oval

struct Ring {
    Track track;
    std::unique_ptr<World> world = make_jolt_world();
    explicit Ring(Layout layout, Paving paving = Paving::Dirt) : track(layout, paving) {
        track.build(*world);
        world->step(kTick);
    }
};

}  // namespace

TEST_CASE("every layout closes into a lap") {
    for (const Layout layout : kLayouts) {
        CAPTURE(static_cast<int>(layout));
        const Track track(layout, Paving::Dirt);

        CHECK(track.lap_length() > 100.0);
        CHECK(track.point_at(track.lap_length() - 0.01).distance_to(track.point_at(0.0)) < 0.05);
    }
}

TEST_CASE("the lap lengths are those of the Godot tracks") {
    CHECK(Track(Layout::Oval, Paving::Dirt).lap_length() == doctest::Approx(401.06).epsilon(0.001));
    CHECK(Track(Layout::FigureEight, Paving::Dirt).lap_length() == doctest::Approx(433.2).epsilon(0.001));
    CHECK(Track(Layout::Arena, Paving::Dirt).lap_length() == doctest::Approx(133.68).epsilon(0.001));
}

TEST_CASE("walls never stand on the track") {
    for (const Layout layout : kLayouts) {
        CAPTURE(static_cast<int>(layout));
        const Ring ring(layout);
        int blocked = 0;
        for (double d = 0.0; d < ring.track.lap_length(); d += 2.0) {
            for (const double lateral : {-6.0, 0.0, 6.0}) {
                const Vec3 lift = kUp * 0.6;
                const Vec3 from = ring.track.point_at(d, lateral) + lift;
                const Vec3 to = ring.track.point_at(d + 2.0, lateral) + lift;
                if (from.distance_to(to) >= 0.1 && ring.world->ray(from, to, {}) != kNoBody) {
                    ++blocked;
                }
            }
        }
        CHECK(blocked == 0);
    }
}

TEST_CASE("the walls stop a car from leaving on both sides") {
    const Ring ring(Layout::Oval);

    for (const double side : {-1.0, 1.0}) {
        const Vec3 from = ring.track.point_at(30.0, side * 7.0) + kUp * 0.5;
        const Vec3 to = ring.track.point_at(30.0, side * 12.0) + kUp * 0.5;
        CHECK(ring.world->ray(from, to, {}) != kNoBody);
    }
}

TEST_CASE("the road surface is where point_at says") {
    for (const Layout layout : kLayouts) {
        CAPTURE(static_cast<int>(layout));
        const Ring ring(layout, Paving::Paved);
        double worst = 0.0;
        for (double d = 0.0; d < ring.track.lap_length(); d += 3.0) {
            for (const double lateral : {-7.0, 0.0, 7.0}) {
                const Vec3 at = ring.track.point_at(d, lateral);
                Vec3 hit{0.0, 1e9, 0.0};
                ring.world->ray(at + kUp * 0.9, at - kUp, {}, &hit);
                worst = std::max(worst, std::fabs(hit.y - at.y));
            }
        }
        CHECK(worst < 0.04);
    }
}

TEST_CASE("the oval's turns are banked and faster for it") {
    const Track track(Layout::Oval, Paving::Dirt);

    CHECK(to_degrees(track.path().bank(kMidTurn)) == doctest::Approx(9.0).epsilon(0.01));
    CHECK(track.point_at(kMidTurn, 9.0).y > 2.0);
    CHECK(track.point_at(0.0, 9.0).y == doctest::Approx(0.0));
    CHECK(track.corner_speed_limit(kMidTurn, 0.0, 0.5) > std::sqrt(0.5 * 9.81 * 32.0) * 1.05);
}

TEST_CASE("turns are faster on asphalt and slower on snow") {
    const double clay = Track(Layout::Oval, Paving::Dirt).corner_speed_limit(150.0);

    CHECK(Track(Layout::Oval, Paving::Paved).corner_speed_limit(150.0) > clay * 1.05);
    CHECK(Track(Layout::Oval, Paving::Snow).corner_speed_limit(150.0) < clay * 0.95);
}

TEST_CASE("a car parks on the banking") {
    Ring ring(Layout::Oval);
    const Transform spot = ring.track.transform_at(kMidTurn, 4.0);
    Vehicle car(*ring.world, sedan(), spot.moved({0.0, 0.7, 0.0}));
    car.set_input(0.0, 0.0, 0.0, true);
    run(*ring.world, {&car}, 0.5);
    const Vec3 from = car.position();

    run(*ring.world, {&car}, 2.0);

    CHECK(car.position().distance_to(from) < 0.4);
    CHECK(std::acos(std::min(1.0, car.transform().rotation.up().dot(spot.rotation.up()))) < 0.06);
}

TEST_CASE("a car dropped crooked on the banking finds its wheels") {
    // Leaning as far the wrong way as the track leans the right way.
    Ring ring(Layout::Oval);
    const Transform spot = ring.track.transform_at(kMidTurn, 0.0);
    const Quat backwards = Quat::about(kUp, kPi) * spot.rotation;
    Vehicle car(*ring.world, sedan(), {spot.origin + kUp * 0.5, backwards});

    run(*ring.world, {&car}, 2.0);

    for (const Wheel& w : car.wheels()) {
        CHECK(w.in_contact);
    }
}

TEST_CASE("a car keeps its place over the figure 8's crossing") {
    Track track(Layout::FigureEight, Paving::Dirt);
    track.place(1, 2.0);

    for (double d = 2.0; d < 47.0; d += 1.0) {
        CHECK(track.where(1, track.point_at(d, -5.0)).along == doctest::Approx(d).epsilon(0.02));
    }
}

TEST_CASE("lap fraction is exact all the way round and across") {
    Track track(Layout::Oval, Paving::Dirt);

    for (int step = 0; step < 200; ++step) {
        for (const double lateral : {-6.0, 0.0, 6.0}) {
            const double expected = step / 200.0;
            const double got = track.lap_fraction(1, track.point_at(expected * track.lap_length(), lateral) + kUp);
            CHECK(std::fabs(wrapped_difference(got, expected, 1.0)) * track.lap_length() < 0.01);
        }
    }
}

TEST_CASE("grip follows what the track looks like") {
    const Track track(Layout::Oval, Paving::Dirt);
    std::map<Surface, int> groove;
    std::map<Surface, int> cushion;

    for (int d = 0; d < 400; d += 4) {
        const Vec3 line = track.point_at(d, -2.0);
        const Vec3 edge = track.point_at(d, 8.5);
        ++groove[static_cast<Surface>(track.ground()->sample(line.x, line.z).surface)];
        ++cushion[static_cast<Surface>(track.ground()->sample(edge.x, edge.z).surface)];
    }

    CHECK(groove[Surface::LooseDirt] == 0);
    CHECK(groove[Surface::PackedDirt] > groove[Surface::Mud]);
    CHECK(groove[Surface::Mud] > 0);
    CHECK(cushion[Surface::LooseDirt] == 100);
    CHECK(track.ground()->sample(0.0, 0.0).surface == static_cast<int>(Surface::Grass));
}

TEST_CASE("wheels feel the map under the real track") {
    Ring ring(Layout::Oval);
    Vehicle car(*ring.world, sedan(), ring.track.transform_at(50.0, 7.4).moved({0.0, 0.7, 0.0}));

    run(*ring.world, {&car}, 0.5);

    CHECK(car.wheels()[1].surface == static_cast<int>(Surface::LooseDirt));
}

TEST_CASE("a paved track is asphalt under the wheels") {
    Ring ring(Layout::Road, Paving::Paved);
    Vehicle car(*ring.world, sedan(), ring.track.transform_at(5.0).moved({0.0, 0.7, 0.0}));

    run(*ring.world, {&car}, 0.5);

    CHECK(car.wheels()[0].surface == static_cast<int>(Surface::Asphalt));
}

TEST_CASE("the drawn surface matches the driven one and faces up") {
    for (const Layout layout : kLayouts) {
        CAPTURE(static_cast<int>(layout));
        const Track track(layout, Paving::Dirt);
        const MeshData mesh = track.surface_mesh();

        REQUIRE(mesh.indices.size() % 3 == 0);
        double worst = 0.0;
        int wrong_way = 0;
        for (const MeshData::Vertex& v : mesh.vertices) {
            const Vec3 driven = track.point_at(v.v * track.lap_length(), (v.u - 0.5) * track.width());
            worst = std::max(worst, v.position.distance_to(driven));
        }
        for (std::size_t i = 0; i < mesh.indices.size(); i += 3) {
            const Vec3 a = mesh.vertices[mesh.indices[i]].position;
            const Vec3 b = mesh.vertices[mesh.indices[i + 1]].position;
            const Vec3 c = mesh.vertices[mesh.indices[i + 2]].position;
            wrong_way += (b - a).cross(c - a).y < -1e-9 ? 1 : 0;
        }
        CHECK(worst < 0.03);
        CHECK(wrong_way == 0);
    }
}

TEST_CASE("the grandstand stands clear of the track") {
    for (const Layout layout : kLayouts) {
        CAPTURE(static_cast<int>(layout));
        const Track track(layout, Paving::Dirt);
        const Track::Stand stand = track.stand();
        const Vec3 along = stand.back.cross(kUp);
        for (const double t : {-0.5, 0.0, 0.5}) {
            for (const double back : {0.0, 8.0}) {
                const Vec3 corner = stand.front + along * (t * stand.length) + stand.back * back;
                CHECK(std::fabs(track.locate(corner).lateral) - track.half_width() > 1.5);
            }
        }
    }
}

TEST_CASE("the start line stands upright and faces the race") {
    const Track track(Layout::Oval, Paving::Dirt);

    const Transform line = track.upright_at(kMidTurn, 3.0);

    CHECK(line.rotation.up().y == doctest::Approx(1.0));
    CHECK(line.rotation.forward().dot(track.direction(kMidTurn)) == doctest::Approx(1.0));
}
