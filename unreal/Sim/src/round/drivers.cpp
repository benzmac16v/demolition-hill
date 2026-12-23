// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/round/drivers.hpp"

#include <cstdlib>
#include <utility>

namespace dh::game {
namespace {

// How fast the throttle can open, per second. A key is all or nothing, so
// this stops it from instantly lighting up the tyres. Closing is instant.
constexpr double kThrottleRise = 3.0;

}  // namespace

void PlayerDriver::tick(double dt, Vehicle& car) {
    const int shifts = std::exchange(shifts_, 0);
    if (!car.alive()) {
        car.set_input(0.0, 0.0, 0.0, false);  // wrecked: coast to a stop
        return;
    }
    throttle_ = std::min(controls.throttle, throttle_ + kThrottleRise * dt);
    car.set_input(throttle_, controls.brake, controls.steer, controls.handbrake);
    if (!controls.manual_gearbox) {
        car.set_gear_request(dh::vehicle::kAutomatic);
        return;
    }
    for (int i = 0; i < std::abs(shifts); ++i) {
        const int next = gear_ + (shifts > 0 ? 1 : -1);
        if (car.can_engage(next)) {
            gear_ = next;
        }
    }
    car.set_gear_request(gear_);
}

bool RemoteDriver::is_newer(std::uint16_t a, std::uint16_t b) {
    const auto difference = static_cast<std::uint16_t>(a - b);
    return difference != 0 && difference < 0x8000;
}

bool RemoteDriver::receive(const RemoteInput& input) {
    if (heard_ && !is_newer(input.sequence, input_.sequence)) {
        return false;
    }
    heard_ = true;
    input_ = input;
    since_input_ = 0.0;
    return true;
}

void RemoteDriver::tick(double dt, Vehicle& car) {
    since_input_ += dt;
    if (!car.alive() || since_input_ > kStaleSeconds) {
        car.set_input(0.0, 0.0, 0.0, false);
        return;
    }
    car.set_input(input_.throttle, input_.brake, input_.steer, input_.handbrake);
    car.set_gear_request(input_.gear);
}

}  // namespace dh::game
