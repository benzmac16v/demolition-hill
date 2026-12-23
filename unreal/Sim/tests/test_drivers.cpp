// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include "dhsim/round/drivers.hpp"
#include "helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

struct Parked {
    std::unique_ptr<World> world = flat_world();
    Vehicle car{*world, sedan(), {{0.0, 0.8, 0.0}, {}}};
};

}  // namespace

TEST_CASE("a key press opens the throttle over a third of a second") {
    Parked p;
    PlayerDriver driver;
    driver.controls.throttle = 1.0;

    driver.tick(0.1, p.car);
    CHECK(p.car.input().throttle == doctest::Approx(0.3));
    driver.tick(1.0, p.car);
    CHECK(p.car.input().throttle == 1.0);

    driver.controls.throttle = 0.0;
    driver.tick(0.01, p.car);
    CHECK(p.car.input().throttle == 0.0);
}

TEST_CASE("the player shifts a manual gearbox down to reverse and no further") {
    Parked p;
    PlayerDriver driver;
    driver.controls.manual_gearbox = true;
    std::vector<int> gears;

    for (const int step : {0, 1, 1, -1, -1, -1, -1, -1}) {
        driver.shift(step);
        driver.tick(kTick, p.car);
        gears.push_back(p.car.input().gear);
    }
    CHECK(gears == std::vector<int>{1, 2, 3, 2, 1, 0, -1, -1});

    driver.controls.manual_gearbox = false;
    driver.tick(kTick, p.car);
    CHECK(p.car.input().gear == dh::vehicle::kAutomatic);
}

TEST_CASE("a wrecked player's pedals do nothing") {
    Parked p;
    DamageState dead{};
    p.car.set_damage_state(dead);
    PlayerDriver driver;
    driver.controls.throttle = 1.0;

    driver.tick(1.0, p.car);

    CHECK(p.car.input().throttle == 0.0);
}

TEST_CASE("sequence numbers compare across the wrap") {
    CHECK(RemoteDriver::is_newer(5, 4));
    CHECK(RemoteDriver::is_newer(2, 65530));
    CHECK_FALSE(RemoteDriver::is_newer(65530, 2));
    CHECK_FALSE(RemoteDriver::is_newer(7, 7));
}

TEST_CASE("a late input doesn't replace a newer one") {
    Parked p;
    RemoteDriver driver;

    CHECK(driver.receive({10, 1.0, 0.0, 0.0, false, false, 2}));
    CHECK_FALSE(driver.receive({9, 0.0, 1.0, 0.0, false, false, 1}));
    driver.tick(kTick, p.car);

    CHECK(driver.last_sequence() == 10);
    CHECK(p.car.input().throttle == 1.0);
    CHECK(p.car.input().gear == 2);
}

TEST_CASE("the throttle is let go when a player goes quiet") {
    Parked p;
    RemoteDriver driver;
    driver.receive({1, 1.0, 0.0, 0.5, false, false, dh::vehicle::kAutomatic});

    driver.tick(RemoteDriver::kStaleSeconds + 0.01, p.car);

    CHECK(p.car.input().throttle == 0.0);
    CHECK(p.car.input().steer == 0.0);
}
