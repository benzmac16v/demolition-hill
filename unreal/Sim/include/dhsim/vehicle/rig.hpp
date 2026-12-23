// SPDX-License-Identifier: GPL-3.0-or-later
// The pickup and the flatbed it tows: a steel deck long enough for two cars,
// a wooden ramp behind it and a ball hitch in front.
#pragma once

#include <memory>
#include <vector>

#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game {

struct TrailerSize {
    double deck_length = 12.0;
    double deck_width = 3.0;
    double deck_thickness = 0.25;
    double ramp_length = 3.4;  // horizontal run
    double ramp_drop = 0.75;   // deck top to ramp tail
    double tongue_length = 2.0;
    double hitch_height = -0.25;

    double deck_top() const { return deck_thickness * 0.5; }
    Vec3 hitch() const { return {0.0, hitch_height, -deck_length * 0.5 - tongue_length}; }
};

VehicleDesc trailer(const TrailerSize& size = {});

class Rig {
public:
    // The truck on the ground plane at `truck`, let go a little above it, the
    // trailer straight behind.
    Rig(World& world, const Transform& truck, double drop_height = 0.5);

    Vehicle& truck() { return *truck_; }
    const Vehicle& truck() const { return *truck_; }
    Vehicle& trailer() { return *trailer_; }
    const Vehicle& trailer() const { return *trailer_; }
    const TrailerSize& size() const { return size_; }

    void tick(double dt);

    // Whether a car is properly aboard: wheels on it, and its middle over the
    // deck (hanging off the side or on the ramp doesn't count).
    bool carries(const Vehicle& car) const;
    bool is_over_deck(const Vec3& world_point) const;
    // Puts the whole rig down straight and at rest. Those aboard come along.
    void reset_to(const Transform& truck, const std::vector<Vehicle*>& riders);

    // Between the truck's and the trailer's headings, degrees; 0 = straight.
    double hitch_angle() const;
    Vec3 front_bumper() const { return truck_->transform().apply(kTruckFrontBumper); }

private:
    Transform trailer_behind(const Transform& truck) const;

    TrailerSize size_;
    std::unique_ptr<Vehicle> truck_;
    std::unique_ptr<Vehicle> trailer_;
};

}  // namespace dh::game
