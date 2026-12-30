// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstdint>

namespace dh::damage {

// Gameplay damage zones. Body zones soak most of a hit; the engine and
// radiator take a share depending on where the hit lands, so (as in a real
// derby) backing into people protects your engine.
enum Zone : int {
    kFront = 0,
    kRear,
    kLeft,
    kRight,
    kEngine,
    kRadiator,
    kWheelFL,
    kWheelFR,
    kWheelRL,
    kWheelRR,
    kZoneCount
};

constexpr double kFullHealth = 100.0;

struct DamageParams {
    double impulse_threshold = 3000.0;     // N*s; harder than a shove
    double damage_per_impulse = 1.0 / 300.0;  // health per N*s above threshold
    double max_single_hit = 60.0;          // cap per event (no one-shot deaths)
    // Concrete gives nothing, where another car folds and rolls away: it hurts
    // from a lighter touch, more for every N*s, and more at once.
    double wall_threshold = 1400.0;
    double wall_severity = 1.7;
    double wall_max_single_hit = 85.0;
    double engine_share_front = 0.35;      // of a hit's damage
    double engine_share_side = 0.15;
    double engine_share_rear = 0.04;
    double radiator_share_front = 0.7;
    double wheel_share = 0.6;              // of a hit's damage at the wheel itself
    double wheel_reach = 1.3;              // m; wheels farther than this are untouched
    double corner_firmness = 4.0;          // a sound corner of the body against its spring
    double overheat_rate = 1.0;            // engine health/s once the radiator is gone, at half load
    double overheat_idling = 0.4;          // share of that with no load; flat out it's as much more
    double half_length = 2.4;              // m, body footprint used to pick a zone
    double half_width = 0.9;               // m
    double wheel_x = 0.8;                  // m, half track
    double wheel_z = 1.5;                  // m, half wheelbase
};

// One collision, in the car's local frame (forward -Z, right +X, up +Y).
struct ImpactEvent {
    double px = 0.0, py = 0.0, pz = 0.0;  // contact point
    double impulse = 0.0;                 // N*s, magnitude
    bool wall = false;                    // against something that can't move
};

// How damage changes the car's handling. Fed to VehicleSim.
struct DamageEffects {
    double engine_power = 1.0;                       // torque multiplier
    std::array<double, 4> wheel_grip{1.0, 1.0, 1.0, 1.0};  // FL, FR, RL, RR
    // What's left of the body's stiffness where each spring pushes on it: 1 is
    // sound. A bashed corner gives before its spring does.
    std::array<double, 4> corner_stiffness{1.0, 1.0, 1.0, 1.0};
    // Nothing left of the corner: its spring has snapped.
    std::array<bool, 4> spring_broken{};
    // What's left of its stiffness against twisting from end to end.
    double body_stiffness = 1.0;
    double steer_pull = 0.0;                         // steering offset, + = right
    bool alive = true;
};

class DamageModel {
public:
    explicit DamageModel(const DamageParams& params = {});

    // Applies one impact; returns the total health removed.
    double apply_impact(const ImpactEvent& event);
    // Time-based damage (an engine with no radiator overheats).
    // load: 0..1, how hard the engine is working.
    void step(double dt, double load = 0.5);

    double health(Zone zone) const { return health_[static_cast<std::size_t>(zone)]; }
    bool alive() const { return health(kEngine) > 0.0; }
    DamageEffects effects() const;
    Zone body_zone_for(double px, double pz) const;
    void reset();

    // Network form: one byte per zone (0..100, rounded up so a living
    // engine never reads as dead).
    std::array<std::uint8_t, kZoneCount> pack() const;
    void unpack(const std::array<std::uint8_t, kZoneCount>& bytes);

    const DamageParams& params() const { return params_; }

private:
    void hurt(Zone zone, double amount);

    DamageParams params_;
    std::array<double, kZoneCount> health_{};
};

}  // namespace dh::damage
