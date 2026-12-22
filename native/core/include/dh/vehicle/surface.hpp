// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace dh::vehicle {

// Ground materials a wheel can touch. Values are stored as metadata on
// colliders ("dh_surface"), so keep the numbering stable.
enum class Surface : int {
    LooseDirt = 0,
    PackedDirt = 1,
    Mud = 2,
    Grass = 3,
    Concrete = 4,
    Steel = 5,  // trailer deck
    Wood = 6,   // trailer ramp
    Count
};

struct SurfaceGrip {
    double mu;                  // peak friction coefficient
    double slip_scale;          // >1 moves the grip peak to larger slip (loose surfaces)
    double rolling_resistance;  // coefficient of rolling resistance
};

// Grip table for a surface. Unknown values fall back to loose dirt.
SurfaceGrip surface_grip(int surface);

}  // namespace dh::vehicle
