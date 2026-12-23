// SPDX-License-Identifier: GPL-3.0-or-later
// What a bot can see of the cars around it, and the ordinary driving sense
// that follows: pick a lane with room in it, don't run into the car in front,
// don't turn into the one alongside. It never touches the pedals itself; the
// driver decides when to listen (and when ramming is the point, it doesn't).
#pragma once

#include <optional>
#include <vector>

#include "dhsim/track/track.hpp"
#include "dhsim/vehicle/rig.hpp"

namespace dh::game {

class Traffic {
public:
    // `others`: every vehicle in the event, this one included. The list has to
    // outlive this, and may grow. `rig` may be null.
    Traffic(const Vehicle& car, Track& track, const std::vector<Vehicle*>& others, const Rig* rig);

    // Looks around. Call every tick.
    void update(double dt);

    // A car this bot isn't trying to avoid right now (it means to hit it).
    void ignore(const Vehicle* car) { ignored_ = car; }

    // The line (metres from the centreline) with the most room, near
    // `preferred`. `keep_off` is a line to stay well clear of (the rig's).
    double pick_lane(double preferred, std::optional<double> keep_off = std::nullopt);
    // `desired` speed, held down so we follow the car in front.
    double limit_speed(double desired) const;
    // `steer`, eased off when it would turn us into a car alongside.
    double guard_steer(double steer) const;
    // The nearest car waiting for (or driving up) the ramp ahead of us.
    // `local` is our position in the trailer's space.
    const Vehicle* ahead_in_queue(const Vec3& local) const;

private:
    struct Seen {
        const Vehicle* car;
        double ahead;  // m
        double right;  // m
        double speed;  // along our nose, m/s
        double drift;  // to our right, relative to us, m/s
    };

    const Vehicle& car_;
    Track& track_;
    const std::vector<Vehicle*>& others_;
    const Rig* rig_;
    const Vehicle* ignored_ = nullptr;
    std::vector<Seen> near_;
    double scan_left_;
    double lane_left_ = 0.0;
    double lane_ = 0.0;
};

}  // namespace dh::game
