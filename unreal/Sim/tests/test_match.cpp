// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include "dhsim/view/hud.hpp"
#include "round_helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

Match a_match(Contest contest, int bots) {
    return Match(a_round(contest, bots), 0.0);
}

// Runs at `fps`; the clock is only for the network.
void watch(Match& match, double seconds, double fps = 60.0) {
    for (int i = 0; i < static_cast<int>(seconds * fps + 0.5); ++i) {
        match.advance(1.0 / fps, 0.0);
    }
}

bool contains(const std::string& text, const char* part) {
    return text.find(part) != std::string::npos;
}

}  // namespace

TEST_CASE("the round runs at the same speed at any frame rate") {
    for (const double fps : {30.0, 60.0, 144.0, 500.0}) {
        CAPTURE(fps);
        Match match(a_round(Contest::Race, 0), 0.0);

        watch(match, 2.0, fps);

        CHECK(match.round().countdown() == doctest::Approx(1.0).epsilon(0.02));
    }
}

TEST_CASE("a long hitch slows the game instead of piling up work") {
    Match match(a_round(Contest::Race, 0), 0.0);

    match.advance(10.0, 0.0);

    CHECK(match.round().countdown() > 2.9);
}

TEST_CASE("bodies are drawn between the last two ticks") {
    Match match(a_round(Contest::Race, 0), 0.0);
    match.round().player().place({{0.0, 50.0, 0.0}, {}});
    watch(match, 0.5, 120.0);
    const double before = match.pose(0).origin.y;

    match.advance(kTickSeconds * 0.5, 0.0);
    const double between = match.pose(0).origin.y;
    match.advance(kTickSeconds * 0.5, 0.0);
    const double after = match.pose(0).origin.y;

    CHECK(after < before);
    CHECK(between == doctest::Approx((before + after) * 0.5).epsilon(0.01));
}

TEST_CASE("a car that's put back isn't seen flying there") {
    Match match(a_round(Contest::Race, 0), 0.0);
    watch(match, 4.0);
    match.round().player().place({{0.0, 1.0, 0.0}, {}});
    watch(match, 0.1);

    match.request_reset();
    match.advance(kTickSeconds * 1.5, 0.0);

    CHECK(match.pose(0).origin.distance_to(match.round().player().position()) < 0.2);
    CHECK(match.pose(0).origin.length() > 20.0);
}

TEST_CASE("the player can't reset before the start") {
    Match match(a_round(Contest::Race, 0), 0.0);
    match.round().player().place({{0.0, 1.0, 0.0}, {}});

    match.request_reset();

    CHECK(match.round().player().position().length() < 2.0);
}

TEST_CASE("the camera stays with the player until the wreck, then goes round") {
    Match match(a_round(Contest::Hill, 2), 0.0);
    CHECK(match.watched() == 2);
    match.watch_next(1);
    CHECK(match.watched() == 2);

    wreck(match.round().player());
    std::vector<int> seen;
    for (int i = 0; i < 4; ++i) {
        match.watch_next(1);
        seen.push_back(match.watched());
    }
    match.watch_next(-1);

    CHECK(seen == std::vector<int>{1, 3, 4, 1});
    CHECK(match.watched() == 4);
}

TEST_CASE("the camera leaves a car that's wrecked while it's watched") {
    Match match(a_round(Contest::Derby, 3), 0.0);
    wreck(match.round().player());
    match.watch_next(1);
    REQUIRE(match.watched() == 1);

    wreck(match.round().car(1));
    watch(match, 0.1);

    CHECK(match.watched() != 1);
}

TEST_CASE("the end of a round is told once") {
    Match match(a_round(Contest::Derby, 1), 0.0);
    CHECK_FALSE(match.take_finished());
    watch(match, 3.5);
    wreck(match.round().car(1));
    watch(match, 0.1);

    CHECK(match.take_finished());
    CHECK_FALSE(match.take_finished());
}

TEST_CASE("two matches play a round over the wire") {
    RoundConfig config = a_round(Contest::Race, 1);
    config.cars.push_back({true, 7, "Remote", {}});
    config.mode = RoundConfig::Mode::Host;
    Match host(config, 0.0);
    config.mode = RoundConfig::Mode::Client;
    config.local_peer = 7;
    Match client(config, 0.0);
    double now = 0.0;

    for (int i = 0; i < 60 * 6; ++i) {
        now += 1000.0 / 60.0;
        host.advance(1.0 / 60.0, now);
        client.advance(1.0 / 60.0, now);
        for (const Outgoing& out : host.take_outgoing()) {
            client.receive(kHostPeer, out.kind, out.data, now);
        }
        for (const Outgoing& out : client.take_outgoing()) {
            CHECK(out.peer == kHostPeer);
            host.receive(7, out.kind, out.data, now);
        }
    }

    CHECK(host.still_loading().empty());
    CHECK(client.round().phase() == Phase::Racing);
    CHECK(client.round().car(1).position().distance_to(host.round().car(1).position()) < 1.5);
    CHECK(client.engine_rpm(1) > 0.0);
    CHECK_FALSE(client.is_quiet(now));
    host.peer_left(7);
    host.advance(0.1, now);
    CHECK(host.take_outgoing().empty());
}

TEST_CASE("a second press in time confirms, a late one starts over") {
    ConfirmButton button;

    CHECK_FALSE(button.press());
    CHECK(button.armed());
    CHECK(button.press());
    CHECK_FALSE(button.press());
    button.tick(ConfirmButton::kSeconds + 0.1);
    CHECK_FALSE(button.press());
}

// --- The display ----------------------------------------------------------------

TEST_CASE("the display counts down and says go") {
    Match match = a_match(Contest::Hill, 1);
    CHECK(describe(match, {}).center == "3");
    CHECK(describe(match, {}).center_is_big);

    watch(match, 3.2);
    CHECK(describe(match, {}).center == "GO!");

    watch(match, 1.5);
    CHECK(describe(match, {}).center.empty());
}

TEST_CASE("the display on the hill says who is aboard") {
    Match match = a_match(Contest::Hill, 1);
    const Hud hud = describe(match, {});

    CHECK(hud.leaders == "On the trailer: nobody");
    CHECK(hud.status == "Get on the trailer!");
    CHECK(contains(hud.corner, "Truck driver: "));
    CHECK_FALSE(hud.meter);

    Result result = match.round().result();
    result.cars[0] = {0.42, true, false, false};
    match.round().set_result(result);
    const Hud riding = describe(match, {});
    CHECK(riding.leaders == "On the trailer: You 42%");
    CHECK(riding.meter == doctest::Approx(0.42));

    result.cars[0] = {0.0, false, true, false};
    match.round().set_result(result);
    CHECK(describe(match, {}).status == "LAPPED: pass the truck!");
}

TEST_CASE("the display in a race shows place, lap and leaders") {
    Match match = a_match(Contest::Race, 2);
    Result result = match.round().result();
    result.order = {1, 0, 2};
    result.cars[0].progress = 0.45;
    match.round().set_result(result);

    Hud hud = describe(match, {});
    CHECK(hud.leaders == "1. Bot1   2. You   3. Bot2");
    CHECK(hud.status == "2nd of 3");
    CHECK(hud.lap == "Lap 3 / 5");

    result.cars[1].done = true;
    match.round().set_result(result);
    CHECK(contains(describe(match, {}).status, "finish quickly"));
    result.cars[0].done = true;
    match.round().set_result(result);
    CHECK(describe(match, {}).status == "Finished 2nd!");
    result.order.clear();
    match.round().set_result(result);
    CHECK(describe(match, {}).status == "5 laps");
}

TEST_CASE("the display in a derby warns who hides") {
    Match match = a_match(Contest::Derby, 2);
    watch(match, 3.5);
    CHECK(describe(match, {}).status == "Last car running wins!");
    CHECK(describe(match, {}).leaders == "3 of 3 still running");

    Result result = match.round().result();
    result.cars[0].progress = 10.0 / 60.0;
    match.round().set_result(result);
    const Hud hud = describe(match, {});

    CHECK(contains(hud.status, "HIT SOMEBODY! Out in 10 s"));
    CHECK(hud.meter == doctest::Approx(0.5));
}

TEST_CASE("the display shows the result with the points") {
    Match match = a_match(Contest::Derby, 2);
    watch(match, 3.5);
    wreck(match.round().car(2));
    watch(match, 0.1);
    wreck(match.round().player());
    watch(match, 0.1);
    match.watch_next(1);

    const Hud hud = describe(match, {});

    CHECK(contains(hud.banner, "Bot1 wins\n2nd: You\n3rd: Bot2"));
    CHECK(contains(hud.banner, "Standings\nBot1  3\nYou  2\nBot2  1"));
    CHECK(contains(hud.banner, "Press Enter"));
    CHECK(hud.status == "WRECKED: watching Bot1 (left/right to switch)");
}

TEST_CASE("prompts and trouble take over the middle of the display") {
    RoundConfig config = a_round(Contest::Hill, 0);
    config.mode = RoundConfig::Mode::Client;
    Match client(config, 0.0);
    config.mode = RoundConfig::Mode::Host;
    config.cars.push_back({true, 9, "Zoe", {}});
    Match host(config, 0.0);

    CHECK(describe(client, {}).center == "Waiting for players...");
    CHECK(contains(describe(client, {5000.0, false, false, {}}).center, "Connection trouble"));
    CHECK(describe(client, {0.0, true, false, {}}).center == "Press Esc again to leave");
    CHECK(contains(describe(client, {}).corner, "Ping: 60 ms"));
    CHECK(describe(host, {}).center == "Waiting for Zoe...");
    CHECK(describe(host, {0.0, true, false, {}}).center == "Press Esc again to take everyone to the lobby");
    CHECK(describe(host, {0.0, false, true, {}}).center == "Press Enter again to restart the round");
    CHECK(contains(describe(host, {0.0, false, false, {"Max"}}).corner, "Max waiting to join"));
}

TEST_CASE("the dashboard shows gear, speed and damage") {
    Match match = a_match(Contest::Race, 0);
    match.round().player_driver().controls.throttle = 1.0;
    watch(match, 6.0);
    match.round().player().apply_impact({0.0, 0.0, -2.7}, 20000.0);

    const Hud hud = describe(match, {});

    CHECK(hud.speed_mph > 10);
    CHECK(hud.gear != "R");
    CHECK(hud.rpm > 700.0);
    CHECK_FALSE(hud.shift_up);
    CHECK(std::string(hud.parts[2].name) == "FRONT");
    CHECK(hud.parts[2].health < 100.0);
}
