// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/traffic.hpp"

#include <array>

namespace dh::game {
namespace {

constexpr double kScanSeconds = 0.05;
constexpr double kLaneSeconds = 0.15;
constexpr std::array<double, 9> kLanes{-5.6, -4.2, -2.8, -1.4, 0.0, 1.4, 2.8, 4.2, 5.6};
constexpr double kCarLength = 5.4;
constexpr double kCarWidth = 2.0;
constexpr double kPassingRoom = 3.0;  // m, centre to centre
constexpr double kLookAhead = 45.0;
constexpr double kGolden = 0.618034;

}  // namespace

Traffic::Traffic(const Vehicle& car, Track& track, const std::vector<Vehicle*>& others, const Rig* rig)
    : car_(car), track_(track), others_(others), rig_(rig),
      // Spread the bots' thinking over different ticks.
      scan_left_(wrap(car.body() * kGolden, 1.0) * kScanSeconds) {}

void Traffic::update(double dt) {
    lane_left_ -= dt;
    scan_left_ -= dt;
    if (scan_left_ > 0.0) {
        return;
    }
    scan_left_ += kScanSeconds;
    near_.clear();
    const Transform xf = car_.transform();
    const Vec3 velocity = car_.velocity();
    for (const Vehicle* other : others_) {
        if (other == &car_ || other == ignored_ || (rig_ != nullptr && other == &rig_->trailer())) {
            continue;
        }
        const Vec3 at = xf.to_local(other->position());
        if (std::fabs(at.x) > 12.0 || at.z > 10.0 || at.z < -kLookAhead || std::fabs(at.y) > 2.0) {
            continue;
        }
        const Vec3 theirs = other->velocity();
        near_.push_back({other, -at.z, at.x, theirs.dot(xf.rotation.forward()), (theirs - velocity).dot(xf.rotation.right())});
    }
}

double Traffic::pick_lane(double preferred, std::optional<double> keep_off) {
    if (lane_left_ > 0.0) {
        return lane_;
    }
    lane_left_ = kLaneSeconds;
    const Spot me = track_.where(car_.body(), car_.position());
    const double my_speed = std::max(car_.forward_speed(), 4.0);
    struct Other {
        double gap, lateral, speed;
    };
    std::vector<Other> others;
    for (const Seen& seen : near_) {
        if (rig_ != nullptr && rig_->carries(*seen.car)) {
            continue;
        }
        const Spot at = track_.where(seen.car->body(), seen.car->position());
        others.push_back({wrapped_difference(at.along, me.along, track_.lap_length()), at.lateral, std::max(seen.speed, 0.0)});
    }
    double best = kInfinity;
    const double current = lane_;
    for (const double lane : kLanes) {
        double cost = std::fabs(lane - preferred) * 0.35 + std::fabs(lane - me.lateral) * 0.25 + std::fabs(lane - current) * 0.25;
        if (keep_off) {
            cost += std::max(0.0, 4.5 - std::fabs(lane - *keep_off)) * 6.0;
        }
        for (const Other& other : others) {
            if (std::fabs(other.gap) < kCarLength + 1.0) {
                // Alongside: its lane is taken, and so is everything past it.
                const bool beyond = sign_of(lane - me.lateral) == sign_of(other.lateral - me.lateral) &&
                                    std::fabs(lane - me.lateral) > std::fabs(other.lateral - me.lateral) - kPassingRoom;
                cost += beyond ? 8.0 : 0.0;
            } else if (other.gap > 0.0) {
                const double overlap = std::clamp(
                    1.0 - (std::fabs(lane - other.lateral) - kCarWidth) / (kPassingRoom - kCarWidth), 0.0, 1.0);
                // Only cars we'd reach soon matter; wrecks and strays the most.
                const double reach = other.gap / std::max(my_speed - other.speed, 0.5);
                cost += overlap * std::clamp(6.0 / std::max(reach, 0.6), 0.3, 8.0);
            }
        }
        if (cost < best) {
            best = cost;
            lane_ = lane;
        }
    }
    return lane_;
}

double Traffic::limit_speed(double desired) const {
    const double speed = std::max(car_.forward_speed(), 0.0);
    for (const Seen& seen : near_) {
        if (seen.ahead < 2.0) {
            continue;
        }
        const double gap = seen.ahead - kCarLength;
        // Where it will be across our nose by the time we get there.
        const double closing = std::max(speed - seen.speed, 0.5);
        const double across = seen.right + seen.drift * std::clamp(gap / closing, 0.0, 1.0);
        if (std::min(std::fabs(across), std::fabs(seen.right)) > kCarWidth + 0.3) {
            continue;
        }
        // Fast enough to arrive at a car's gap with the brakes comfortably on.
        const double theirs = std::max(seen.speed, 0.0);
        const double safe = gap > 2.0 ? theirs + std::sqrt(2.0 * 3.0 * std::max(gap - 2.0, 0.0)) : theirs - (2.0 - gap);
        // Keep rolling behind something parked, to be able to steer round it.
        desired = std::min(desired, std::max(safe, 2.5));
    }
    return desired;
}

double Traffic::guard_steer(double steer) const {
    for (const Seen& seen : near_) {
        if (std::fabs(seen.ahead) > kCarLength) {
            continue;
        }
        const double side = sign_of(seen.right);
        // Closing on each other sideways eats the room before we get there.
        const double room = std::fabs(seen.right) - kCarWidth + seen.drift * side * 0.4;
        if (room < 1.5) {
            const double most = std::clamp(room * 0.25 - 0.08, -0.12, 0.3);
            steer = side > 0.0 ? std::min(steer, most) : std::max(steer, -most);
        }
    }
    return steer;
}

const Vehicle* Traffic::ahead_in_queue(const Vec3& local) const {
    if (rig_ == nullptr) {
        return nullptr;
    }
    const Transform trailer = rig_->trailer().transform();
    const Vehicle* nearest = nullptr;
    double nearest_z = -kInfinity;
    for (const Seen& seen : near_) {
        if (!seen.car->alive() || rig_->carries(*seen.car)) {
            continue;
        }
        const Vec3 at = trailer.to_local(seen.car->position());
        if (std::fabs(at.x) < 2.6 && at.z > rig_->size().deck_length * 0.5 - 1.0 && at.z < local.z - 1.5 && at.z > nearest_z) {
            nearest_z = at.z;
            nearest = seen.car;
        }
    }
    return nearest;
}

}  // namespace dh::game
