// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace dh::vehicle {

struct SuspensionParams {
    double rest_length = 0.35;       // m, mount to wheel centre at full droop
    double travel = 0.25;            // m of compression before the bump stop
    double spring_rate = 46000.0;    // N/m
    double bump_damping = 2800.0;    // N/(m/s) while compressing
    double rebound_damping = 4700.0; // N/(m/s) while extending
    double bump_stop_rate = 400000.0;// N/m past `travel`
};

// Force pushing the chassis up, N. compression: m (0 = full droop).
// compression_velocity: m/s, positive while compressing. Never negative:
// a suspension can push but not pull the car toward the ground.
double suspension_force(const SuspensionParams& p, double compression, double compression_velocity);

// Anti-roll bar load transfer for an axle. Positive result moves load onto
// the left wheel. rate: N/m.
double anti_roll_transfer(double rate, double left_compression, double right_compression);

}  // namespace dh::vehicle
