// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/damage/damage_model.hpp"
#include <algorithm>
#include <cmath>

namespace dh::damage {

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
    if (!std::isfinite(e.impulse) || !std::isfinite(e.px) || !std::isfinite(e.pz) || !alive()) {
        return 0.0;
    }
    const double excess = e.impulse - (e.wall ? params_.wall_threshold : params_.impulse_threshold);
    if (excess <= 0.0) {
        return 0.0;
    }
    const double damage = e.wall
        ? std::min(excess * params_.damage_per_impulse * params_.wall_severity, params_.wall_max_single_hit)
        : std::min(excess * params_.damage_per_impulse, params_.max_single_hit);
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
            hurt(static_cast<Zone>(kWheelFL + static_cast<int>(i)), damage * params_.wheel_share * falloff);
        }
    }

    double after = 0.0;
    for (double h : health_) after += h;
    return before - after;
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
        const double h = health_[static_cast<std::size_t>(kWheelFL) + i] / kFullHealth;
        fx.wheel_grip[i] = 0.6 + 0.4 * h;  // a bent wheel still rolls, badly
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
    // A bent front wheel drags the car toward its side.
    const double left_bend = 1.0 - health(kWheelFL) / kFullHealth;
    const double right_bend = 1.0 - health(kWheelFR) / kFullHealth;
    fx.steer_pull = 0.12 * (right_bend - left_bend);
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
