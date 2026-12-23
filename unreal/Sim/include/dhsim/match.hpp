// SPDX-License-Identifier: GPL-3.0-or-later
// A round as a game engine wants it: give it the time that has passed and the
// packets that have arrived, and ask it where to draw things. Everything
// inside runs at a fixed 120 ticks a second whatever the frame rate.
#pragma once

#include <memory>
#include <vector>

#include "dhsim/net/client.hpp"
#include "dhsim/net/host.hpp"
#include "dhsim/round/round.hpp"

namespace dh::game {

class Match {
public:
    // Slower than this many ticks a frame and the game slows down instead of
    // falling further and further behind.
    static constexpr int kMaxTicksPerFrame = 8;

    // `now_ms`, here and below: a clock that only goes forward.
    Match(RoundConfig config, double now_ms);

    void advance(double seconds, double now_ms);

    Round& round() { return round_; }
    const Round& round() const { return round_; }

    // --- Drawing. Bodies are numbered as in Round::bodies(). ---
    int body_count() const { return static_cast<int>(round_.bodies().size()); }
    int body_of_car(int id) const { return id + body_count() - round_.car_count(); }
    // Where a body is now, between the last two ticks.
    Transform pose(int body) const;
    // For its engine's sound; copies of cars elsewhere don't run their own.
    double engine_rpm(int body) const;

    // --- Whom the camera follows: ourselves, or once wrecked anyone. ---
    int watched() const { return watched_; }
    void watch_next(int step);

    // --- The network ---
    void receive(int peer, Packet kind, const Bytes& data, double now_ms);
    std::vector<Outgoing> take_outgoing() { return std::exchange(outgoing_, {}); }
    void peer_left(int peer);
    std::vector<std::string> still_loading() const { return host_ ? host_->still_loading() : std::vector<std::string>{}; }
    double ping_ms() const { return client_ ? client_->ping_ms() : 0.0; }
    bool is_quiet(double now_ms) const { return client_ && client_->is_quiet(now_ms); }

    // Puts the player's car back on the track, or asks the host to.
    void request_reset();

    // --- Since the last call ---
    std::vector<Round::CarImpact> take_impacts() { return std::exchange(impacts_, {}); }
    // True once, when the round is decided.
    bool take_finished();

    double seconds_racing() const { return seconds_racing_; }

private:
    void tick(double now_ms);
    void remember_poses();
    std::vector<int> watchable() const;

    Round round_;
    std::unique_ptr<HostNet> host_;
    std::unique_ptr<ClientNet> client_;
    double owed_ = 0.0;  // s not simulated yet
    std::vector<Transform> before_;
    std::vector<Transform> after_;
    std::vector<Outgoing> outgoing_;
    std::vector<Round::CarImpact> impacts_;
    int watched_;
    double seconds_racing_ = 0.0;
    bool finish_seen_ = false;
};

// Something drastic that takes two presses, the second soon after the first.
class ConfirmButton {
public:
    static constexpr double kSeconds = 2.5;

    // True if this press is the second one.
    bool press() {
        const bool confirmed = left_ > 0.0;
        left_ = confirmed ? 0.0 : kSeconds;
        return confirmed;
    }
    void tick(double seconds) { left_ = std::max(left_ - seconds, 0.0); }
    bool armed() const { return left_ > 0.0; }

private:
    double left_ = 0.0;
};

}  // namespace dh::game
