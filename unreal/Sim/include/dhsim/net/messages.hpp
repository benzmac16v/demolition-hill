// SPDX-License-Identifier: GPL-3.0-or-later
// What host and clients say to each other, and how it's written down.
// Everything read here may come from a hostile machine: a parse function
// either returns something that's safe to use or nothing at all.
#pragma once

#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "dh/net/snapshot_codec.hpp"
#include "dhsim/round/drivers.hpp"
#include "dhsim/round/round.hpp"

namespace dh::game {

using Bytes = std::vector<std::uint8_t>;

// Goes up with any change to the formats below.
constexpr std::uint8_t kProtocolVersion = 1;

// Client to host, on arrival and after changing cars. Reliable.
struct JoinRequest {
    std::string version;  // of the game
    std::string name;
    Look look;
};
Bytes write(const JoinRequest& join);
std::optional<JoinRequest> parse_join(const Bytes& data);

// Host to each client: load this round. Reliable. `config.local_peer` is the
// receiver's own; mode, autopilot and head start aren't sent.
Bytes write_start(const RoundConfig& config);
std::optional<RoundConfig> parse_start(const Bytes& data);

// Host to each client: we're in the lobby (so any round is over), this is who
// is here and what comes next. Reliable.
struct LobbyInfo {
    Contest contest = Contest::Hill;
    Layout layout = Layout::Oval;
    Paving paving = Paving::Dirt;
    int bots = 0;
    std::vector<std::string> players;
};
Bytes write(const LobbyInfo& lobby);
std::optional<LobbyInfo> parse_lobby(const Bytes& data);

// Client to host, 60 a second. Unreliable: the next one replaces it.
Bytes write_input(std::uint8_t round_id, const RemoteInput& input);
std::optional<RemoteInput> parse_input(const Bytes& data, std::uint8_t round_id);

// Host to client: a crash. Reliable if it left a dent.
Bytes write_impact(std::uint8_t round_id, const Round::CarImpact& impact);
std::optional<Round::CarImpact> parse_impact(const Bytes& data, std::uint8_t round_id, int car_count);

// Host to client, 30 a second: the whole state of the round. Unreliable.
struct Snapshot {
    std::uint32_t tick = 0;     // the host's
    std::uint16_t acknowledged = 0;  // the newest input of the receiver's it has used
    Phase phase = Phase::Waiting;
    double countdown = 0.0;
    Result result;
    std::vector<bool> alive;
    std::vector<bool> on_trailer;
    std::vector<DamageState> damage;  // only now and then; else empty
    // Truck and trailer if there are any, then the cars.
    std::vector<dh::net::BodyState> bodies;
};
Bytes write(const Snapshot& snapshot, std::uint8_t round_id);
// `car_count` and `body_count`: how many our round has.
std::optional<Snapshot> parse_snapshot(const Bytes& data, std::uint8_t round_id, int car_count, int body_count);

// Which packet it is, for sending them all through one door. No honest packet
// is bigger than kMaxPacket bytes.
constexpr std::size_t kMaxPacket = 8192;
enum class Packet : std::uint8_t { Join, Lobby, Start, Input, Impact, Snapshot, Count };

}  // namespace dh::game
