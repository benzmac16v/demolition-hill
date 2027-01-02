// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/damage/damage_model.hpp"
#include <algorithm>
#include <cmath>

namespace dh::damage {

namespace {

constexpr double kFrontToe = 0.07, kRearToe = 0.035;  // rad (4 and 2 degrees) with nothing left of the wheel's mount
// A car coasting on one flat front tire slowed by another 0.05 g or so
// (J.S. Held, deceleration rates of vehicles with disabled tires).
constexpr double kBentDrag = 0.15;
constexpr double kRubsBelow = 10.0;    // health from which the bodywork touches the tire
constexpr double kRub = 250.0;         // N*m
constexpr double kFlatFrom = 15.0, kFlatAt = 5.0;  // health over which the tire goes down

}  // namespace

DamageModel::DamageModel(const DamageParams& params) : params_(params) {
    reset();
}

void DamageModel::reset() {
    health_.fill(kFullHealth);
}

Zone DamageModel::body_zone_for(double px, double pz) const {
    const double along = std::fabs(pz) / params_.half_length;
    const double across = std::fabs(px) / params_.half_width;
    if (along >= across) {
        return pz < 0.0 ? kFront : kRear;  // forward is -Z
    }
    return px < 0.0 ? kLeft : kRight;
}

void DamageModel::hurt(Zone zone, double amount) {
    auto& h = health_[static_cast<std::size_t>(zone)];
    h = std::max(0.0, h - amount);
}

double DamageModel::apply_impact(const ImpactEvent& e) {
    if (!std::isfinite(e.impulse) || !std::isfinite(e.px) || !std::isfinite(e.pz) || !std::isfinite(e.mass) || !alive()) {
        return 0.0;
    }
    const double excess = e.impulse - (e.wall ? params_.wall_bump_speed * e.mass : params_.impulse_threshold);
    if (excess <= 0.0) {
        return 0.0;
    }
    const double damage =
        std::min(excess * params_.damage_per_impulse * (e.wall ? params_.wall_severity : 1.0), params_.max_single_hit);
    const double before = [&] {
        double sum = 0.0;
        for (double h : health_) sum += h;
        return sum;
    }();

    const Zone zone = body_zone_for(e.px, e.pz);
    hurt(zone, damage);
    switch (zone) {
        case kFront:
            hurt(kEngine, damage * params_.engine_share_front);
            hurt(kRadiator, damage * params_.radiator_share_front);
            break;
        case kRear:
            hurt(kEngine, damage * params_.engine_share_rear);
            break;
        default:
            hurt(kEngine, damage * params_.engine_share_side);
            break;
    }
    const std::array<std::array<double, 2>, 4> wheels{{{-params_.wheel_x, -params_.wheel_z},
                                                       {params_.wheel_x, -params_.wheel_z},
                                                       {-params_.wheel_x, params_.wheel_z},
                                                       {params_.wheel_x, params_.wheel_z}}};
    for (std::size_t i = 0; i < wheels.size(); ++i) {
        const double distance = std::hypot(e.px - wheels[i][0], e.pz - wheels[i][1]);
        const double falloff = 1.0 - distance / params_.wheel_reach;
        if (falloff > 0.0) {
            const bool square = (zone == kLeft || zone == kRight) && distance < params_.wheel_side_reach;
            hurt(static_cast<Zone>(kWheelFL + static_cast<int>(i)),
                 damage * (square ? params_.wheel_side_share : params_.wheel_share) * falloff);
        }
    }

    double after = 0.0;
    for (double h : health_) after += h;
    return before - after;
}

double DamageModel::apply_flattening(double hood, double roof, double trunk, double side) {
    if (!std::isfinite(hood + roof + trunk + side) || hood < 0.0 || roof < 0.0 || trunk < 0.0) {
        return 0.0;
    }
    const auto sum = [this] {
        double all = 0.0;
        for (double h : health_) all += h;
        return all;
    };
    const double before = sum();
    hurt(kFront, hood * params_.flat_body);
    hurt(kRear, trunk * params_.flat_body);
    // `side`: -1 all of it on the left .. 1 on the right.
    const double right = 0.5 + 0.5 * std::clamp(side, -1.0, 1.0);
    hurt(kLeft, roof * params_.flat_body * (1.0 - right) * 2.0 * 0.6);
    hurt(kRight, roof * params_.flat_body * right * 2.0 * 0.6);
    if (alive()) {
        hurt(kEngine, hood * params_.flat_engine);
        hurt(kRadiator, hood * params_.flat_radiator);
    }
    return before - sum();
}

void DamageModel::step(double dt, double load) {
    if (dt > 0.0 && health(kRadiator) <= 0.0 && alive()) {
        hurt(kEngine, params_.overheat_rate * dt *
                          (params_.overheat_idling + 2.0 * (1.0 - params_.overheat_idling) * std::clamp(load, 0.0, 1.0)));
    }
}

DamageEffects DamageModel::effects() const {
    DamageEffects fx;
    fx.alive = alive();
    const double engine = health(kEngine);
    // Full power down to 60% health, then fading to 35% just before it dies.
    fx.engine_power = !fx.alive ? 0.0 : 0.35 + 0.65 * std::clamp(engine / 60.0, 0.0, 1.0);
    for (std::size_t i = 0; i < 4; ++i) {
        const double left = health_[static_cast<std::size_t>(kWheelFL) + i];
        const double bent = 1.0 - left / kFullHealth;
        // A bent wheel still rolls, badly: out of line, so that the tire scrubs,
        // drags and pulls the car its way. Near the end the tire goes flat and the
        // bodywork rubs on it.
        fx.wheel_grip[i] = 1.0 - 0.3 * bent;
        fx.wheel_toe[i] = (i % 2 == 0 ? -1.0 : 1.0) * (i < 2 ? kFrontToe : kRearToe) * bent;
        fx.wheel_drag[i] = kBentDrag * bent * bent;  // a slight bend hardly shows
        fx.wheel_rub[i] = kRub * std::clamp(1.0 - left / kRubsBelow, 0.0, 1.0);
        fx.wheel_flat[i] = std::clamp((kFlatFrom - left) / (kFlatFrom - kFlatAt), 0.0, 1.0);
    }
    // Every corner stands on the metal round it: the end, the side and what
    // holds the wheel. Bashed in, it gives like a second spring under the first.
    const auto lost = [this](Zone zone) { return 1.0 - health(zone) / kFullHealth; };
    for (std::size_t i = 0; i < 4; ++i) {
        const Zone end = i < 2 ? kFront : kRear;
        const Zone side = i % 2 == 0 ? kLeft : kRight;
        const double sound = std::max(
            0.3, 1.0 - 0.4 * lost(end) - 0.3 * lost(side) - 0.4 * lost(static_cast<Zone>(static_cast<int>(kWheelFL) + static_cast<int>(i))));
        const auto gone = [this](Zone zone) { return health(zone) <= 0.0; };
        const Zone wheel = static_cast<Zone>(static_cast<int>(kWheelFL) + static_cast<int>(i));
        fx.spring_broken[i] = gone(wheel) || (gone(end) && gone(side));
        const double firm = params_.corner_firmness;
        fx.corner_stiffness[i] = (1.0 + 1.0 / firm) / (1.0 + 1.0 / (firm * sound * sound));
    }
    // The sills and roof along the sides hold it straight; the ends close the box.
    const double box = 1.0 - 0.35 * (lost(kLeft) + lost(kRight)) - 0.15 * (lost(kFront) + lost(kRear));
    fx.body_stiffness = std::max(0.05, box * box * box);
    return fx;
}

std::array<std::uint8_t, kZoneCount> DamageModel::pack() const {
    std::array<std::uint8_t, kZoneCount> bytes{};
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        bytes[i] = static_cast<std::uint8_t>(std::clamp(std::ceil(health_[i]), 0.0, kFullHealth));
    }
    return bytes;
}

void DamageModel::unpack(const std::array<std::uint8_t, kZoneCount>& bytes) {
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        health_[i] = std::min(static_cast<double>(bytes[i]), kFullHealth);
    }
}

}  // namespace dh::damage
