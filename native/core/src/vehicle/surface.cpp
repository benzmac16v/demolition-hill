// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/surface.hpp"

namespace dh::vehicle {

SurfaceGrip surface_grip(int surface) {
    switch (static_cast<Surface>(surface)) {
        case Surface::LooseDirt: return {0.72, 1.6, 0.030};
        case Surface::PackedDirt: return {0.85, 1.3, 0.020};
        case Surface::Mud: return {0.50, 2.0, 0.060};
        case Surface::Grass: return {0.55, 1.5, 0.040};
        case Surface::Concrete: return {1.00, 1.0, 0.013};
        case Surface::Steel: return {0.70, 1.0, 0.012};
        case Surface::Wood: return {0.80, 1.1, 0.015};
        case Surface::Count: break;
    }
    return {0.72, 1.6, 0.030};
}

}  // namespace dh::vehicle
