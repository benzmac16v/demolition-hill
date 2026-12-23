// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/bot.hpp"

namespace dh::game {
namespace {

// Speeds over the truck's, m/s.
constexpr double kMaxClosing = 8.0;
constexpr double kChaseSpeed = 14.0;     // when a long way behind
constexpr double kBoardingMargin = 2.5;
constexpr double kRampAttack = 5.0;

constexpr double kMergeDistance = 12.0;   // m behind the ramp where it lines up
constexpr double kFollowDistance = 25.0;  // m behind the ramp where it leaves the racing line
constexpr double kPassingLane = 6.0;      // m off the centreline to get by the rig
constexpr double kTruckNose = 3.0;

double angle_between(const Transform& a, const Transform& b) {
    return std::fabs(to_degrees(signed_angle(a.rotation.forward(), b.rotation.forward(), kUp)));
}

}  // namespace

void Chaser::drive(double dt) {
    const Transform trailer = rig_->trailer().transform();
    const Vec3 local = trailer.to_local(car_.position());
    const double truck_speed = rig_->truck().forward_speed();
    traffic_.ignore(charging() ? threat_car : nullptr);
    traffic_.update(dt);
    if (rig_->carries(car_)) {
        aboard(local, trailer);
        return;
    }
    if (unstick(dt)) {
        return;
    }
    if (lapped) {
        unlap(dt);
        return;
    }
    const double ramp_tail = rig_->size().deck_length * 0.5 + rig_->size().ramp_length;
    if (follow_track(trailer.apply({0.0, 0.0, ramp_tail}), truck_speed, dt)) {
        return;
    }
    if (charging() && threat_car != nullptr && flank_attack(local, trailer, truck_speed, dt)) {
        return;
    }
    approach(local, trailer, truck_speed, dt);
}

void Chaser::aboard(const Vec3& local, const Transform& trailer) {
    if (charging() && car_ahead_on_deck(local)) {
        // Behind the leader: keep shoving instead of parking.
        state_ = "shove";
        car_.set_input(1.0, 0.0, steer_toward(car_, trailer.apply({0.5 * charge_side, 0.0, local.z - 5.0}), 1.5), false);
    } else if (lapped) {
        // Riding a lap down scores nothing: drive off and go pass the truck.
        state_ = "leave";
        car_.set_input(1.0, 0.0, steer_toward(car_, trailer.apply({6.0 * charge_side, 0.0, local.z - 3.0})), false);
    } else {
        state_ = "ride";
        ride(local, trailer);
    }
}

void Chaser::ride(const Vec3& local, const Transform& trailer) {
    const double front_spot = -rig_->size().deck_length * 0.5 + 3.2;
    const double steer = steer_toward(car_, trailer.apply({0.0, 0.0, local.z - 5.0}), 1.5);
    // Rolling wheels don't grip sideways, so sit tight on the brakes through
    // the corners and shuffle forward on the straights.
    const bool turning = std::fabs(car_.world().angular_velocity(rig_->trailer().body()).y) > 0.12;
    if (local.z > front_spot && !turning && car_.ground_relative_speed() < 1.0) {
        car_.set_input(0.25, 0.0, steer, false);
    } else {
        car_.set_input(0.0, 1.0, steer, false);
    }
}

void Chaser::approach(const Vec3& local, const Transform& trailer, double truck_speed, double dt) {
    const TrailerSize& size = rig_->size();
    const double ramp_tail = size.deck_length * 0.5 + size.ramp_length;
    const bool behind = local.z > size.deck_length * 0.5 - 1.0;
    const double gap = local.z - ramp_tail;
    const bool alongside = !behind && local.z > -size.deck_length * 0.5 - 6.0 && std::fabs(local.x) < size.deck_width * 0.5 + 3.0;
    const bool queuing = behind && must_queue(local, dt);
    Vec3 target;
    double desired = 0.0;
    if (alongside) {
        // Ease off and drop back on our own side so we don't shove the
        // trailer sideways, then line up behind it.
        state_ = "alongside";
        target = {local.x >= 0.0 ? 4.5 : -4.5, 0.0, local.z - 10.0};
        desired = truck_speed - 3.0;
    } else if (queuing) {
        // Someone's ahead of us for the ramp: tuck in behind, a little to one
        // side, and take our turn (or their place if they make a mess of it).
        state_ = "queue";
        const double place = std::max(queue_ahead_z_ + 8.5, ramp_tail + 3.0);
        target = {1.6 * charge_side, 0.0, std::min(local.z, place + 8.0) - 8.0};
        desired = truck_speed + std::clamp((local.z - place) * 0.4, -3.0, 4.0);
    } else if (behind && gap < kMergeDistance && std::fabs(local.x) < 3.0 && boarding_ok(local, trailer)) {
        // Drive up the middle; a charging bot aims off-centre to clip the
        // rider's rear corner and spin them off the side.
        state_ = charging() ? "charge" : "attack";
        target = {charging() ? 0.6 * charge_side : 0.0, 0.0, local.z - 6.0};
        desired = truck_speed + kRampAttack + (charging() ? 4.0 * aggression : 0.0);
    } else if (behind && gap < kMergeDistance) {
        // Close behind but not lined up (or the rig is turning): hold station
        // a few metres back.
        state_ = "hold";
        target = {0.0, 0.0, std::min(local.z, ramp_tail + 6.0) - 6.0};
        desired = truck_speed + std::clamp((gap - 6.0) * 0.5, -3.0, 2.0);
    } else {
        // Close in on the ramp's tail; faster the further behind.
        state_ = "close";
        target = {0.0, 0.0, ramp_tail + 4.0};
        const double distance = car_.position().distance_to(trailer.apply(target));
        desired = truck_speed + std::clamp(distance * 0.4, kBoardingMargin, kMaxClosing + (charging() ? 3.0 : 0.0));
        desired = std::min(desired, corner_limit(here(), 0.0));
    }
    drive_to(trailer.apply(target), desired, dt);
}

// Whether to wait for the car ahead of us at the ramp. Patience is finite:
// hot-headed bots soon push past.
bool Chaser::must_queue(const Vec3& local, double dt) {
    if (charging() || barging_left_ > 0.0) {
        return false;
    }
    const Vehicle* ahead = traffic_.ahead_in_queue(local);
    if (ahead == nullptr) {
        queued_for_ = std::max(queued_for_ - dt, 0.0);
        return false;
    }
    queue_ahead_z_ = rig_->trailer().transform().to_local(ahead->position()).z;
    queued_for_ += dt;
    if (queued_for_ > mix(14.0, 5.0, aggression)) {
        queued_for_ = 0.0;
        barging_left_ = 3.0;
        return false;
    }
    return true;
}

// Side attack on a rider about to win: come up beside the trailer level with
// them, then steer into their flank. False when not in position for it.
bool Chaser::flank_attack(const Vec3& local, const Transform& trailer, double truck_speed, double dt) {
    const TrailerSize& size = rig_->size();
    if (local.z > size.deck_length * 0.5 + size.ramp_length + 14.0) {
        return false;  // still well behind: the normal approach brings us up
    }
    const Vec3 rider = trailer.to_local(threat_car->position());
    const double half_width = size.deck_width * 0.5;
    const double side = std::fabs(local.x) > 0.5 ? sign_of(local.x) : charge_side;
    // One good hit, then back off for another run: leaning on the trailer
    // doesn't reach the rider, it only folds up the rig.
    ram_rest_ = std::max(ram_rest_ - dt, 0.0);
    leaning_for_ = std::fabs(local.x) < half_width + 1.4 ? leaning_for_ + dt : 0.0;
    if (leaning_for_ > 0.4) {
        leaning_for_ = 0.0;
        ram_rest_ = 4.0;
    }
    if (std::fabs(local.z - rider.z) < 1.8 && ram_rest_ <= 0.0 && std::fabs(local.x) < half_width + 3.5) {
        state_ = "ram";
        drive_to(threat_car->position(), truck_speed + 2.0, dt);
    } else {
        state_ = "flank";
        drive_to(trailer.apply({side * (half_width + 2.8), 0.0, rider.z + 1.0}),
                 truck_speed + std::clamp((local.z - rider.z) * 0.5, -3.0, 4.0), dt);
    }
    return true;
}

// Far from the trailer: drive the racing line. False when close enough to
// line up directly.
bool Chaser::follow_track(const Vec3& ramp_tail, double truck_speed, double dt) {
    const double lap = track_.lap_length();
    const Spot at = where();
    const double behind = wrap(track_.where(rig_->trailer().body(), ramp_tail).along - at.along, lap);
    if (behind > lap - rig_->size().deck_length - rig_->size().ramp_length) {
        return false;  // past the ramp's tail: on it, or beside the trailer
    }
    const double truck_front = track_.where(rig_->truck().body(), rig_->truck().position()).along + kTruckNose;
    const double ahead_of_truck = wrap(at.along - truck_front, lap);
    double lateral = 0.0;
    double desired = 0.0;
    std::optional<double> keep_off;
    if (ahead_of_truck < 30.0) {
        // Just ahead of the rig on the lead lap: letting the truck past would
        // lap us, so keep clear of its path and run on round to its tail.
        state_ = "track-ahead";
        lateral = at.lateral >= 0.0 ? kPassingLane : -kPassingLane;
        desired = truck_speed + kMaxClosing;
        keep_off = rig_lateral();
    } else if (behind > kFollowDistance) {
        // Spread out over the track while there's a way to go; come in toward
        // the middle to line up as the ramp gets close.
        state_ = "track";
        desired = truck_speed + std::clamp(behind * 0.15, kBoardingMargin, kChaseSpeed);
        lateral = favourite_lane * std::clamp((behind - kFollowDistance) / 40.0, 0.0, 1.0);
    } else {
        return false;
    }
    lateral = traffic_.pick_lane(lateral, keep_off);
    drive_to(lane_point(at.along, lateral), std::min(desired, corner_limit(at.along, lateral)), dt);
    return true;
}

// A lap down: overtake the rig on whichever side we're on, until our nose
// passes its front bumper.
void Chaser::unlap(double dt) {
    const double lap = track_.lap_length();
    const Spot at = where();
    const double gap = wrap(track_.where(rig_->truck().body(), rig_->truck().position()).along - at.along, lap);
    double lateral = 0.0;
    std::optional<double> keep_off;
    if (gap < 60.0 || gap > lap - 15.0) {  // move over well before reaching the ramp
        lateral = at.lateral >= 0.0 ? kPassingLane : -kPassingLane;
        keep_off = rig_lateral();
    }
    state_ = "unlap";
    lateral = traffic_.pick_lane(lateral, keep_off);
    drive_to(lane_point(at.along, lateral),
             std::min(rig_->truck().forward_speed() + kMaxClosing, corner_limit(at.along, lateral)), dt);
}

double Chaser::rig_lateral() {
    return track_.where(rig_->trailer().body(), rig_->trailer().position()).lateral;
}

bool Chaser::car_ahead_on_deck(const Vec3& local) const {
    const Vec3 from = car_.position() + kUp * 0.3;
    const Vec3 to = rig_->trailer().transform().apply({local.x, local.y + 0.3, local.z - 6.0});
    const BodyId hit = car_.world().ray(from, to, {car_.body(), rig_->trailer().body()});
    return hit != kNoBody && !car_.world().is_static(hit);
}

// A rider is close enough to winning that this bot goes after them.
bool Chaser::charging() const {
    return aggression > 0.0 && threat > mix(0.85, 0.3, aggression);
}

// Commit to the ramp only on a fairly straight run, lined up with the
// trailer; on it, give up when hanging off its side.
bool Chaser::boarding_ok(const Vec3& local, const Transform& trailer) const {
    const double slack = charging() ? 1.6 : 1.0;
    const double off = angle_between(car_.transform(), trailer);
    if (local.z < rig_->size().deck_length * 0.5 + rig_->size().ramp_length + 1.0) {
        return std::fabs(local.x) < 0.8 * slack && off < 25.0 * slack;
    }
    return angle_between(rig_->truck().transform(), trailer) < 8.0 * slack && off < 12.0 * slack && std::fabs(local.x) < 1.5 * slack;
}

}  // namespace dh::game
