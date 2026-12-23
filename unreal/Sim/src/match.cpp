// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/match.hpp"

namespace dh::game {

Match::Match(RoundConfig config, double now_ms) : round_(std::move(config)) {
    if (round_.config().mode == RoundConfig::Mode::Host) {
        host_ = std::make_unique<HostNet>(round_);
    } else if (round_.is_client()) {
        client_ = std::make_unique<ClientNet>(round_, now_ms);
    }
    for (const Vehicle* vehicle : round_.bodies()) {
        after_.push_back(vehicle->transform());
    }
    before_ = after_;
    watched_ = body_of_car(round_.player_id());
}

void Match::advance(double seconds, double now_ms) {
    owed_ = std::min(owed_ + std::max(seconds, 0.0), kMaxTicksPerFrame * kTickSeconds);
    // A hair of slack, so 60 frames a second make two ticks each and not now
    // and then one or three.
    while (owed_ >= kTickSeconds - 1e-9) {
        owed_ = std::max(owed_ - kTickSeconds, 0.0);
        tick(now_ms);
    }
}

void Match::tick(double now_ms) {
    round_.before_step();
    const std::vector<Round::CarImpact> impacts = round_.take_impacts();
    impacts_.insert(impacts_.end(), impacts.begin(), impacts.end());
    if (host_) {
        for (Outgoing& out : host_->tick(impacts)) {
            outgoing_.push_back(std::move(out));
        }
    }
    if (client_) {
        if (auto input = client_->tick(now_ms)) {
            outgoing_.push_back({kHostPeer, Packet::Input, false, std::move(*input)});
        }
    }
    round_.world().step(kTickSeconds);
    remember_poses();
    if (round_.phase() == Phase::Racing) {
        seconds_racing_ += kTickSeconds;
    }
    // The car we were watching has been wrecked: on to another.
    const int id = watched_ - body_of_car(0);
    if (id >= 0 && !round_.car(id).alive() && id != round_.player_id()) {
        watch_next(1);
    }
}

void Match::remember_poses() {
    before_.swap(after_);
    for (std::size_t i = 0; i < after_.size(); ++i) {
        after_[i] = round_.bodies()[i]->transform();
    }
    for (const Vehicle* moved : round_.take_jumps()) {
        for (std::size_t i = 0; i < after_.size(); ++i) {
            if (round_.bodies()[i] == moved) {
                before_[i] = after_[i];
            }
        }
    }
}

Transform Match::pose(int body) const {
    const auto i = static_cast<std::size_t>(body);
    const double t = std::clamp(owed_ / kTickSeconds, 0.0, 1.0);
    return {mix(before_[i].origin, after_[i].origin, t), slerp(before_[i].rotation, after_[i].rotation, t)};
}

double Match::engine_rpm(int body) const {
    const Vehicle& vehicle = *round_.bodies()[static_cast<std::size_t>(body)];
    return client_ && body != body_of_car(round_.player_id()) ? client_->engine_rpm(body) : vehicle.sim().telemetry().engine_rpm;
}

std::vector<int> Match::watchable() const {
    std::vector<int> bodies;
    if (round_.rig() != nullptr) {
        bodies.push_back(1);  // the trailer: that's where it happens
    }
    for (int id = 0; id < round_.car_count(); ++id) {
        if (round_.car(id).alive()) {
            bodies.push_back(body_of_car(id));
        }
    }
    return bodies;
}

void Match::watch_next(int step) {
    if (round_.car(round_.player_id()).alive()) {
        return;
    }
    const std::vector<int> bodies = watchable();
    if (bodies.empty()) {
        return;
    }
    const auto count = static_cast<int>(bodies.size());
    const auto now = std::find(bodies.begin(), bodies.end(), watched_);
    const int at = now == bodies.end() ? (step > 0 ? 0 : count - 1) : (static_cast<int>(now - bodies.begin()) + step % count + count) % count;
    watched_ = bodies[static_cast<std::size_t>(at)];
}

void Match::receive(int peer, Packet kind, const Bytes& data, double now_ms) {
    if (host_) {
        if (kind == Packet::Input) {
            host_->receive_input(peer, data);
        }
    } else if (client_ && peer == kHostPeer) {
        if (kind == Packet::Snapshot) {
            client_->receive_snapshot(data, now_ms);
        } else if (kind == Packet::Impact) {
            client_->receive_impact(data);
        }
    }
}

void Match::peer_left(int peer) {
    if (host_) {
        host_->peer_left(peer);
    }
}

void Match::request_reset() {
    if (round_.phase() != Phase::Racing) {
        return;
    }
    if (client_) {
        client_->request_reset();
    } else {
        round_.respawn(round_.player_id());
    }
}

bool Match::take_finished() {
    return round_.result().finished && !std::exchange(finish_seen_, true);
}

}  // namespace dh::game
