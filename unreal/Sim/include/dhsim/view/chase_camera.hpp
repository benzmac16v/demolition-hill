// SPDX-License-Identifier: GPL-3.0-or-later
// Smoothed chase camera. Follows the car's interpolated transform and swings
// toward the direction of travel, so slides and spins read clearly.
#pragma once

#include "dhsim/track/track.hpp"

namespace dh::game {

class ChaseCamera {
public:
    enum class Mode { Chase, Hood };
    struct View {
        Transform at;
        double fov = 70.0;  // degrees, vertical
    };

    Mode mode = Mode::Chase;
    double base_fov = 70.0;
    // Stay inside this one's walls (the derby arena), going over the top of a
    // car that's backed up against them instead of behind the fence.
    const Track* arena = nullptr;

    // Once a drawn frame.
    const View& update(double dt, const Transform& car, const Vec3& velocity);

private:
    Vec3 inside(const Vec3& goal) const;

    Vec3 heading_{0.0, 0.0, -1.0};
    View view_{{{0.0, 1e6, 0.0}, {}}, 70.0};  // far off, so the first frame cuts to the car
};

}  // namespace dh::game
