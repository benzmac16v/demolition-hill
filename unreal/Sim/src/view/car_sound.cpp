// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/view/car_sound.hpp"

#include <vector>

#include "dhsim/random.hpp"

namespace dh::game {
namespace {

constexpr double kKnock = 1200.0;    // N*s where a hit starts to sound like a knock,
constexpr double kCrash = 3500.0;    // a crash
constexpr double kWreck = 9000.0;    // and a wreck
constexpr double kBiggest = 22000.0;  // beyond this it can't sound any bigger
constexpr double kRubMs = 300.0;

struct Range {
    double low, high;
};
struct Setup {
    int cylinders;
    Range muffler, rasp, pipe, bright, body, lope, clatter, gearing;
};

constexpr Setup kStockV8{8, {700, 900}, {0.1, 0.2}, {2.7, 3.1}, {4000, 5000}, {110, 135}, {0.1, 0.25}, {0.1, 0.3}, {0.9, 1.0}};
constexpr Setup kOpenHeaderV8{8, {2000, 2500}, {0.55, 0.75}, {1.5, 1.9}, {7000, 8000}, {85, 105}, {0.6, 0.9}, {0.1, 0.3}, {0.95, 1.08}};
constexpr Setup kCammedV8{8, {1250, 1550}, {0.4, 0.6}, {2.1, 2.5}, {6000, 7000}, {140, 165}, {0.85, 1.0}, {0.1, 0.3}, {0.82, 0.9}};
constexpr Setup kGlasspackV8{8, {1000, 1200}, {0.25, 0.45}, {3.4, 3.8}, {5000, 6000}, {220, 265}, {0.25, 0.45}, {0.05, 0.15}, {1.05, 1.15}};
constexpr Setup kStraightSix{6, {900, 1100}, {0.15, 0.35}, {3.0, 3.4}, {4500, 5500}, {185, 215}, {0.0, 0.2}, {0.25, 0.45}, {1.02, 1.15}};
constexpr Setup kHoledSix{6, {1800, 2200}, {0.5, 0.7}, {2.0, 2.4}, {6500, 7500}, {290, 330}, {0.3, 0.5}, {0.3, 0.5}, {0.88, 1.0}};
constexpr Setup kBuzzyFour{4, {1600, 2000}, {0.5, 0.7}, {1.4, 1.7}, {7500, 8500}, {310, 350}, {0.05, 0.25}, {0.2, 0.4}, {1.18, 1.32}};
constexpr Setup kWornFour{4, {900, 1100}, {0.2, 0.4}, {1.9, 2.3}, {5000, 6000}, {240, 280}, {0.4, 0.6}, {0.7, 0.9}, {1.0, 1.12}};

std::vector<const Setup*> setups_for(int style) {
    switch (style) {
        case 3:  // hatch
            return {&kBuzzyFour, &kWornFour};
        case 4:  // van
            return {&kStraightSix, &kWornFour, &kStockV8};
        case 5:  // muscle
            return {&kOpenHeaderV8, &kCammedV8};
        default:
            return {&kStockV8, &kGlasspackV8, &kHoledSix, &kStraightSix, &kCammedV8};
    }
}

}  // namespace

EngineSound engine_for_style(int style, std::uint64_t seed) {
    Random random(seed);
    const auto pick = [&](const Range& r) { return random.between(r.low, r.high); };
    EngineSound out;
    out.voice.seed = random.next() & 0x7FFFFFFFU;
    const std::vector<const Setup*> choices = setups_for(style);
    const Setup& setup = *choices[static_cast<std::size_t>(random.between_int(0, static_cast<int>(choices.size()) - 1))];
    out.voice.cylinders = setup.cylinders;
    out.voice.muffler_hz = pick(setup.muffler);
    out.voice.rasp = pick(setup.rasp);
    out.voice.pipe_length_m = pick(setup.pipe);
    out.voice.bank_offset_ms = random.between(0.6, 1.5);
    out.voice.brightness_hz = pick(setup.bright);
    out.voice.body_hz = pick(setup.body);
    out.voice.lope = pick(setup.lope);
    out.voice.clatter = pick(setup.clatter);
    out.gearing = pick(setup.gearing);
    out.voice.redline_rpm = 5000.0 * std::max(out.gearing, 1.0);
    return out;
}

// A big, slow-turning diesel-ish V8: deep, muffled, knocking.
EngineSound truck_engine() {
    EngineSound out;
    out.voice.cylinders = 8;
    out.voice.muffler_hz = 620.0;
    out.voice.rasp = 0.1;
    out.voice.pipe_length_m = 3.4;
    out.voice.brightness_hz = 4200.0;
    out.voice.body_hz = 85.0;
    out.voice.lope = 0.2;
    out.voice.clatter = 1.0;
    out.gearing = 0.8;
    return out;
}

TyreSound tyre_sound(const Vehicle& car) {
    const double speed = car.velocity().length();
    double soft = 0.0;
    double hard = 0.0;
    double asphalt = 0.0;
    double skid = 0.0;
    double spin = 0.0;
    const bool copy = car.world().is_kinematic(car.body());
    for (std::size_t i = 0; i < car.wheels().size(); ++i) {
        if (!car.wheels()[i].in_contact) {
            continue;
        }
        const auto surface = static_cast<dh::vehicle::Surface>(car.wheels()[i].surface);
        const bool paved = surface == dh::vehicle::Surface::Asphalt;
        const bool deck = surface == dh::vehicle::Surface::Concrete || surface == dh::vehicle::Surface::Steel ||
                          surface == dh::vehicle::Surface::Wood;
        (paved || deck ? hard : soft) += 0.25;
        asphalt += paved ? 0.25 : 0.0;
        if (!copy) {
            const dh::vehicle::WheelOutput& wheel = car.sim().wheels()[i];
            spin = std::max(spin, std::fabs(wheel.slip_ratio));
            // Slip angle is meaningless at a crawl.
            skid = std::max(skid, std::fabs(wheel.slip_angle) * 2.2 * std::clamp(speed / 5.0, 0.0, 1.0));
        }
    }
    if (copy) {
        // A network copy's tyres aren't simulated, but sideways is a slide.
        skid = std::fabs(car.transform().rotation.right().dot(car.velocity())) / 6.0;
    }
    const double slide = std::clamp(std::max(skid, spin * 0.8) - 0.15, 0.0, 1.0);
    const double rolling = std::clamp(speed / 20.0, 0.0, 1.0);
    TyreSound out;
    out.roll = (soft + asphalt * 0.45) * rolling;
    out.roll_pitch = 0.75 + 0.5 * rolling;
    out.slide = soft * slide;
    out.slide_pitch = 0.8 + 0.4 * rolling;
    out.gravel = soft * std::clamp(spin * 0.8 + slide * rolling - 0.2, 0.0, 1.0);
    out.squeal = hard * slide;
    out.deck = (hard - asphalt) * std::clamp(speed / 8.0, 0.0, 1.0);
    return out;
}

CrashSound crash_sound(double impulse) {
    return impulse >= kWreck   ? CrashSound::Heavy
           : impulse >= kCrash ? CrashSound::Medium
           : impulse >= kKnock ? CrashSound::Light
                               : CrashSound::None;
}

double crash_volume_db(double impulse) {
    return std::clamp(19.0 * std::log10(std::max(impulse, 1.0) / kWreck) + 6.0, -14.0, 13.5);
}

double crash_pitch(double impulse) {
    return mix(1.2, 0.8, std::clamp(std::log(std::max(impulse, 1.0) / kKnock) / std::log(kBiggest / kKnock), 0.0, 1.0));
}

bool ContactListener::is_new_hit(double impulse, double now_ms) {
    const bool same = now_ms - last_ms_ < kRubMs && impulse < last_impulse_ * 1.3;
    last_ms_ = now_ms;
    last_impulse_ = same ? std::max(impulse, last_impulse_ * 0.7) : impulse;
    return !same;
}

}  // namespace dh::game
