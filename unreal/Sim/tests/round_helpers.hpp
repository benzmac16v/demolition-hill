// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "dhsim/round/round.hpp"

namespace dh::game::testing {

// One human (id 0, peer 1) and some bots.
inline RoundConfig a_round(Contest contest, int bots, std::uint32_t seed = 5) {
    RoundConfig config;
    config.contest = contest;
    config.seed = seed;
    config.cars.push_back({true, kHostPeer, "You", {}});
    for (int i = 0; i < bots; ++i) {
        config.cars.push_back({false, 0, "Bot" + std::to_string(i + 1), {}});
    }
    return config;
}

inline void play(Round& round, double seconds) {
    for (int i = 0; i < static_cast<int>(seconds / kTickSeconds + 0.5); ++i) {
        round.tick();
    }
}

inline void wreck(Vehicle& car) {
    DamageState state = car.damage_state();
    state[dh::damage::kEngine] = 0;
    car.set_damage_state(state);
}

}  // namespace dh::game::testing
