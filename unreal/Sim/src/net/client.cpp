// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/net/client.hpp"

namespace dh::game {
namespace {

constexpr int kInputInterval = 2;       // ticks: 60 a second
constexpr double kMaxLeadMs = 300.0;    // furthest a body is carried past its last snapshot
constexpr double kEaseSeconds = 0.09;   // how fast a wrong guess is eased out
constexpr double kEaseLimit = 4.0;      // m; beyond this a body is just moved
constexpr double kQuietMs = 1000.0;
constexpr double kSnapDistance = 4.0;   // m; beyond this our own car is snapped
constexpr double kSoftGain = 0.2;       // share of the error corrected per snapshot
constexpr int kRideExitSnapshots = 3;
constexpr std::size_t kHistory = 256;
constexpr double kFirstRttMs = 60.0;
constexpr int kResetRepeats = 6;        // inputs may get lost
constexpr double kRpmPerStep = 40.0;

Vec3 vec(const std::array<float, 3>& v) {
    return {static_cast<double>(v[0]), static_cast<double>(v[1]), static_cast<double>(v[2])};
}

}  // namespace

Vec3 carry_position(const Vec3& at, const Vec3& linear, const Vec3& angular, double seconds) {
    return at + linear * seconds + angular.cross(linear) * (0.5 * seconds * seconds);
}

Quat carry_rotation(const Quat& rotation, const Vec3& angular, double seconds) {
    const Vec3 spin = angular * seconds;
    const double angle = spin.length();
    return angle < 1e-4 ? rotation : (Quat::about(spin.normalized(), angle) * rotation).normalized();
}

ClientNet::ClientNet(Round& round, double now_ms)
    : round_(round), first_(round.rig() != nullptr ? 2 : 0), ease_(round.bodies().size()), heard_ms_(now_ms) {}

double ClientNet::ping_ms() const {
    return rtt_ms_ >= 0.0 ? rtt_ms_ : kFirstRttMs;
}

bool ClientNet::is_quiet(double now_ms) const {
    return now_ms - heard_ms_ > kQuietMs;
}

double ClientNet::engine_rpm(int index) const {
    const auto i = static_cast<std::size_t>(index);
    return newest_ && i < newest_->bodies.size() ? newest_->snapshot.bodies[i].extra[1] * kRpmPerStep : 0.0;
}

void ClientNet::request_reset() {
    reset_repeats_ = kResetRepeats;
}

// --- Receiving -----------------------------------------------------------------

void ClientNet::receive_snapshot(const Bytes& data, double now_ms) {
    auto parsed = parse_snapshot(data, round_.config().round_id, round_.car_count(), static_cast<int>(round_.bodies().size()));
    if (!parsed) {
        return;
    }
    heard_ms_ = now_ms;
    clock_.add(parsed->tick, now_ms);
    if (newest_ && parsed->tick <= newest_->snapshot.tick) {
        return;  // stale or duplicate
    }
    Received next{std::move(*parsed), {}};
    for (const dh::net::BodyState& b : next.snapshot.bodies) {
        const Quat q{static_cast<double>(b.rotation[0]), static_cast<double>(b.rotation[1]), static_cast<double>(b.rotation[2]),
                     static_cast<double>(b.rotation[3])};
        next.bodies.push_back({vec(b.position), q.normalized(), vec(b.linear_velocity), vec(b.angular_velocity)});
    }
    measure_round_trip(next.snapshot.acknowledged, now_ms);
    ease_into(next);
    apply_state(next.snapshot);
    newest_ = std::move(next);
    unreconciled_ = true;
}

void ClientNet::receive_impact(const Bytes& data) {
    if (const auto impact = parse_impact(data, round_.config().round_id, round_.car_count())) {
        round_.add_impact(impact->car, impact->impact);
    }
}

void ClientNet::apply_state(const Snapshot& s) {
    round_.set_phase(s.phase, s.countdown);
    round_.set_result(s.result);
    for (std::size_t i = 0; i < s.damage.size(); ++i) {
        round_.car(static_cast<int>(i)).set_damage_state(s.damage[i]);
    }
}

void ClientNet::measure_round_trip(std::uint16_t acknowledged, double now_ms) {
    const auto sent = sent_.find(acknowledged);
    if (acknowledged == last_acknowledged_ || sent == sent_.end()) {
        return;
    }
    last_acknowledged_ = acknowledged;
    const double sample = now_ms - sent->second;
    rtt_ms_ = rtt_ms_ < 0.0 ? sample : mix(rtt_ms_, sample, 0.03);
}

// The new snapshot moves our guess of every body: remember the difference, so
// the view keeps its place and slides over to the new guess.
void ClientNet::ease_into(const Received& next) {
    if (!newest_) {
        return;
    }
    for (std::size_t i = 0; i < ease_.size(); ++i) {
        const Pose was = carried(*newest_, i);
        const Pose is = carried(next, i);
        const Vec3 off = was.position + ease_[i].position - is.position;
        if (off.length() > kEaseLimit) {
            ease_[i] = {};
            continue;
        }
        ease_[i] = {off, (ease_[i].rotation * was.rotation * is.rotation.inverse()).normalized()};
    }
}

// Where a body of a snapshot is at the present.
ClientNet::Pose ClientNet::carried(const Received& from, std::size_t index) const {
    const double seconds = std::clamp((present_ - from.snapshot.tick) * SnapshotClock::kTickMs, 0.0, kMaxLeadMs) / 1000.0;
    Pose pose = from.bodies[index];
    pose.position = carry_position(pose.position, pose.linear, pose.angular, seconds);
    pose.rotation = carry_rotation(pose.rotation, pose.angular, seconds);
    return pose;
}

// --- Every tick ----------------------------------------------------------------

std::optional<Bytes> ClientNet::tick(double now_ms) {
    ++tick_;
    if (unreconciled_) {
        reconcile();
        unreconciled_ = false;
    }
    std::optional<Bytes> input;
    if (tick_ % kInputInterval == 0) {
        input = next_input(now_ms);
    }
    if (newest_) {
        show(now_ms);
    }
    return input;
}

Bytes ClientNet::next_input(double now_ms) {
    const dh::vehicle::DriverInput& held = round_.player().input();
    RemoteInput input;
    input.sequence = ++sequence_;
    input.throttle = held.throttle;
    input.brake = held.brake;
    input.steer = held.steer;
    input.handbrake = held.handbrake;
    input.gear = held.gear;
    input.reset = reset_repeats_ > 0;
    reset_repeats_ = std::max(reset_repeats_ - 1, 0);
    sent_[sequence_] = now_ms;
    sent_.erase(static_cast<std::uint16_t>(sequence_ - kHistory));
    return write_input(round_.config().round_id, input);
}

void ClientNet::reconcile() {
    const auto me = static_cast<std::size_t>(round_.player_id());
    const Snapshot& s = newest_->snapshot;
    Vehicle& car = round_.player();
    // Ride (or lie wrecked) as a host-driven body; drive predicted otherwise.
    if (s.on_trailer[me] || !s.alive[me]) {
        off_trailer_ = 0;
        if (!following_) {
            following_ = true;
            hand_over();
            car.world().set_kinematic(car.body(), true);
        }
        return;
    }
    if (following_) {
        if (++off_trailer_ < kRideExitSnapshots) {
            return;
        }
        // Drive on from where the car is shown, which is already the present.
        following_ = false;
        history_.clear();
        car.world().set_kinematic(car.body(), false);
        car.world().set_velocity(car.body(), newest_->bodies[own_body()].linear, newest_->bodies[own_body()].angular);
        return;
    }
    // Compare with where we were when our clock showed the host's tick. Going
    // by the last input the host had applied instead would add the jitter of
    // both computers' frames, which the car then shivers with.
    if (const auto past = own_state_at(s.tick)) {
        correct(*newest_, *past);
    }
}

// Shifts our car by the measured error (all of it if large, a share if not)
// rather than to the host's state, which is a round trip old.
void ClientNet::correct(const Received& now, const Pose& past) {
    const Pose& truth = now.bodies[own_body()];
    const Vec3 error = truth.position - past.position;
    const double distance = error.length();
    ++quality_.corrections;
    quality_.error_sum += distance;
    quality_.error_max = std::max(quality_.error_max, distance);
    const bool snap = distance > kSnapDistance;
    const double gain = snap ? 1.0 : kSoftGain;
    const Vec3 shift = error * gain;
    const Quat turn = slerp({}, (truth.rotation * past.rotation.inverse()).normalized(), gain).normalized();
    const Vec3 faster = (truth.linear - past.linear) * gain;

    Vehicle& car = round_.player();
    World& world = car.world();
    const Transform xf = car.transform();
    const Vec3 angular = world.angular_velocity(car.body());
    const Vec3 linear = car.velocity();
    world.set_transform(car.body(), {xf.origin + shift, (turn * xf.rotation).normalized()});
    world.set_velocity(car.body(), linear + faster, angular);
    if (snap) {
        ++quality_.hard_snaps;
        round_.note_jump(car);
    }
    // Keep the history on the corrected path, so the same error isn't
    // corrected again by the next snapshots.
    for (Moment& m : history_) {
        if (m.at >= now.snapshot.tick - 1.0) {
            m.pose.position += shift;
            m.pose.rotation = (turn * m.pose.rotation).normalized();
            m.pose.linear += faster;
        }
    }
}

// Our car stops being predicted: ease from where it was shown.
void ClientNet::hand_over() {
    const Pose to = carried(*newest_, own_body());
    const Transform xf = round_.player().transform();
    const Vec3 off = xf.origin - to.position;
    ease_[own_body()] = off.length() > kEaseLimit ? Ease{} : Ease{off, (xf.rotation * to.rotation.inverse()).normalized()};
}

// Moves every host-driven body to where it should be after this step.
void ClientNet::show(double now_ms) {
    present_ = clock_.advance(now_ms) + ping_ms() / SnapshotClock::kTickMs;
    remember();
    const double keep = std::exp(-kTickSeconds / kEaseSeconds);
    for (std::size_t i = 0; i < ease_.size(); ++i) {
        ease_[i].position *= keep;
        ease_[i].rotation = slerp({}, ease_[i].rotation, keep);
        if (i == own_body() && !following_) {
            continue;
        }
        Vehicle& vehicle = body(i);
        const Pose pose = carried(*newest_, i);
        const Transform target{pose.position + ease_[i].position, (ease_[i].rotation * pose.rotation).normalized()};
        World& world = vehicle.world();
        if (vehicle.position().distance_to(target.origin) > kEaseLimit) {
            world.set_transform(vehicle.body(), target);
            round_.note_jump(vehicle);
        }
        world.move_kinematic(vehicle.body(), target, kTickSeconds);
    }
}

void ClientNet::remember() {
    if (!history_.empty() && std::fabs(present_ - history_.back().at) > SnapshotClock::kJumpTicks) {
        history_.clear();  // the clock was reset; the old times mean nothing now
    }
    const Vehicle& car = round_.player();
    const Transform xf = car.transform();
    history_.push_back({present_, {xf.origin, xf.rotation, car.velocity(), {}}});
    if (history_.size() > kHistory) {
        history_.pop_front();
    }
}

std::optional<ClientNet::Pose> ClientNet::own_state_at(double host_tick) const {
    for (std::size_t i = history_.size(); i-- > 1;) {
        const Moment& a = history_[i - 1];
        const Moment& b = history_[i];
        if (a.at <= host_tick && b.at >= host_tick) {
            const double t = std::clamp((host_tick - a.at) / std::max(b.at - a.at, 0.001), 0.0, 1.0);
            return Pose{mix(a.pose.position, b.pose.position, t), slerp(a.pose.rotation, b.pose.rotation, t),
                        mix(a.pose.linear, b.pose.linear, t), {}};
        }
    }
    return std::nullopt;
}

}  // namespace dh::game
