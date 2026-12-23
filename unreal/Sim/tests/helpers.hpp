// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <memory>
#include <vector>

#include "dh/vehicle/surface.hpp"
#include "dhsim/physics/world.hpp"
#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game::testing {

constexpr double kTick = 1.0 / 120.0;

inline int ticks(double seconds) { return static_cast<int>(seconds / kTick + 0.5); }

inline ShapePart box_part(const Vec3& size, const Vec3& at) {
    ShapePart part;
    part.half_size = size * 0.5;
    part.at.origin = at;
    return part;
}

// A world with a big flat field of packed dirt.
inline std::unique_ptr<World> flat_world() {
    auto world = make_jolt_world();
    StaticDesc ground;
    ground.parts = {box_part({2000.0, 2.0, 2000.0}, {0.0, -1.0, 0.0})};
    ground.surface = static_cast<int>(dh::vehicle::Surface::PackedDirt);
    world->add_static(ground);
    return world;
}

inline void run(World& world, const std::vector<Vehicle*>& vehicles, double seconds) {
    for (int i = 0; i < ticks(seconds); ++i) {
        for (Vehicle* v : vehicles) {
            v->tick(kTick);
        }
        world.step(kTick);
    }
}

}  // namespace dh::game::testing
