// SPDX-License-Identifier: GPL-3.0-or-later
// People at the wheel: this machine's player, and those on other machines.
#pragma once

#include <cstdint>

#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game {

// What the player is holding down. The caller fills it in every frame.
struct Controls {
    double throttle = 0.0;
    double brake = 0.0;
    double steer = 0.0;  // + = right
    bool handbrake = false;
    bool manual_gearbox = false;
};

class PlayerDriver {
public:
    Controls controls;

    // One gear up (+1) or down (-1) at the next tick. A shift that would
    // over-rev the engine, or swap forward and reverse at speed, does nothing.
    void shift(int step) { shifts_ += step; }
    void tick(double dt, Vehicle& car);
    // Back in first, after being put back on the track.
    void reset() { gear_ = 1; }

private:
    double throttle_ = 0.0;
    int gear_ = 1;
    int shifts_ = 0;
};

// One of a remote player's inputs, already checked.
struct RemoteInput {
    std::uint16_t sequence = 0;
    double throttle = 0.0;
    double brake = 0.0;
    double steer = 0.0;
    bool handbrake = false;
    bool reset = false;
    int gear = dh::vehicle::kAutomatic;
};

// The host's stand-in for a player elsewhere. When they go quiet the throttle
// is let go, so a dropped connection doesn't leave a car flooring it.
class RemoteDriver {
public:
    static constexpr double kStaleSeconds = 0.5;

    // Late and duplicate inputs are ignored. True if it was used.
    bool receive(const RemoteInput& input);
    void tick(double dt, Vehicle& car);
    // The newest input used, which the host tells the player; 0 at first.
    std::uint16_t last_sequence() const { return heard_ ? input_.sequence : std::uint16_t{0}; }

    // Whether 16-bit sequence `a` comes after `b`, wrapping.
    static bool is_newer(std::uint16_t a, std::uint16_t b);

private:
    RemoteInput input_;
    bool heard_ = false;
    double since_input_ = 0.0;
};

}  // namespace dh::game
