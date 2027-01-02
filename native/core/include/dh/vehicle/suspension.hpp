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
    double bump_stop_return = 0.5;   // share of that push left on the way back: rubber and bent mounts eat the rest
    // How much harder it has become at full travel, as a share: a gas shock
    // squeezes its charge. 0 = a plain coil.
    double gas_rise = 0.0;
};

// A tire big and soft enough to be a spring of its own, under the shock. Rate 0
// = an ordinary one, whose give is in the suspension's numbers already.
struct TireSpring {
    double rate = 0.0;        // N/m of squash, straight at the hub
    double damping = 0.0;     // N/(m/s); rubber and low-pressure air damp next to nothing
    double rim_at = 0.38;     // m of squash where the rim comes down on the carcass
    double rim_rate = 1.5e6;  // N/m past that
};

// Something a soft tire is pressed against.
struct TireTouch {
    double squash = 0.0;   // m toward the hub, with the shock as it was a tick ago; <= 0: not touching
    double closing = 0.0;  // m/s the chassis moves toward it, along its normal
    double upright = 1.0;  // the normal's share along the strut: 1 on the flat, 0 against a wall
};

// A shock standing on a soft tire, after one tick.
struct SoftCorner {
    double shock = 0.0;  // m the shock is squashed
    double ground = 0.0; // N between tire and `ground`, along its normal
    double other = 0.0;  // the same for `other`
};

// The axle's weight is left out: it is where shock and tire push equally hard,
// worked out at the tick's end so that a stiff tire can't make it ring. `extra`
// pushes along with the shock (an anti-roll bar).
SoftCorner settle_soft_corner(const SuspensionParams& p, const TireSpring& tire, double shock, const TireTouch& ground,
                              const TireTouch& other, double extra, double dt);

// How hard a soft tire pushes back, N.
double tire_push(const TireSpring& tire, double squash, double closing);

// Force pushing the chassis up, N. compression: m (0 = full droop).
// compression_velocity: m/s, positive while compressing. Never negative:
// a suspension can push but not pull the car toward the ground.
double suspension_force(const SuspensionParams& p, double compression, double compression_velocity);

// Anti-roll bar load transfer for an axle. Positive result moves load onto
// the left wheel. rate: N/m. spring_rate: of the wheels it twists against; a
// wheel in the air hangs on its own spring, so past the point where the lighter
// one lifts, the bar pushes the other no harder than that spring lets it.
double anti_roll_transfer(double rate, double spring_rate, double left_compression, double right_compression);

}  // namespace dh::vehicle
