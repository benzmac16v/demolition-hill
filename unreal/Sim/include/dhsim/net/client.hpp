// SPDX-License-Identifier: GPL-3.0-or-later
// A client's end of a networked round.
//
// Its own car is predicted: it runs real physics here and is nudged toward
// the host's state, compared against its own history at the same moment (soft
// reconciliation, no rollback). That puts it one round trip ahead of the
// newest snapshot, so every other body is carried forward to the same moment:
// cars are heavy and change course slowly, and what you see is then where you
// hit it. When a snapshot shows the guess was off, the difference is eased
// out instead of jumping. While riding the trailer (or wrecked) the car
// follows the host like the others: riding is mostly holding still, and this
// keeps prediction from sliding it round the deck.
#pragma once

#include <deque>
#include <optional>
#include <unordered_map>
#include <vector>

#include "dhsim/net/messages.hpp"
#include "dhsim/net/snapshot_clock.hpp"

namespace dh::game {

class ClientNet {
public:
    // `round` has to be a client's. `now_ms`, here and below: a clock that
    // only goes forward.
    ClientNet(Round& round, double now_ms);

    void receive_snapshot(const Bytes& data, double now_ms);
    void receive_impact(const Bytes& data);

    // Every tick, between Round::before_step and World::step. Returns an
    // input packet when it's time for one.
    std::optional<Bytes> tick(double now_ms);

    // Asks the host to put our car back on the track.
    void request_reset();

    // Smoothed round trip to the host.
    double ping_ms() const;
    // Nothing has come from the host for a while.
    bool is_quiet(double now_ms) const;
    // The engine speed of a body as the host last told it, for its sound.
    double engine_rpm(int body) const;

    // How well the prediction does: how far our car was from where the host
    // had it at the same moment.
    struct Quality {
        int corrections = 0;
        double error_sum = 0.0;  // m
        double error_max = 0.0;
        int hard_snaps = 0;
    };
    const Quality& quality() const { return quality_; }

private:
    struct Pose {
        Vec3 position;
        Quat rotation;
        Vec3 linear;
        Vec3 angular;
    };
    struct Moment {
        double at;  // host tick
        Pose pose;
    };
    struct Ease {
        Vec3 position;  // shown minus predicted
        Quat rotation;
    };
    struct Received {
        Snapshot snapshot;
        std::vector<Pose> bodies;
    };

    void apply_state(const Snapshot& s);
    void measure_round_trip(std::uint16_t acknowledged, double now_ms);
    void reconcile();
    void correct(const Received& now, const Pose& past);
    void ease_into(const Received& next);
    void hand_over();
    void show(double now_ms);
    void remember();
    Pose carried(const Received& from, std::size_t body) const;
    std::optional<Pose> own_state_at(double host_tick) const;
    std::size_t own_body() const { return first_ + static_cast<std::size_t>(round_.player_id()); }
    Vehicle& body(std::size_t index) const { return *round_.bodies()[index]; }
    Bytes next_input(double now_ms);

    Round& round_;
    std::size_t first_;  // body index of the first car
    std::optional<Received> newest_;
    bool unreconciled_ = false;
    SnapshotClock clock_;
    double present_ = 0.0;  // host tick our car (and the view) is at
    std::vector<Ease> ease_;
    std::deque<Moment> history_;  // our own car
    double heard_ms_;
    double rtt_ms_ = -1.0;  // -1 until measured
    std::unordered_map<std::uint16_t, double> sent_;  // when each input left
    std::uint16_t sequence_ = 0;
    int last_acknowledged_ = -1;
    std::uint32_t tick_ = 0;
    int reset_repeats_ = 0;
    bool following_ = false;  // our car is where the host says, not predicted
    int off_trailer_ = 0;     // snapshots
    Quality quality_;
};

// Where something will be `seconds` later if it holds its speed and keeps
// turning as it was.
Vec3 carry_position(const Vec3& at, const Vec3& linear, const Vec3& angular, double seconds);
Quat carry_rotation(const Quat& rotation, const Vec3& angular, double seconds);

}  // namespace dh::game
