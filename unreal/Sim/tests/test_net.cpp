// SPDX-License-Identifier: GPL-3.0-or-later
// A host and a client playing the same round over a made-up bad connection
// (game/tests/test_network.gd and scripts/net-smoke-test.sh).
#include <doctest/doctest.h>

#include "dhsim/net/client.hpp"
#include "dhsim/net/host.hpp"
#include "round_helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

constexpr double kTickMs = SnapshotClock::kTickMs;
constexpr int kPeer = 7;

// Delays packets, some more than others, and drops the odd one. Reliable ones
// get through whatever happens.
class Link {
public:
    Link(double delay_ms, double jitter_ms, double loss, std::uint64_t seed)
        : delay_(delay_ms), jitter_(jitter_ms), loss_(loss), random_(seed) {}

    void send(Packet kind, const Bytes& data, bool reliable, double now) {
        if (reliable || random_.unit() >= loss_) {
            packets_.push_back({now + delay_ + random_.unit() * jitter_, kind, data});
        }
    }
    template <typename Deliver>
    void deliver(double now, Deliver&& to) {
        for (std::size_t i = 0; i < packets_.size();) {
            if (packets_[i].at <= now) {
                const Item item = packets_[i];
                packets_.erase(packets_.begin() + static_cast<std::ptrdiff_t>(i));
                to(item.kind, item.data);
            } else {
                ++i;
            }
        }
    }

private:
    struct Item {
        double at;
        Packet kind;
        Bytes data;
    };
    double delay_;
    double jitter_;
    double loss_;
    Random random_;
    std::vector<Item> packets_;
};

struct Game {
    static RoundConfig config(Contest contest, int bots, RoundConfig::Mode mode) {
        RoundConfig c = a_round(contest, bots, 11);
        c.cars.push_back({true, kPeer, "Remote", {}});
        c.mode = mode;
        c.round_id = 3;
        if (mode == RoundConfig::Mode::Client) {
            c.local_peer = kPeer;
        }
        return c;
    }

    Game(Contest contest, int bots, double delay_ms, double jitter_ms, double loss, bool autopilot = false)
        : host_round(config(contest, bots, RoundConfig::Mode::Host)), client_round([&] {
              RoundConfig c = config(contest, bots, RoundConfig::Mode::Client);
              c.autopilot = autopilot;
              return c;
          }()),
          host(host_round), client(client_round, 0.0), down(delay_ms, jitter_ms, loss, 1), up(delay_ms, jitter_ms, loss, 2) {}

    void tick() {
        now += kTickMs;
        up.deliver(now, [&](Packet, const Bytes& data) { host.receive_input(kPeer, data); });
        host_round.before_step();
        for (const Outgoing& out : host.tick(host_round.take_impacts())) {
            down.send(out.kind, out.data, out.reliable, now);
        }
        host_round.world().step(kTickSeconds);

        down.deliver(now, [&](Packet kind, const Bytes& data) {
            if (kind == Packet::Snapshot) {
                client.receive_snapshot(data, now);
            } else {
                client.receive_impact(data);
            }
        });
        client_round.before_step();
        if (const auto input = client.tick(now)) {
            up.send(Packet::Input, *input, false, now);
        }
        client_round.world().step(kTickSeconds);
    }
    void run(double seconds) {
        for (int i = 0; i < static_cast<int>(seconds * 120.0); ++i) {
            tick();
        }
    }
    double mean_error() const { return client.quality().error_sum / std::max(client.quality().corrections, 1); }

    Round host_round;
    Round client_round;
    HostNet host;
    ClientNet client;
    Link down;
    Link up;
    double now = 1000.0;
};

}  // namespace

TEST_CASE("the clock recovers after the host stutters") {
    SnapshotClock clock;
    double now = 1000.0;
    std::uint32_t tick = 0;
    const auto steady = [&](int count) {
        for (int i = 0; i < count; ++i) {
            tick += 4;
            now += 4 * kTickMs;
            clock.add(tick, now + 20.0);
        }
    };
    steady(60);

    now += 2000.0;
    steady(15);

    CHECK(std::fabs(clock.estimate(now + 20.0) - tick) < 0.5);
}

TEST_CASE("the clock runs evenly when steps share a frame") {
    SnapshotClock clock;
    clock.add(1000, 5000.0);
    double last = clock.advance(5000.0);
    double uneven = 0.0;

    for (int step = 0; step < 400; ++step) {
        const double tick = clock.advance(5000.0 + step / 4 * 4 * kTickMs);
        uneven = std::max(uneven, std::fabs(tick - last - 1.0));
        last = tick;
    }

    CHECK(uneven <= SnapshotClock::kMaxNudge + 1e-6);
}

TEST_CASE("a carried position follows a bend") {
    const double radius = 12.0 / 0.5;

    const Vec3 at = carry_position({}, {0.0, 0.0, -12.0}, {0.0, 0.5, 0.0}, 0.2);

    CHECK(at.distance_to({-radius * (1.0 - std::cos(0.1)), 0.0, -radius * std::sin(0.1)}) < 0.02);
    CHECK(to_degrees(signed_angle({0.0, 0.0, -1.0}, carry_rotation({}, {0.0, 0.5, 0.0}, 0.2).forward(), kUp)) ==
          doctest::Approx(to_degrees(0.1)));
}

TEST_CASE("the round waits until the other player has loaded it") {
    Game game(Contest::Race, 1, 20.0, 0.0, 0.0);
    play(game.host_round, 1.0);
    REQUIRE(game.host_round.phase() == Phase::Waiting);
    CHECK(game.host.still_loading() == std::vector<std::string>{"Remote"});

    game.run(0.5);

    CHECK(game.host.still_loading().empty());
    CHECK(game.host_round.phase() == Phase::Countdown);
    CHECK(game.client_round.phase() == Phase::Countdown);
}

TEST_CASE("inputs from the last round are ignored") {
    Game game(Contest::Race, 1, 20.0, 0.0, 0.0);

    game.host.receive_input(kPeer, write_input(2, {5000, 1.0, 0.0, 0.0, false, false, 1}));
    CHECK_FALSE(game.host.still_loading().empty());
    game.host.receive_input(kPeer, write_input(3, {1, 1.0, 0.0, 0.0, false, false, 1}));

    CHECK(game.host.still_loading().empty());
    CHECK(game.host_round.last_sequence(kPeer) == 1);
}

TEST_CASE("a stranger's input drives nobody") {
    Game game(Contest::Race, 1, 20.0, 0.0, 0.0);

    game.host.receive_input(55, write_input(3, {1, 1.0, 0.0, 0.0, false, false, 1}));

    CHECK_FALSE(game.host.still_loading().empty());
    CHECK(game.host_round.last_sequence(55) == 0);
}

TEST_CASE("the predicted car stays close to the host's at 100 ms and 2% loss") {
    Game game(Contest::Race, 3, 50.0, 10.0, 0.02, true);

    game.run(40.0);

    CAPTURE(game.mean_error());
    CAPTURE(game.client.quality().error_max);
    CHECK(game.client_round.phase() == Phase::Racing);
    CHECK(game.client.quality().corrections > 800);
    CHECK(game.mean_error() < 0.1);
    CHECK(game.client.quality().hard_snaps <= 2);
    CHECK(game.client.ping_ms() == doctest::Approx(110.0).epsilon(0.25));
    CHECK(game.client_round.result().cars[4].progress > 0.1);
}

TEST_CASE("the other cars are shown near where the host has them") {
    Game game(Contest::Hill, 3, 50.0, 10.0, 0.02);
    game.run(8.0);
    double error = 0.0;
    int count = 0;
    std::vector<std::vector<Vec3>> host_was;

    for (int i = 0; i < 1200; ++i) {
        game.tick();
        // What's shown now is a one-way trip ahead of the host's own clock.
        for (std::size_t b = 0; b < game.host_round.bodies().size(); ++b) {
            if (game.client_round.bodies()[b] != &game.client_round.player()) {
                error += game.client_round.bodies()[b]->position().distance_to(
                    game.host_round.bodies()[b]->position() + game.host_round.bodies()[b]->velocity() * 0.055);
                ++count;
            }
        }
    }

    CHECK(error / count < 0.4);
}

TEST_CASE("a reset asked for by a client puts the car back once") {
    Game game(Contest::Race, 0, 40.0, 0.0, 0.0);
    game.run(6.0);
    Vehicle& theirs = game.host_round.car(1);
    theirs.place(game.host_round.track().transform_at(100.0).moved({0.0, 6.0, 0.0}));

    game.client.request_reset();
    int jumps = 0;
    for (int i = 0; i < 240; ++i) {
        game.tick();
        jumps += static_cast<int>(game.host_round.take_jumps().size());
    }

    CHECK(jumps == 1);
    CHECK(game.client_round.player().position().distance_to(theirs.position()) < 0.5);
}

TEST_CASE("crashes and damage reach the client") {
    Game game(Contest::Derby, 5, 40.0, 5.0, 0.02);

    std::size_t crashes = 0;
    for (int i = 0; i < 120 * 30; ++i) {
        game.tick();
        crashes += game.client_round.take_impacts().size();
    }

    CHECK(crashes > 3);
    for (int id = 0; id < game.host_round.car_count(); ++id) {
        CHECK(game.client_round.car(id).alive() == game.host_round.car(id).alive());
    }
}

TEST_CASE("a client's car carried on the trailer follows the host") {
    Game game(Contest::Hill, 0, 50.0, 5.0, 0.0);
    game.run(6.0);
    const Rig& rig = *game.host_round.rig();
    const Vehicle& trailer = rig.trailer();
    Vehicle& theirs = game.host_round.car(1);
    theirs.place(trailer.transform() * Transform{{0.0, 1.0, 0.0}, {}});
    game.host_round.world().set_velocity(theirs.body(), trailer.velocity(), {});

    game.run(1.5);

    REQUIRE(rig.carries(theirs));
    const Vehicle& shown = game.client_round.player();
    CHECK(shown.world().is_kinematic(shown.body()));
    const Vec3 on_host = trailer.transform().to_local(theirs.position());
    const Vec3 on_client = game.client_round.rig()->trailer().transform().to_local(shown.position());
    CHECK(on_client.distance_to(on_host) < 0.4);

    theirs.place(game.host_round.track().transform_at(200.0, 3.0).moved({0.0, 0.8, 0.0}));
    game.run(1.0);
    CHECK_FALSE(shown.world().is_kinematic(shown.body()));
}

TEST_CASE("a client notices when the host goes quiet") {
    Game game(Contest::Race, 0, 20.0, 0.0, 0.0);
    game.run(1.0);

    CHECK_FALSE(game.client.is_quiet(game.now));
    CHECK(game.client.is_quiet(game.now + 1500.0));
}

TEST_CASE("the round goes on when a player leaves") {
    Game game(Contest::Race, 1, 20.0, 0.0, 0.0);

    game.host.peer_left(kPeer);
    game.host.tick({});
    play(game.host_round, 4.0);

    CHECK(game.host_round.phase() == Phase::Racing);
    CHECK(game.host.tick({}).empty());
}
