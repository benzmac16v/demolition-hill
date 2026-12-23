// SPDX-License-Identifier: GPL-3.0-or-later
// The host's end of a networked round: takes in the players' inputs, sends
// out snapshots and crashes. Carrying the packets is the caller's job.
#pragma once

#include <set>
#include <string>
#include <vector>

#include "dhsim/net/messages.hpp"

namespace dh::game {

struct Outgoing {
    int peer = 0;
    Packet kind = Packet::Snapshot;
    bool reliable = false;
    Bytes data;
};

class HostNet {
public:
    static constexpr int kSnapshotInterval = 4;  // ticks: 30 a second
    static constexpr int kDamageEvery = 10;      // snapshots

    explicit HostNet(Round& round);

    // An input packet from `peer`.
    void receive_input(int peer, const Bytes& data);
    void peer_left(int peer) { peers_.erase(peer); }

    // Every tick, between Round::before_step and World::step. `impacts` are
    // the round's since the last call. Returns what has to be sent.
    std::vector<Outgoing> tick(const std::vector<Round::CarImpact>& impacts);

    // Names of the players whose game hasn't loaded the round yet.
    std::vector<std::string> still_loading() const;

private:
    Snapshot snapshot();

    Round& round_;
    std::set<int> peers_;  // connected, with a car in this round
    std::set<int> ready_;  // have sent input, so they've loaded it
    std::uint32_t tick_ = 0;
    int snapshots_ = 0;
};

}  // namespace dh::game
