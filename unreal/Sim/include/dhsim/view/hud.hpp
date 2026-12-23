// SPDX-License-Identifier: GPL-3.0-or-later
// What the head-up display says, whatever draws it.
#pragma once

#include <array>
#include <optional>
#include <string>
#include <vector>

#include "dhsim/match.hpp"

namespace dh::game {

struct Hud {
    std::string center;       // 3, 2, 1, GO! and anything urgent
    bool center_is_big = false;
    std::string corner;       // the event and the connection
    std::string leaders;      // who is ahead, or aboard
    std::string status;       // what you should be doing
    std::optional<double> meter;  // 0..1, under the status
    std::string banner;       // the result; empty until there is one

    int speed_mph = 0;
    std::string gear;
    double rpm = 0.0;
    bool shift_up = false;    // a manual gearbox wants the next gear
    std::string lap;
    struct Part {
        const char* name;
        double health;  // 0..100
    };
    std::array<Part, 6> parts{};
};

// What the game around the round knows.
struct HudContext {
    double now_ms = 0.0;
    bool leaving = false;     // Esc has been pressed once
    bool restarting = false;  // Enter has been pressed once
    std::vector<std::string> waiting_to_join;  // in the lobby, for the next round
};

Hud describe(const Match& match, const HudContext& context);

}  // namespace dh::game
