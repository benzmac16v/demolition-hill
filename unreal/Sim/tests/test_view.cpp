// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include "dhsim/net/join_address.hpp"
#include "dhsim/view/chase_camera.hpp"

using namespace dh::game;

namespace {

ChaseCamera::View settle(ChaseCamera& camera, const Transform& car, const Vec3& velocity) {
    for (int i = 0; i < 300; ++i) {
        camera.update(1.0 / 120.0, car, velocity);
    }
    return camera.update(1.0 / 120.0, car, velocity);
}

}  // namespace

TEST_CASE("the camera sits behind the car and looks past it") {
    ChaseCamera camera;

    const auto view = settle(camera, {{5.0, 0.7, 3.0}, {}}, {});

    CHECK(view.at.origin.distance_to({5.0, 3.1, 10.5}) < 0.05);
    CHECK(view.at.rotation.forward().z < -0.9);
    CHECK(view.fov == doctest::Approx(70.0));
}

TEST_CASE("the camera cuts to a car far away instead of flying there") {
    ChaseCamera camera;
    settle(camera, {}, {});

    CHECK(camera.update(0.01, {{200.0, 0.7, 0.0}, {}}, {}).at.origin.distance_to({200.0, 0.7, 0.0}) < 10.0);
}

TEST_CASE("the camera swings toward a slide and widens with speed") {
    ChaseCamera camera;

    const auto view = settle(camera, {}, {-20.0, 0.0, -20.0});

    CHECK(view.at.origin.x > 1.0);
    CHECK(view.fov == doctest::Approx(70.0 + 0.4 * std::hypot(20.0, 20.0)).epsilon(0.01));
}

TEST_CASE("the hood camera is fixed to the car") {
    ChaseCamera camera;
    camera.mode = ChaseCamera::Mode::Hood;

    const auto& view = camera.update(0.01, {{5.0, 1.0, 5.0}, Quat::about(kUp, kPi)}, {});

    CHECK(view.at.origin.distance_to({5.0, 1.72, 6.75}) < 1e-6);
    CHECK(view.fov == 80.0);
}

TEST_CASE("the camera climbs over a car backed against the arena wall") {
    const Track arena(Layout::Arena, Paving::Dirt);
    ChaseCamera camera;
    camera.arena = &arena;
    const Transform edge = arena.transform_at(10.0, arena.half_width() - 3.0);
    const Transform car{edge.origin, Quat::facing(-edge.rotation.right(), kUp)};

    const auto view = settle(camera, car, {});

    CHECK(arena.locate(view.at.origin).lateral < arena.half_width() - 0.7);
    CHECK(view.at.origin.y - car.origin.y > 3.0);
}

TEST_CASE("VPN addresses come before the home network's") {
    const auto found = pick_join_addresses({
        {"lo", "", {"127.0.0.1", "::1"}},
        {"enp5s0", "", {"192.168.1.20", "fe80::1"}},
        {"docker0", "", {"172.17.0.1"}},
        {"tailscale0", "", {"100.101.5.6"}},
        {"{A1}", "Radmin VPN", {"26.1.2.3"}},
        {"{B2}", "vEthernet (WSL)", {"172.20.0.1"}},
        {"eth9", "", {"169.254.3.4"}},
    });

    REQUIRE(found.size() == 3);
    CHECK(found[0].address == "100.101.5.6");
    CHECK(found[0].vpn);
    CHECK(found[1].network == "Radmin VPN");
    CHECK(found[2].address == "192.168.1.20");
    CHECK_FALSE(found[2].vpn);
}

TEST_CASE("Tailscale is known by its addresses, and near misses aren't") {
    CHECK(pick_join_addresses({{"en7", "", {"100.64.0.1"}}})[0].vpn);
    CHECK_FALSE(pick_join_addresses({{"en7", "", {"100.63.0.1"}}})[0].vpn);
    CHECK(pick_join_addresses({{"wg0", "", {"10.0.0.2"}}})[0].vpn);
    CHECK_FALSE(pick_join_addresses({{"swg0", "", {"10.0.0.2"}}})[0].vpn);
}

TEST_CASE("the port is only shown when it's unusual") {
    CHECK(to_type("192.168.1.20", kDefaultPort) == "192.168.1.20");
    CHECK(to_type("192.168.1.20", 4000) == "192.168.1.20:4000");
}

TEST_CASE("typed addresses are read or refused") {
    CHECK(parse_endpoint(" my-host.lan ")->host == "my-host.lan");
    CHECK(parse_endpoint("10.0.0.2")->port == kDefaultPort);
    CHECK(parse_endpoint("10.0.0.2:4000")->port == 4000);
    for (const char* bad : {"", ":4000", "a:", "a:0", "a:70000", "a:4x", "a b", "a?listen", "../map", "-x", "a:1:2"}) {
        CAPTURE(bad);
        CHECK_FALSE(parse_endpoint(bad));
    }
}
