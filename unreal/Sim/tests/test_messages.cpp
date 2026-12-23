// SPDX-License-Identifier: GPL-3.0-or-later
// Everything read from other machines: what's sent arrives, and nothing
// that's been cut short, padded or made up gets through as something unsafe.
#include <doctest/doctest.h>

#include <limits>

#include "dhsim/net/messages.hpp"
#include "dhsim/random.hpp"

using namespace dh::game;

namespace {

RoundConfig a_start() {
    RoundConfig config;
    config.round_id = 9;
    config.contest = Contest::Race;
    config.layout = Layout::Road;
    config.paving = Paving::Snow;
    config.seed = 0xDEADBEEF;
    config.local_peer = 7;
    config.cars = {{true, 1, "Ann", {{1.0, 0.0, 0.2}, 2, 42}}, {true, 7, "Bo", {}}, {false, 0, "Rusty", {}}};
    config.scores = {{"p:Ann", 5}, {"bot:Rusty", 1}};
    return config;
}

Snapshot a_snapshot(bool with_damage) {
    Snapshot s;
    s.tick = 123456;
    s.acknowledged = 65000;
    s.phase = Phase::Racing;
    s.result.truck_laps = 1.25;
    s.result.winner = 1;
    s.result.order = {1, 0};
    s.result.cars = {{0.5, true, false, false}, {1.0, false, true, true}};
    s.alive = {true, false};
    s.on_trailer = {false, true};
    if (with_damage) {
        s.damage = {{1, 2, 3}, {4, 5, 6}};
    }
    s.bodies.resize(4);
    s.bodies[2].position = {10.5F, 0.8F, -40.25F};
    return s;
}

// Every way of cutting a message short, and one byte too many.
template <typename Parse>
int accepted_when_damaged(const Bytes& good, Parse&& parse) {
    int accepted = 0;
    for (std::size_t size = 0; size < good.size(); ++size) {
        accepted += parse(Bytes(good.begin(), good.begin() + static_cast<std::ptrdiff_t>(size))) ? 1 : 0;
    }
    Bytes longer = good;
    longer.push_back(0);
    return accepted + (parse(longer) ? 1 : 0);
}

}  // namespace

TEST_CASE("a join request arrives cleaned up") {
    const auto join = parse_join(write(JoinRequest{"0.4.1", " Joe\a ", {{0.2, 0.4, 0.6}, 50, 12}}));

    REQUIRE(join);
    CHECK(join->version == "0.4.1");
    CHECK(join->name == "Joe");
    CHECK(join->look.style == kStyleCount - 1);
    CHECK(join->look.number == 12);
    CHECK(join->look.paint.g == doctest::Approx(0.4));
}

TEST_CASE("a round start arrives as it was sent") {
    const RoundConfig sent = a_start();

    const auto got = parse_start(write_start(sent));

    REQUIRE(got);
    CHECK(got->mode == RoundConfig::Mode::Client);
    CHECK(got->round_id == 9);
    CHECK(got->contest == Contest::Race);
    CHECK(got->layout == Layout::Road);
    CHECK(got->paving == Paving::Snow);
    CHECK(got->seed == 0xDEADBEEF);
    CHECK(got->local_peer == 7);
    REQUIRE(got->cars.size() == 3);
    CHECK(got->cars[0].name == "Ann");
    CHECK(got->cars[0].look.number == 42);
    CHECK_FALSE(got->cars[2].human);
    CHECK(got->scores == sent.scores);
}

TEST_CASE("a round start that makes no sense is refused") {
    const Bytes good = write_start(a_start());
    const auto with = [&](std::size_t at, std::uint8_t value) {
        Bytes bad = good;
        bad[at] = value;
        return parse_start(bad).has_value();
    };
    RoundConfig without_us = a_start();
    without_us.local_peer = 99;
    RoundConfig nobody = a_start();
    nobody.cars.clear();

    CHECK(with(1, 200));        // round ids are free
    CHECK_FALSE(with(0, 200));  // another protocol
    CHECK_FALSE(with(2, 3));    // no such contest
    CHECK_FALSE(with(3, 4));    // no such track
    CHECK_FALSE(with(4, 3));    // no such surface
    CHECK_FALSE(with(13, 40));  // too many cars
    CHECK_FALSE(with(14, 2));   // neither human nor bot
    CHECK_FALSE(parse_start(write_start(without_us)));
    CHECK_FALSE(parse_start(write_start(nobody)));
}

TEST_CASE("the lobby arrives with names cleaned and choices in range") {
    LobbyInfo sent;
    sent.contest = Contest::Derby;
    sent.layout = Layout::Arena;  // not one a host can choose
    sent.paving = Paving::Snow;
    sent.bots = 200;
    sent.players = {"Ann", "Bo\a"};

    const auto got = parse_lobby(write(sent));

    REQUIRE(got);
    CHECK(got->contest == Contest::Derby);
    CHECK(got->layout == Layout::Oval);
    CHECK(got->paving == Paving::Snow);
    CHECK(got->bots == kMaxCars);
    CHECK(got->players == std::vector<std::string>{"Ann", "Bo"});
}

TEST_CASE("the biggest honest packets fit the limit") {
    RoundConfig start = a_start();
    start.cars.assign(kMaxCars, {true, 7, std::string(80, 'x'), {}});
    for (int i = 0; i < 100; ++i) {
        start.scores["p:" + std::string(78, 'x') + std::to_string(i)] = i;
    }

    CHECK(write_start(start).size() < kMaxPacket);
}

TEST_CASE("an input arrives as it was sent") {
    const auto got = parse_input(write_input(5, {4660, 1.0, 0.5, -1.0, true, true, -1}), 5);

    REQUIRE(got);
    CHECK(got->sequence == 4660);
    CHECK(got->throttle == 1.0);
    CHECK(got->brake == doctest::Approx(0.5).epsilon(0.01));
    CHECK(got->steer == -1.0);
    CHECK(got->handbrake);
    CHECK(got->reset);
    CHECK(got->gear == -1);
}

TEST_CASE("inputs and crashes of another round are refused") {
    Round::CarImpact impact;

    CHECK_FALSE(parse_input(write_input(4, {}), 5));
    CHECK_FALSE(parse_impact(write_impact(4, impact), 5, 2));
    CHECK_FALSE(parse_snapshot(write(a_snapshot(false), 4), 5, 2, 4));
}

TEST_CASE("the extreme steering byte stays in range") {
    Bytes data = write_input(1, {});
    data[5] = 0x80;

    CHECK(parse_input(data, 1)->steer == -1.0);
}

TEST_CASE("a crash arrives, with its point kept near the car") {
    const auto got = parse_impact(write_impact(5, {1, {{300.0, 400.0, 0.0}, {0.0, 0.0, 8.0}, 20000.0, 12.5}}), 5, 2);

    REQUIRE(got);
    CHECK(got->car == 1);
    CHECK(got->impact.point.length() == doctest::Approx(5.0));
    CHECK(got->impact.normal.length() == doctest::Approx(1.0));
    CHECK(got->impact.impulse == doctest::Approx(20000.0));
    CHECK(got->impact.damage == doctest::Approx(12.5));
}

TEST_CASE("a crash with impossible numbers or no such car is refused") {
    const double nan = std::numeric_limits<double>::quiet_NaN();

    CHECK_FALSE(parse_impact(write_impact(5, {2, {}}), 5, 2));
    CHECK_FALSE(parse_impact(write_impact(5, {0, {{nan, 0.0, 0.0}, {}, 1.0, 1.0}}), 5, 2));
    CHECK_FALSE(parse_impact(write_impact(5, {0, {{}, {}, kInfinity, 1.0}}), 5, 2));
}

TEST_CASE("a snapshot arrives as it was sent") {
    for (const bool with_damage : {false, true}) {
        const Snapshot sent = a_snapshot(with_damage);

        const auto got = parse_snapshot(write(sent, 5), 5, 2, 4);

        REQUIRE(got);
        CHECK(got->tick == 123456);
        CHECK(got->acknowledged == 65000);
        CHECK(got->phase == Phase::Racing);
        CHECK(got->result.truck_laps == doctest::Approx(1.25));
        CHECK(got->result.winner == 1);
        CHECK(got->result.second == -1);
        CHECK(got->result.order == std::vector<int>{1, 0});
        CHECK(got->result.cars[0].holding);
        CHECK(got->result.cars[1].lapped);
        CHECK(got->result.cars[1].done);
        CHECK(got->alive == sent.alive);
        CHECK(got->on_trailer == sent.on_trailer);
        CHECK(got->damage == sent.damage);
        CHECK(std::fabs(static_cast<double>(got->bodies[2].position[0]) - 10.5) < 0.01);
    }
}

TEST_CASE("the countdown is sent in tenths and never as racing") {
    Snapshot s = a_snapshot(false);
    s.phase = Phase::Countdown;
    s.countdown = 0.001;
    CHECK(parse_snapshot(write(s, 5), 5, 2, 4)->phase == Phase::Countdown);

    s.countdown = 2.34;
    CHECK(parse_snapshot(write(s, 5), 5, 2, 4)->countdown == doctest::Approx(2.4));

    s.phase = Phase::Waiting;
    CHECK(parse_snapshot(write(s, 5), 5, 2, 4)->phase == Phase::Waiting);
}

TEST_CASE("a snapshot of another field is refused") {
    const Bytes data = write(a_snapshot(false), 5);

    CHECK_FALSE(parse_snapshot(data, 5, 3, 5));
    CHECK_FALSE(parse_snapshot(data, 5, 2, 2));
}

TEST_CASE("messages cut short or too long are refused") {
    CHECK(accepted_when_damaged(write(JoinRequest{"1", "A", {}}), [](const Bytes& b) { return parse_join(b).has_value(); }) == 0);
    CHECK(accepted_when_damaged(write_start(a_start()), [](const Bytes& b) { return parse_start(b).has_value(); }) == 0);
    CHECK(accepted_when_damaged(write(LobbyInfo{}), [](const Bytes& b) { return parse_lobby(b).has_value(); }) == 0);
    CHECK(accepted_when_damaged(write_input(5, {}), [](const Bytes& b) { return parse_input(b, 5).has_value(); }) == 0);
    CHECK(accepted_when_damaged(write_impact(5, {}), [](const Bytes& b) { return parse_impact(b, 5, 2).has_value(); }) == 0);
    CHECK(accepted_when_damaged(write(a_snapshot(true), 5),
                                [](const Bytes& b) { return parse_snapshot(b, 5, 2, 4).has_value(); }) == 0);
}

TEST_CASE("random changes never get an unsafe message through") {
    Random random(99);
    const Bytes snapshot = write(a_snapshot(true), 5);
    const Bytes start = write_start(a_start());

    for (int i = 0; i < 20000; ++i) {
        Bytes a = snapshot;
        Bytes b = start;
        for (int k = random.between_int(1, 4); k > 0; --k) {
            a[static_cast<std::size_t>(random.between_int(2, static_cast<int>(a.size()) - 1))] =
                static_cast<std::uint8_t>(random.between_int(0, 255));
            b[static_cast<std::size_t>(random.between_int(1, static_cast<int>(b.size()) - 1))] =
                static_cast<std::uint8_t>(random.between_int(0, 255));
        }
        if (const auto s = parse_snapshot(a, 5, 2, 4)) {
            REQUIRE(std::isfinite(s->result.truck_laps));
            REQUIRE(s->result.winner < 2);
            REQUIRE(s->bodies.size() == 4);
            for (const auto& body : s->bodies) {
                REQUIRE(std::isfinite(body.position[0] + body.linear_velocity[1] + body.angular_velocity[2] + body.rotation[3]));
            }
            for (const int id : s->result.order) {
                REQUIRE((id >= 0 && id < 2));
            }
        }
        if (const auto c = parse_start(b)) {
            REQUIRE((!c->cars.empty() && c->cars.size() <= kMaxCars));
            for (const CarSpec& car : c->cars) {
                REQUIRE((car.look.style < kStyleCount && car.look.number <= kMaxNumber && !car.name.empty()));
            }
        }
    }
}
