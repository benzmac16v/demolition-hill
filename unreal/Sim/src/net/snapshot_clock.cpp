// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/net/snapshot_clock.hpp"

#include <algorithm>
#include <cmath>

namespace dh::game {
namespace {

constexpr std::size_t kWindow = 90;       // snapshots: three seconds
constexpr std::size_t kStallSamples = 8;  // this many late in a row is a new normal
constexpr double kStallMs = 60.0;
constexpr double kNudge = 0.05;

}  // namespace

void SnapshotClock::add(std::uint32_t host_tick, double now_ms) {
    const double sample = now_ms - host_tick * kTickMs;
    const bool first = samples_.empty();
    late_run_ = !first && sample > offset_ + kStallMs ? late_run_ + 1 : 0;
    samples_.push_back(sample);
    if (late_run_ >= static_cast<int>(kStallSamples)) {
        samples_.erase(samples_.begin(), samples_.end() - static_cast<std::ptrdiff_t>(kStallSamples));
        late_run_ = 0;
    } else if (samples_.size() > kWindow) {
        samples_.pop_front();
    }
    offset_ = *std::min_element(samples_.begin(), samples_.end());
    if (first) {
        tick_ = estimate(now_ms);
    }
}

double SnapshotClock::advance(double now_ms) {
    tick_ += 1.0;
    const double behind = estimate(now_ms) - tick_;
    tick_ += std::fabs(behind) > kJumpTicks ? behind : std::clamp(behind * kNudge, -kMaxNudge, kMaxNudge);
    return tick_;
}

}  // namespace dh::game
