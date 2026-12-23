// SPDX-License-Identifier: GPL-3.0-or-later
// A client's estimate of the host's tick, kept from the arrival times of its
// snapshots.
//
// The quickest arrivals of the last few seconds say how far apart the two
// clocks are; slower ones were only held up on the way. Looking back a few
// seconds and no more matters: whenever the host stutters its ticks fall
// behind for good, and an estimate that remembered better days would leave
// everything on the client frozen at the edge of its extrapolation.
//
// The tick handed out runs forward one per physics step and is only nudged
// toward the estimate, because several physics steps share a drawn frame and
// reading the wall clock in each would bunch their positions together.
#pragma once

#include <cstdint>
#include <deque>

namespace dh::game {

class SnapshotClock {
public:
    static constexpr double kTickMs = 1000.0 / 120.0;
    static constexpr double kJumpTicks = 24.0;  // further out than this, go straight there
    static constexpr double kMaxNudge = 0.25;   // ticks per tick

    // A snapshot stamped with the host's `host_tick` arrived at `now_ms`.
    void add(std::uint32_t host_tick, double now_ms);
    // The newest host tick that could have reached us by `now_ms`.
    double estimate(double now_ms) const { return (now_ms - offset_) / kTickMs; }
    // Steps forward one tick and returns the smoothed host tick.
    double advance(double now_ms);

private:
    std::deque<double> samples_;  // ms between the clocks, delay included
    double offset_ = 0.0;
    int late_run_ = 0;
    double tick_ = 0.0;
};

}  // namespace dh::game
