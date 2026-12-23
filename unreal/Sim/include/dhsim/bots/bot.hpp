// SPDX-License-Identifier: GPL-3.0-or-later
// The computer drivers. Bot is what they can all do whatever the event: hold
// a line and a speed without overdriving the tyres, back out of a wall, turn
// round after a spin, and say so when they're stuck for good.
#pragma once

#include <memory>
#include <string_view>
#include <vector>

#include "dhsim/bots/driving.hpp"
#include "dhsim/bots/traffic.hpp"
#include "dhsim/random.hpp"
#include "dhsim/track/track.hpp"
#include "dhsim/vehicle/rig.hpp"

namespace dh::game {

class Bot {
public:
    // `vehicles`: every vehicle in the event; must outlive the bot.
    Bot(Vehicle& car, Track& track, const std::vector<Vehicle*>& vehicles, const Rig* rig = nullptr);
    virtual ~Bot() = default;
    Bot(const Bot&) = delete;
    Bot& operator=(const Bot&) = delete;

    // Once a tick, before the car's own.
    void tick(double dt);
    // The car was in a crash.
    virtual void on_impact(const Impact&) {}

    // True once when the bot gives up (flipped, wedged) and wants to be put
    // back on the track.
    bool take_stuck();
    // Current decision, for debugging and tests.
    std::string_view state() const { return state_; }
    // Degrees from the nose round to the racing direction, + = turn right.
    double wrong_way();

    // The line round the track this bot likes, metres from the centreline.
    double favourite_lane = 0.0;
    // 0..1: how hard it goes after what it wants.
    double aggression = 0.5;
    // Seconds without getting anywhere along the track before giving up.
    double no_progress_seconds = 8.0;

protected:
    virtual void drive(double dt) = 0;
    // Standing still on purpose.
    virtual bool is_parked() const { return false; }
    // Not getting anywhere is fine just now.
    virtual bool may_dawdle() const { return false; }

    // Steers for `target` at `desired` m/s, minding the traffic and the grip.
    void drive_to(const Vec3& target, double desired, double dt);
    // Backs out of a wall, or turns round after a spin. True while it does.
    bool unstick(double dt);
    // A speed that leaves some grip in hand through the turns.
    double corner_limit(double here, double lane);
    // Where to aim to run along `lane`.
    Vec3 lane_point(double here, double lane);
    double here() { return where().along; }
    Spot where() { return track_.where(car_.body(), car_.position()); }

    Vehicle& car_;
    Track& track_;
    const std::vector<Vehicle*>& vehicles_;
    const Rig* rig_;
    Traffic traffic_;
    std::string_view state_;
    double throttle_limit_ = 1.0;
    double brake_limit_ = 1.0;
    double barging_left_ = 0.0;  // s of shoving through instead of following

private:
    bool fit_to_drive(double dt);
    bool going_nowhere(double dt);
    double u_turn_side();

    double groove_;  // m, the middle of the packed line
    bool stuck_ = false;
    double stuck_for_ = 0.0;
    double blocked_for_ = 0.0;
    double reverse_left_ = 0.0;
    double reverse_steer_ = 0.0;
    double last_speed_ = 0.0;
    double turn_side_ = 0.0;  // steer held through a U-turn; 0 = not turning
    double progress_at_ = 0.0;
    double no_progress_for_ = 0.0;
};

// A plain race: laps as fast as it dares, round the cars it catches. Stuck
// behind one for too long, it leans on them.
class Racer final : public Bot {
public:
    using Bot::Bot;
    // Share of the usual cornering grip it uses: quick ones and slow ones.
    double skill = 1.0;
    // Over the line: out of everyone's way at a gentle pace.
    bool finished = false;

private:
    void drive(double dt) override;
    bool may_dawdle() const override { return finished; }
    double held_up_for_ = 0.0;
};

// The derby: picks somebody, runs into them, backs off for another go. Given
// the choice it hits with the boot, to keep its radiator.
class DerbyBot final : public Bot {
public:
    DerbyBot(Vehicle& car, Track& track, const std::vector<Vehicle*>& vehicles, std::uint64_t seed)
        : Bot(car, track, vehicles), random_(seed) {}
    void on_impact(const Impact& impact) override;

private:
    void drive(double dt) override;
    bool may_dawdle() const override { return true; }
    void attack(double dt);
    void get_clear(double dt);
    void start_clearing();
    void choose_target();

    Random random_;
    const Vehicle* target_ = nullptr;
    double choose_left_ = 0.0;
    bool backwards_ = false;
    double clear_left_ = 0.0;
    double clear_way_ = -1.0;  // -1 in reverse
    double clear_steer_ = 0.0;
    double pushing_for_ = 0.0;
};

// King of the hill: lines up behind the ramp, drives up, parks at the front
// of the deck. When someone else is close to winning, an aggressive one goes
// and knocks them off. A lapped one passes the truck first, since riding a
// lap down scores nothing.
class Chaser final : public Bot {
public:
    Chaser(Vehicle& car, Track& track, const std::vector<Vehicle*>& vehicles, const Rig& rig)
        : Bot(car, track, vehicles, &rig) {}

    // The other car closest to winning, and how close (0..1). Set every tick.
    const Vehicle* threat_car = nullptr;
    double threat = 0.0;
    bool lapped = false;
    // Which side it rams a rider from (+1 right, -1 left).
    double charge_side = 1.0;

private:
    void drive(double dt) override;
    bool is_parked() const override { return rig_->carries(car_); }
    bool may_dawdle() const override { return rig_->carries(car_) || rig_->truck().forward_speed() < 3.0; }

    void aboard(const Vec3& local, const Transform& trailer);
    void approach(const Vec3& local, const Transform& trailer, double truck_speed, double dt);
    void ride(const Vec3& local, const Transform& trailer);
    bool must_queue(const Vec3& local, double dt);
    bool flank_attack(const Vec3& local, const Transform& trailer, double truck_speed, double dt);
    bool follow_track(const Vec3& ramp_tail, double truck_speed, double dt);
    void unlap(double dt);
    bool car_ahead_on_deck(const Vec3& local) const;
    bool charging() const;
    bool boarding_ok(const Vec3& local, const Transform& trailer) const;
    double rig_lateral();

    double queued_for_ = 0.0;
    double queue_ahead_z_ = 0.0;
    double leaning_for_ = 0.0;
    double ram_rest_ = 0.0;
};

}  // namespace dh::game
