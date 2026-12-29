// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/surface.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {
namespace {

double mix(double a, double b, double t) {
    return a + (b - a) * t;
}

SurfaceGrip all_terrain_grip(int surface);

}  // namespace

namespace {

// Speeds (m/s) at which half the grip is gone on 1 mm of water: how fast the
// tread can clear it. New road tread fits 88 km/h and worn tread 64 in Bosch's
// table (see water_grip); the rest are placed around them by tread depth.
double drain_speed(Tires tires) {
    switch (tires) {
        case Tires::Dirt: return 82.0 / 3.6;
        case Tires::Mud: return 98.0 / 3.6;
        case Tires::Slicks: return 58.0 / 3.6;
        case Tires::Rain: return 115.0 / 3.6;
        case Tires::Snow: return 92.0 / 3.6;
        case Tires::AllTerrain:
        case Tires::Count: break;
    }
    return 88.0 / 3.6;
}

}  // namespace

// Where the figures come from is in docs/VEHICLE_PHYSICS.md ("Tires"): peak
// grip follows published tests where there are any, the other columns follow
// from how each tread is built.
TireChange tire_change(Tires tires, int surface) {
    const Surface on = surface < 0 || surface >= static_cast<int>(Surface::Count) ? Surface::LooseDirt
                                                                                  : static_cast<Surface>(surface);
    if (on == Surface::Steel || on == Surface::Wood) {
        return {};  // the trailer is the same for everyone
    }
    //                            mu    bite  slide plow  roll  load
    switch (tires) {
        case Tires::Dirt:  // square grooved blocks: edges for packed clay
            switch (on) {
                case Surface::PackedDirt: return {1.10, 1.15, 1.02, 1.2, 1.0, 1.0};
                case Surface::LooseDirt: return {1.08, 1.15, 1.02, 1.2, 1.0, 1.0};
                case Surface::Mud: return {0.95, 1.00, 1.0, 1.1, 1.05, 1.0};  // the blocks clog
                case Surface::Grass: return {1.05, 1.10, 1.02, 1.2, 1.0, 1.0};
                case Surface::PackedSnow: return {0.90, 0.95, 1.0, 1.1, 1.0, 1.0};
                case Surface::LooseSnow: return {0.98, 1.00, 1.0, 1.1, 1.0, 1.0};
                case Surface::Ice: return {0.85, 0.95, 1.0, 1.0, 1.0, 1.0};
                case Surface::WetAsphalt: return {0.90, 0.95, 1.0, 1.0, 1.1, 1.05};
                default: return {0.95, 0.95, 1.0, 1.0, 1.1, 1.05};
            }
        case Tires::Mud:  // tall lugs, wide gaps that clean themselves
            switch (on) {
                case Surface::PackedDirt: return {0.97, 0.90, 1.03, 1.4, 1.15, 1.1};
                case Surface::LooseDirt: return {1.03, 1.05, 1.03, 1.6, 1.0, 1.0};
                case Surface::Mud: return {1.45, 1.35, 1.06, 1.6, 0.85, 1.0};
                case Surface::Grass: return {1.20, 1.10, 1.04, 1.6, 1.0, 1.0};
                case Surface::PackedSnow: return {0.97, 0.90, 1.0, 1.4, 1.1, 1.0};
                case Surface::LooseSnow: return {1.15, 1.15, 1.02, 1.6, 0.9, 1.0};
                case Surface::Ice: return {0.85, 0.85, 1.0, 1.0, 1.1, 1.0};
                case Surface::WetAsphalt: return {0.86, 0.75, 1.0, 1.0, 1.35, 1.2};
                default: return {0.92, 0.75, 1.03, 1.0, 1.35, 1.2};
            }
        case Tires::Slicks:  // soft, stiff and smooth: nothing to cut in with
            switch (on) {
                case Surface::PackedDirt: return {0.90, 0.95, 0.97, 0.6, 1.0, 0.9};
                case Surface::LooseDirt: return {0.82, 0.80, 0.97, 0.5, 1.1, 1.0};
                case Surface::Mud: return {0.55, 0.60, 0.92, 0.5, 1.15, 1.0};
                case Surface::Grass: return {0.70, 0.75, 0.92, 0.5, 1.0, 1.0};
                case Surface::PackedSnow: return {0.52, 0.70, 0.95, 0.5, 1.0, 1.0};
                case Surface::LooseSnow: return {0.50, 0.60, 0.95, 0.5, 1.1, 1.0};
                case Surface::Ice: return {0.70, 0.90, 0.95, 1.0, 1.0, 1.0};
                case Surface::WetAsphalt: return {0.71, 1.10, 0.90, 1.0, 1.0, 0.85};
                default: return {1.18, 1.25, 0.95, 1.0, 0.95, 0.85};
            }
        case Tires::Rain:  // soft and deeply grooved
            switch (on) {
                case Surface::PackedDirt: return {0.96, 0.92, 1.0, 0.9, 1.05, 1.0};
                case Surface::LooseDirt: return {0.93, 0.90, 1.0, 0.8, 1.05, 1.0};
                case Surface::Mud: return {0.90, 0.90, 1.0, 0.8, 1.05, 1.0};
                case Surface::Grass: return {0.95, 0.90, 1.0, 0.8, 1.05, 1.0};
                case Surface::PackedSnow: return {0.85, 0.90, 1.0, 0.8, 1.0, 1.0};
                case Surface::LooseSnow: return {0.82, 0.90, 1.0, 0.8, 1.0, 1.0};
                case Surface::Ice: return {0.95, 0.95, 1.0, 1.0, 1.0, 1.0};
                case Surface::WetAsphalt: return {1.15, 1.00, 1.06, 1.0, 1.05, 1.0};
                default: return {0.95, 0.85, 1.0, 1.0, 1.1, 1.1};
            }
        case Tires::Snow:  // soft, finely cut, with steel studs
            switch (on) {
                case Surface::PackedDirt: return {0.95, 0.90, 1.0, 1.1, 1.1, 1.0};
                case Surface::LooseDirt: return {1.00, 1.00, 1.0, 1.2, 1.0, 1.0};
                case Surface::Mud: return {1.10, 1.05, 1.02, 1.2, 1.0, 1.0};
                case Surface::Grass: return {1.05, 1.00, 1.0, 1.2, 1.0, 1.0};
                case Surface::PackedSnow: return {1.18, 1.20, 1.03, 1.2, 1.0, 1.0};
                case Surface::LooseSnow: return {1.22, 1.20, 1.02, 1.3, 0.95, 1.0};
                case Surface::Ice: return {1.60, 1.40, 1.08, 1.0, 1.05, 1.0};
                case Surface::WetAsphalt: return {0.93, 0.80, 1.0, 1.0, 1.15, 1.1};
                case Surface::Concrete: return {0.80, 0.80, 0.97, 1.0, 1.15, 1.1};  // studs skate on it
                default: return {0.90, 0.80, 0.98, 1.0, 1.15, 1.1};
            }
        case Tires::AllTerrain:
        case Tires::Count: break;
    }
    return {};
}

// Bosch's Automotive Handbook gives friction for new and worn tread at three
// speeds and depths of water. Grip that halves at a speed falling with the
// depth to the power 0.4 fits all eighteen to within 0.17 (0.04 on average).
double water_grip(const SurfaceGrip& ground, double speed) {
    if (ground.water <= 0.0) {
        return 1.0;
    }
    const double half = ground.drain * std::pow(ground.water, -0.4);
    const double over = std::pow(std::fabs(speed) / half, 4.0);
    return 1.0 / (1.0 + over);
}

SurfaceGrip surface_grip(int surface, Tires tires) {
    SurfaceGrip grip = all_terrain_grip(surface);
    const TireChange change = tire_change(tires, surface);
    grip.mu *= change.mu;
    grip.bite *= change.bite;
    grip.sliding = std::min(grip.sliding * change.sliding, 1.0);
    grip.plow *= change.plow;
    grip.rolling_resistance *= change.rolling;
    grip.load_sensitivity *= change.load_sensitivity;
    grip.drain = drain_speed(tires);
    return grip;
}

namespace {

// Peak and sliding friction follow published road-tire values: dry pavement
// 0.80-0.90 / 0.75, dry earth 0.68 / 0.65, gravel 0.60 / 0.55, wet earth
// 0.55 / 0.40-0.50. The groove sits a little above dry earth because it's
// watered, packed clay. Pavement peaks early and lets go; loose ground has
// no real peak, keeps pulling at large slip, and piles up beside the tire.
SurfaceGrip all_terrain_grip(int surface) {
    switch (static_cast<Surface>(surface)) {
        //                                mu   slide scale plow  rolling
        case Surface::LooseDirt: return {0.60, 0.95, 2.0, 0.12, 0.045, 0.6, 0.06};
        case Surface::PackedDirt: return {0.72, 0.92, 1.5, 0.04, 0.022, 0.69, 0.02};
        case Surface::Mud: return {0.45, 0.88, 2.4, 0.15, 0.090, 0.35, 0.02};
        case Surface::Grass: return {0.50, 0.82, 1.6, 0.06, 0.050, 0.5, 0.04};
        case Surface::Concrete: return {0.85, 0.86, 1.0, 0.0, 0.013, 1, 0.14};
        case Surface::Steel: return {0.50, 0.80, 1.0, 0.0, 0.012, 0.9, 0.12};
        case Surface::Wood: return {0.65, 0.85, 1.1, 0.0, 0.015, 0.9, 0.1};
        case Surface::Asphalt: return {0.85, 0.88, 1.0, 0.0, 0.012, 1, 0.14};
        // Rain takes about a fifth off pavement and it lets go more suddenly. The
        // rest goes with speed, as the water gets too deep to clear (water_grip).
        case Surface::WetAsphalt: return {0.67, 0.82, 1.0, 0.0, 0.015, 0.95, 0.12, 2.0};
        // SAE 960652 measured 0.35-0.38 on packed snow and 0.09 on bare ice at
        // -6 C. Rutted, dirty track ice is a little rougher than that. Sliding on
        // it keeps about 70% (0.07 against 0.10 in Wong's Theory of Ground Vehicles).
        case Surface::PackedSnow: return {0.38, 0.92, 1.7, 0.05, 0.025, 0.45, 0.04};
        case Surface::LooseSnow: return {0.32, 0.95, 2.2, 0.16, 0.055, 0.3, 0.02};
        case Surface::Ice: return {0.12, 0.72, 1.0, 0.0, 0.012, 0.5, 0.04};
        case Surface::Count: break;
    }
    return all_terrain_grip(static_cast<int>(Surface::LooseDirt));
}

}  // namespace

SurfaceGrip blend_grip(const SurfaceGrip& a, const SurfaceGrip& b, double blend) {
    const double t = std::clamp(blend, 0.0, 1.0);
    return {mix(a.mu, b.mu, t), mix(a.sliding, b.sliding, t), mix(a.slip_scale, b.slip_scale, t),
            mix(a.plow, b.plow, t), mix(a.rolling_resistance, b.rolling_resistance, t),
            mix(a.bite, b.bite, t), mix(a.load_sensitivity, b.load_sensitivity, t),
            mix(a.water, b.water, t), mix(a.drain, b.drain, t)};
}

GroundKind clay_ground() {
    return {};
}

GroundKind paved_ground() {
    GroundKind k;
    k.line = k.edge = Surface::Asphalt;
    k.patch = Surface::WetAsphalt;
    k.patch_strength = 1.0;
    return k;
}

GroundKind snow_ground() {
    GroundKind k;
    k.line = Surface::PackedSnow;
    k.edge = k.inside = k.outside = Surface::LooseSnow;
    k.patch = Surface::Ice;
    k.patch_strength = 0.85;
    return k;
}

double GroundMap::dampness(double along, double lateral) const {
    if (damp_columns < 1 || damp_rows < 1 ||
        damp.size() != static_cast<std::size_t>(damp_columns) * static_cast<std::size_t>(damp_rows)) {
        return 0.0;
    }
    const double lap = path.lap();
    const double half_width = path.half_width();
    // Cell centres, blended between neighbours; the lap wraps round.
    const double u = std::clamp((lateral + half_width) / (2.0 * half_width) * damp_columns - 0.5, 0.0,
                                damp_columns - 1.0);
    const double v = (along / lap - std::floor(along / lap)) * damp_rows - 0.5;
    const int c0 = static_cast<int>(u);
    const int c1 = std::min(c0 + 1, damp_columns - 1);
    const double row = std::floor(v);
    const int r0 = (static_cast<int>(row) + damp_rows) % damp_rows;
    const int r1 = (r0 + 1) % damp_rows;
    const auto at = [this](int r, int c) {
        return static_cast<double>(damp[static_cast<std::size_t>(r * damp_columns + c)]);
    };
    const double fu = u - c0;
    return mix(mix(at(r0, c0), at(r0, c1), fu), mix(at(r1, c0), at(r1, c1), fu), v - row);
}

double GroundMap::looseness(double lateral) const {
    const double off = (std::fabs(lateral - groove_center) - groove_half_width) / std::max(groove_fade, 1e-6);
    const double t = std::clamp(off, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

GroundSample GroundMap::sample(double x, double z, Tires tires) const {
    const auto pure = [tires](Surface s) {
        return GroundSample{static_cast<int>(s), surface_grip(static_cast<int>(s), tires)};
    };
    track::Spot spot = path.locate(x, z);
    if (std::fabs(spot.lateral) > path.half_width()) {
        return pure(path.encloses(x, z) ? kind.inside : kind.outside);
    }
    double loose = looseness(spot.lateral);
    if (loose > 0.0) {
        // Where the track crosses itself, the other line may be packed here.
        track::Spot other;
        if (path.other_stretch(x, z, spot.along, other) <= path.half_width() && looseness(other.lateral) < loose) {
            spot = other;
            loose = looseness(other.lateral);
        }
    }
    const double wet = dampness(spot.along, spot.lateral);

    GroundSample out = pure(loose < 0.5 ? kind.line : kind.edge);
    out.grip = blend_grip(pure(kind.line).grip, pure(kind.edge).grip, loose);
    out.grip = blend_grip(out.grip, pure(kind.patch).grip, kind.patch_strength * wet);
    // A damp track carries a film; the deep water is in the middle of the puddles.
    out.grip.water = pure(kind.patch).grip.water * std::pow(wet, 5.0);
    if (wet > 0.5) {
        out.surface = static_cast<int>(kind.patch);
    }
    return out;
}

}  // namespace dh::vehicle
