// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/bots/bot.hpp"

namespace dh::game {
namespace {

constexpr double kChooseSeconds = 2.5;
constexpr double kGoodHit = 3000.0;     // N*s worth backing off for another run
constexpr double kReverseCone = 0.6;    // rad off straight behind that gets the boot
constexpr double kReverseReach = 24.0;  // m
constexpr double kWallMargin = 1.5;     // m short of the edge: stop backing away

}  // namespace

void DerbyBot::drive(double dt) {
    choose_left_ -= dt;
    if (clear_left_ > 0.0) {
        get_clear(dt);
        return;
    }
    if (target_ == nullptr || !target_->alive() || choose_left_ <= 0.0) {
        choose_target();
    }
    if (target_ == nullptr) {
        state_ = "alone";
        car_.set_input(0.0, 0.0, 0.0, true);
        return;
    }
    attack(dt);
}

void DerbyBot::attack(double dt) {
    // Where they'll be when we arrive.
    const double gap = car_.position().distance_to(target_->position());
    const double speed = car_.velocity().length();
    const double arrive = std::clamp(gap / std::max(speed, 6.0), 0.0, 1.5);
    const Vec3 aim = target_->position() + target_->velocity() * arrive;
    const Vec3 local = car_.transform().to_local(aim);
    const double pedal = mix(0.75, 1.0, aggression);
    if (backwards_) {
        state_ = "reverse in";
        // Backing up, the tail goes the way the wheel is turned.
        car_.set_input(0.0, pedal, std::clamp(std::atan2(local.x, local.z) * 1.8, -1.0, 1.0), false);
    } else {
        state_ = "ram";
        throttle_limit_ = ease_throttle(car_, throttle_limit_, dt);
        const double throttle = std::min(pedal, heading_throttle_cap(car_, aim));
        car_.set_input(std::min(throttle, std::max(throttle_limit_, 0.5)), 0.0, steer_toward(car_, aim, 1.4), false);
    }
    // Locked together or against the wall: enough of that.
    pushing_for_ = speed < 1.5 ? pushing_for_ + dt : 0.0;
    if (pushing_for_ > 1.3) {
        start_clearing();
    }
}

void DerbyBot::get_clear(double dt) {
    state_ = "back off";
    clear_left_ -= dt;
    const Vec3 heading = car_.transform().rotation.forward() * clear_way_;
    const double ahead = track_.locate(car_.position() + heading * 3.5).lateral;
    if (ahead > track_.half_width() - kWallMargin && car_.velocity().dot(heading) > 0.0) {
        clear_left_ = 0.0;  // no room to go on
    }
    if (clear_way_ < 0.0) {
        car_.set_input(0.0, 1.0, clear_steer_, false);
    } else {
        car_.set_input(0.8, 0.0, clear_steer_, false);
    }
    if (clear_left_ <= 0.0) {
        choose_target();
    }
}

void DerbyBot::start_clearing() {
    clear_way_ = backwards_ ? 1.0 : -1.0;
    clear_steer_ = random_.between(-0.8, 0.8);
    clear_left_ = random_.between(1.6, 2.8) - aggression * 0.6;
    pushing_for_ = 0.0;
}

// Somebody near, preferably side-on; never the same choice for everyone, or
// the whole field would pile onto one car.
void DerbyBot::choose_target() {
    choose_left_ = kChooseSeconds;
    double best = kInfinity;
    const Vehicle* before = target_;
    target_ = nullptr;
    const Vec3 at = car_.position();
    for (const Vehicle* other : vehicles_) {
        if (other == &car_ || !other->alive()) {
            continue;
        }
        const Vec3 to_them = other->position() - at;
        double cost = to_them.length() * random_.between(0.7, 1.4);
        cost -= std::fabs(to_them.normalized().dot(other->transform().rotation.right())) * 6.0;
        cost -= other == before ? 5.0 : 0.0;
        if (cost < best) {
            best = cost;
            target_ = other;
        }
    }
    if (target_ != nullptr) {
        const Vec3 local = car_.transform().to_local(target_->position());
        backwards_ = local.z > 0.0 && std::fabs(std::atan2(local.x, local.z)) < kReverseCone && local.length() < kReverseReach;
    }
}

void DerbyBot::on_impact(const Impact& impact) {
    if (impact.impulse > kGoodHit && clear_left_ <= 0.0) {
        start_clearing();
    }
}

}  // namespace dh::game
