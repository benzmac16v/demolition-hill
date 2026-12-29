// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <vector>

#include "dh/track/track_path.hpp"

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
    Asphalt = 7,
    PackedSnow = 8,
    LooseSnow = 9,
    Ice = 10,
    WetAsphalt = 11,
    Count
};

// What's fitted to the wheels. Saved in careers and sent over the network, so
// keep the numbering stable.
enum class Tires : int {
    AllTerrain = 0,  // what every car comes on; the surface table is for these
    Dirt = 1,
    Mud = 2,
    Slicks = 3,
    Rain = 4,
    Snow = 5,  // studded
    Count
};

struct SurfaceGrip {
    double mu;                  // peak friction coefficient
    double sliding;             // share of the peak left when fully sliding
    double slip_scale;          // >1 moves the grip peak to larger slip (loose surfaces)
    double plow;                // extra side force from shoving loose ground aside, per unit
                                // of load, once the tire travels sideways
    double rolling_resistance;  // coefficient of rolling resistance
    double bite = 1.0;          // how sharply force builds at small slip, against asphalt
    double load_sensitivity = 0.12;  // grip coefficient lost per extra nominal load
    double water = 0.0;  // mm standing on it
    double drain = 24.4;  // m/s at which the tire has lost half its grip to 1 mm of water
};

// What a set of tires changes about a surface, against the all-terrains the
// table is for. Everything multiplies.
struct TireChange {
    double mu = 1.0;       // rubber on hard ground, tread edges and lugs on the rest
    double bite = 1.0;     // stiffness: tall blocks squirm on pavement but dig into dirt
    double sliding = 1.0;  // how much is left past the peak
    double plow = 1.0;     // lugs and sidewalls shoving loose ground aside
    double rolling = 1.0;
    double load_sensitivity = 1.0;
};

// Unknown tires count as all-terrains.
TireChange tire_change(Tires tires, int surface);

// Share of the grip left at `speed` (m/s) on ground with water on it: 1 when
// dry, falling as the tread runs out of time to clear the water.
double water_grip(const SurfaceGrip& ground, double speed);

// Grip table for a surface. Unknown values fall back to loose dirt.
SurfaceGrip surface_grip(int surface, Tires tires = Tires::AllTerrain);

// Grip part-way between two surfaces (blend 0 = a, 1 = b).
SurfaceGrip blend_grip(const SurfaceGrip& a, const SurfaceGrip& b, double blend);

// What's underfoot at one spot. `surface` is the nearest named material (for
// sounds, dust and the HUD); `grip` is what the tire feels, faded smoothly
// where one material runs into the next.
struct GroundSample {
    int surface = static_cast<int>(Surface::PackedDirt);
    SurfaceGrip grip = surface_grip(static_cast<int>(Surface::PackedDirt));
};

// What a track is made of: the packed line, what lies loose toward the
// walls, the patches on it, and the ground inside and outside the walls.
struct GroundKind {
    Surface line = Surface::PackedDirt;
    Surface edge = Surface::LooseDirt;
    Surface patch = Surface::Mud;
    double patch_strength = 0.6;  // how far a patch goes toward its surface
    Surface inside = Surface::Grass;
    Surface outside = Surface::LooseDirt;
};

GroundKind clay_ground();    // watered clay; damp patches are greasy on top but firm below
GroundKind paved_ground();   // asphalt from wall to wall; where it's damp, wet asphalt
GroundKind snow_ground();    // packed snow, drifts at the edges, ice patches

// The ground of a circuit. The surface is packed into a groove where the
// cars run and loose toward both walls, with patches mapped along the lap.
// Lateral positions are metres from the centreline, + = right.
struct GroundMap {
    track::TrackPath path;
    GroundKind kind;
    double groove_center = -2.16;
    double groove_half_width = 3.2;  // fully packed within this of the centre...
    double groove_fade = 2.9;        // ...and fully loose this much further out
    // How damp (or icy) it is, 0..1: rows along the lap, columns from the left
    // edge to the right. Empty = nowhere.
    std::vector<float> damp;
    int damp_columns = 0;
    int damp_rows = 0;

    double dampness(double along, double lateral) const;
    // 0 in the packed line .. 1 where it lies loose.
    double looseness(double lateral) const;
    GroundSample sample(double x, double z, Tires tires = Tires::AllTerrain) const;
};

}  // namespace dh::vehicle
