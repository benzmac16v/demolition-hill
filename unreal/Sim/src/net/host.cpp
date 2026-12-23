// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/net/host.hpp"

namespace dh::game {
namespace {

// Softer rubs only mark the paint a little: not worth a packet.
constexpr double kScrapeImpulse = 1200.0;  // N*s
constexpr double kRpmPerStep = 40.0;

std::array<float, 3> floats(const Vec3& v) {
    return {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)};
}

dh::net::BodyState body_state(const Vehicle& vehicle) {
    dh::net::BodyState state;
    const Transform xf = vehicle.transform();
    state.position = floats(xf.origin);
    state.rotation = {static_cast<float>(xf.rotation.x), static_cast<float>(xf.rotation.y), static_cast<float>(xf.rotation.z),
                      static_cast<float>(xf.rotation.w)};
    state.linear_velocity = floats(vehicle.velocity());
    state.angular_velocity = floats(vehicle.world().angular_velocity(vehicle.body()));
    const dh::vehicle::VehicleTelemetry& engine = vehicle.sim().telemetry();
    state.extra[0] = static_cast<std::uint8_t>(std::clamp(engine.gear + 2, 0, 15));
    state.extra[1] = static_cast<std::uint8_t>(std::clamp(engine.engine_rpm / kRpmPerStep, 0.0, 255.0));
    return state;
}

}  // namespace

HostNet::HostNet(Round& round) : round_(round) {
    for (const CarSpec& car : round.config().cars) {
        if (car.human && car.peer != round.config().local_peer) {
            peers_.insert(car.peer);
        }
    }
    round_.set_everyone_ready(peers_.empty());
}

void HostNet::receive_input(int peer, const Bytes& data) {
    const auto input = parse_input(data, round_.config().round_id);
    if (input && round_.receive(peer, *input)) {
        ready_.insert(peer);
    }
}

std::vector<std::string> HostNet::still_loading() const {
    std::vector<std::string> names;
    for (const CarSpec& car : round_.config().cars) {
        if (car.human && peers_.count(car.peer) > 0 && ready_.count(car.peer) == 0) {
            names.push_back(car.name);
        }
    }
    return names;
}

std::vector<Outgoing> HostNet::tick(const std::vector<Round::CarImpact>& impacts) {
    ++tick_;
    round_.set_everyone_ready(still_loading().empty());
    std::vector<Outgoing> out;
    for (const Round::CarImpact& impact : impacts) {
        const bool dents = impact.impact.damage > 0.0;
        if (!dents && impact.impact.impulse < kScrapeImpulse) {
            continue;
        }
        const Bytes data = write_impact(round_.config().round_id, impact);
        for (const int peer : peers_) {
            out.push_back({peer, Packet::Impact, dents, data});
        }
    }
    if (tick_ % kSnapshotInterval == 0 && !peers_.empty()) {
        Snapshot state = snapshot();
        for (const int peer : peers_) {
            state.acknowledged = round_.last_sequence(peer);
            out.push_back({peer, Packet::Snapshot, false, write(state, round_.config().round_id)});
        }
    }
    return out;
}

Snapshot HostNet::snapshot() {
    Snapshot s;
    s.tick = tick_;
    s.phase = round_.phase();
    s.countdown = round_.countdown();
    s.result = round_.result();
    const bool with_damage = ++snapshots_ % kDamageEvery == 0;
    for (int id = 0; id < round_.car_count(); ++id) {
        const Vehicle& car = round_.car(id);
        s.alive.push_back(car.alive());
        s.on_trailer.push_back(round_.rig() != nullptr && round_.rig()->carries(car));
        if (with_damage) {
            s.damage.push_back(car.damage_state());
        }
    }
    for (const Vehicle* vehicle : round_.bodies()) {
        s.bodies.push_back(body_state(*vehicle));
    }
    return s;
}

}  // namespace dh::game
