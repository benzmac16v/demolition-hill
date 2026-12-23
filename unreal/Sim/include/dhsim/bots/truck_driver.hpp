// SPDX-License-Identifier: GPL-3.0-or-later
// Drives the pickup towing the trailer, using TruckBehavior for its
// inconsistent speed and line.
#pragma once

#include <vector>

#include "dhsim/bots/truck_behavior.hpp"
#include "dhsim/track/track.hpp"
#include "dhsim/vehicle/rig.hpp"

namespace dh::game {

class TruckDriver {
public:
    TruckDriver(Rig& rig, Track& track, std::uint64_t seed, Personality personality);

    // `cars`: to be carried along if the rig has to be straightened out.
    void tick(double dt, const std::vector<Vehicle*>& cars);

    const TruckBehavior& behavior() const { return behavior_; }
    // Times the rig jackknifed or got stuck and was put right.
    int recoveries() const { return recoveries_; }

private:
    bool needs_recovery(double dt);

    Rig& rig_;
    Track& track_;
    TruckBehavior behavior_;
    int recoveries_ = 0;
    double speed_integral_ = 0.0;
    double jackknifed_for_ = 0.0;
    double stuck_for_ = 0.0;
    double traction_limit_ = 1.0;
};

}  // namespace dh::game
