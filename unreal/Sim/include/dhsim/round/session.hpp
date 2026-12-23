// SPDX-License-Identifier: GPL-3.0-or-later
// Who is playing, in what car, and with how many points: everything that
// outlives a round. Whatever comes from another machine is cleaned here.
#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "dhsim/random.hpp"
#include "dhsim/track/track.hpp"

namespace dh::game {

enum class Contest : int { Hill, Race, Derby, Count };

constexpr int kMaxCars = 16;
constexpr int kMaxPlayers = 16;
constexpr int kMaxNameLength = 20;  // characters
constexpr int kStyleCount = 6;      // car body styles
constexpr int kMaxNumber = 99;      // on the doors
constexpr int kMaxScore = 9999;
constexpr int kMaxScoreEntries = 64;
constexpr int kHostPeer = 1;

struct Color {
    double r = 1.0, g = 1.0, b = 1.0;
};

// How a player's car looks.
struct Look {
    Color paint{0.6, 0.1, 0.07};
    int style = 0;
    int number = 7;
};

struct CarSpec {
    bool human = false;
    int peer = 0;  // whose, for a human
    std::string name;
    Look look;
};

using Scores = std::map<std::string, int>;

// UTF-8 without control characters or broken bytes, trimmed, at most
// kMaxNameLength characters. "Driver" if nothing is left.
std::string clean_name(std::string_view raw);
Look clean_look(const Look& raw);
// `raw` if it names one of the choices, else the first one.
template <typename Choice>
Choice clean_choice(int raw, int count = static_cast<int>(Choice::Count)) {
    return raw >= 0 && raw < count ? static_cast<Choice>(raw) : static_cast<Choice>(0);
}

// The key a car's points are kept under: by name, which the host keeps
// unique, so points survive a reconnect.
std::string score_key(const CarSpec& car);
// `base` plus the points for a finished round. `placed`: car ids, best first.
Scores with_result(const Scores& base, Contest contest, const std::vector<CarSpec>& cars, const std::vector<int>& placed);

// The players in the game, kept by the host. Peer ids are the caller's; the
// host is kHostPeer.
class Roster {
public:
    struct Player {
        std::string name;
        Look look;
    };
    enum class Refusal { None, WrongVersion, Full };

    explicit Roster(std::string version) : version_(std::move(version)) {}

    // Lets a player in, or changes the car of one who's in already. Names are
    // cleaned and made unique.
    Refusal join(int peer, std::string_view name, const Look& look, std::string_view version);
    bool leave(int peer) { return players_.erase(peer) > 0; }
    bool has(int peer) const { return players_.count(peer) > 0; }
    const std::map<int, Player>& players() const { return players_; }

private:
    std::string unique_name(std::string_view wanted, int peer) const;

    std::string version_;
    std::map<int, Player> players_;
};

// The starting list: everyone in the roster, then `bots` of ours.
std::vector<CarSpec> entry_list(const Roster& roster, int bots, Random& random);

}  // namespace dh::game
