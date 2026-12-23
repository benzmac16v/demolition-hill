// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/lap_progress.hpp"

#include <cmath>

namespace dh {
namespace {

double wrap01(double value) {
    const double wrapped = value - std::floor(value);
    // floor() can leave exactly 1.0 for tiny negative inputs.
    return wrapped >= 1.0 ? 0.0 : wrapped;
}

}  // namespace

bool LapProgress::reset(double total_laps) {
    if (!std::isfinite(total_laps)) {
        return false;
    }
    total_ = total_laps;
    return true;
}

bool LapProgress::update(double lap_fraction) {
    if (!std::isfinite(lap_fraction)) {
        return false;
    }
    double delta = wrap01(lap_fraction) - wrap01(total_);
    // Take the shortest way around the loop.
    if (delta > 0.5) {
        delta -= 1.0;
    } else if (delta <= -0.5) {
        delta += 1.0;
    }
    if (std::fabs(delta) <= kMaxStep) {
        total_ += delta;
    }
    return true;
}

int LapProgress::completed_laps() const {
    return static_cast<int>(std::floor(total_));
}

bool is_lapped(double car_total_laps, double truck_total_laps) {
    return truck_total_laps - car_total_laps >= 1.0;
}

}  // namespace dh
