// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/surface.hpp"

#include <algorithm>
#include <cmath>

namespace dh::vehicle {
namespace {

double mix(double a, double b, double t) {
    return a + (b - a) * t;
}

}  // namespace

// Peak and sliding friction follow published road-tire values: dry pavement
// 0.80-0.90 / 0.75, dry earth 0.68 / 0.65, gravel 0.60 / 0.55, wet earth
// 0.55 / 0.40-0.50. The groove sits a little above dry earth because it's
// watered, packed clay. Pavement peaks early and lets go; loose ground has
// no real peak, keeps pulling at large slip, and piles up beside the tire.
SurfaceGrip surface_grip(int surface) {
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
        // Rain takes about a quarter off pavement and it lets go more suddenly.
        case Surface::WetAsphalt: return {0.62, 0.80, 1.0, 0.0, 0.020, 0.95, 0.12};
        // Real packed snow is about 0.3 and ice 0.1, which is no fun at all: these
        // are sharp-lugged tires in the cold.
        case Surface::PackedSnow: return {0.50, 0.92, 1.7, 0.05, 0.025, 0.45, 0.04};
        case Surface::LooseSnow: return {0.44, 0.95, 2.2, 0.16, 0.055, 0.3, 0.02};
        case Surface::Ice: return {0.24, 0.85, 1.0, 0.0, 0.012, 0.5, 0.04};
        case Surface::Count: break;
    }
    return surface_grip(static_cast<int>(Surface::LooseDirt));
}

SurfaceGrip blend_grip(const SurfaceGrip& a, const SurfaceGrip& b, double blend) {
    const double t = std::clamp(blend, 0.0, 1.0);
    return {mix(a.mu, b.mu, t), mix(a.sliding, b.sliding, t), mix(a.slip_scale, b.slip_scale, t),
            mix(a.plow, b.plow, t), mix(a.rolling_resistance, b.rolling_resistance, t),
            mix(a.bite, b.bite, t), mix(a.load_sensitivity, b.load_sensitivity, t)};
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

GroundSample GroundMap::sample(double x, double z) const {
    const auto pure = [](Surface s) { return GroundSample{static_cast<int>(s), surface_grip(static_cast<int>(s))}; };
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
    out.grip = blend_grip(surface_grip(static_cast<int>(kind.line)), surface_grip(static_cast<int>(kind.edge)), loose);
    out.grip = blend_grip(out.grip, surface_grip(static_cast<int>(kind.patch)), kind.patch_strength * wet);
    if (wet > 0.5) {
        out.surface = static_cast<int>(kind.patch);
    }
    return out;
}

}  // namespace dh::vehicle
