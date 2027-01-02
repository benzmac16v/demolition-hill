// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/audio/engine_synth.hpp"

#include <algorithm>
#include <cmath>

namespace dh {

namespace {

constexpr double kTau = 6.28318530717958647692;
// Speed of sound in the gas, which cools on its way out, m/s.
constexpr double kHeaderSound = 590.0;
constexpr double kPipeSound = 520.0;
constexpr double kTailSound = 460.0;

// Crank degrees after a cylinder fires, over the 720 of a full cycle.
constexpr int kCycleDegrees = 720;
constexpr int kExhaustOpens = 135;
constexpr double kExhaustSpan = 245.0;
constexpr double kIntakeOpens = 345.0;
constexpr double kIntakeSpan = 245.0;
constexpr double kCompressionRatio = 8.5;

// Flow through the valve: how much, how fast the cylinder empties, and the
// header's resistance to it.
constexpr double kValveFlow = 1.35;
constexpr double kBlowdown = 1500.0;
constexpr double kHeaderImpedance = 0.42;
constexpr double kCollectorArea = 1.9;  // relative to one header
// How early a one-atmosphere wave arrives, as a share of the pipe.
constexpr double kHeaderSteepening = 0.16;
constexpr double kPipeSteepening = 0.10;

// The far tailpipe of a V8, on the other side of the car.
constexpr double kFarSide = 0.5;
constexpr double kFarSideSeconds = 0.0016;

constexpr double kJet = 0.12;
constexpr double kBlock = 0.045;
// A diesel's knock against a petrol engine's, and how much more at idle.
constexpr double kDieselKnock = 3.0;
constexpr double kDieselIdleKnock = 4.0;
// Real engines get some 25 dB louder from idle to a full-throttle pull. The
// slow leveller halves that, so idle can be heard and redline doesn't deafen.
constexpr double kLevelReference = 0.004;
constexpr double kOutputGain = 3.0;
constexpr int kLevelInterval = 32;

// Which bank fires, in firing order (GM: 1-8-4-3-6-5-7-2, odd on the left):
// each bank gets its pulses 90, 180, 270 and 180 degrees apart.
constexpr std::array<int, 8> kV8Banks = {0, 1, 1, 0, 1, 0, 0, 1};

struct CycleTables {
    std::array<double, kCycleDegrees + 1> volume{};   // share of the largest
    std::array<double, kCycleDegrees + 1> growth{};   // of volume, per radian
    std::array<double, kCycleDegrees + 1> exhaust{};  // valve lift 0..1
    std::array<double, kCycleDegrees + 1> intake{};

    CycleTables() {
        const double clearance = 1.0 / (kCompressionRatio - 1.0);
        for (std::size_t d = 0; d < volume.size(); ++d) {
            const double degrees = static_cast<double>(d);
            const double angle = degrees * kTau / 360.0;
            volume[d] = (clearance + 0.5 * (1.0 - std::cos(angle))) / (clearance + 1.0);
            growth[d] = 0.5 * std::sin(angle) / (clearance + 1.0);
            exhaust[d] = lift((degrees - kExhaustOpens) / kExhaustSpan);
            intake[d] = lift((degrees - kIntakeOpens) / kIntakeSpan);
        }
    }
    static double lift(double share) { return share > 0.0 && share < 1.0 ? std::sin(0.5 * kTau * share) : 0.0; }
};

const CycleTables& tables() {
    static const CycleTables shared;
    return shared;
}

double glide(double seconds, double rate) { return 1.0 - std::exp(-1.0 / (seconds * rate)); }
double decay(double seconds, double rate) { return std::exp(-1.0 / (seconds * rate)); }

}  // namespace

void EngineSynth::Pipe::init(double delay_samples) {
    delay_ = std::max(2.0, delay_samples);
    buffer_.assign(static_cast<std::size_t>(delay_) + 4, 0.0f);
    write_ = 0;
}

double EngineSynth::Pipe::at(double delay) const {
    const int size = static_cast<int>(buffer_.size());
    double position = static_cast<double>(write_) - delay;
    if (position < 0.0) {
        position += size;
    }
    const int i = std::min(static_cast<int>(position), size - 1);
    const double share = position - i;
    const double a = buffer_[static_cast<std::size_t>(i)];
    const double b = buffer_[static_cast<std::size_t>(i + 1 == size ? 0 : i + 1)];
    return a + (b - a) * share;
}

double EngineSynth::Pipe::read_steepened(double amount) const {
    const double pressure = at(delay_);
    const double early = amount * pressure * delay_;
    if (std::fabs(early) < 0.02) {
        return pressure;  // too weak to matter, and most of the time it is
    }
    return at(std::clamp(delay_ - early, 1.5, delay_ + 1.9));
}

void EngineSynth::Pipe::write(double pressure) {
    buffer_[static_cast<std::size_t>(write_)] = static_cast<float>(pressure);
    if (++write_ == static_cast<int>(buffer_.size())) {
        write_ = 0;
    }
}

void EngineSynth::OnePole::init(double hz, double rate) { k = 1.0 - std::exp(-kTau * hz / rate); }

// RBJ audio-EQ-cookbook band-pass.
void EngineSynth::Resonator::init(double hz, double q, double rate) {
    const double w = kTau * std::min(hz, rate * 0.45) / rate;
    const double alpha = std::sin(w) / (2.0 * q);
    const double a0 = 1.0 + alpha;
    b0 = alpha / a0;
    a1 = -2.0 * std::cos(w) / a0;
    a2 = (1.0 - alpha) / a0;
}

double EngineSynth::Resonator::process(double x) {
    const double y = b0 * x + z1;
    z1 = -a1 * y + z2;
    z2 = -b0 * x - a2 * y;
    return y;
}

EngineSynth::EngineSynth(const EngineVoice& voice, double sample_rate)
    : voice_(voice), output_rate_(sample_rate > 1000.0 ? sample_rate : 44100.0), rate_(output_rate_ * 0.5) {
    rng_ = 0x9E3779B97F4A7C15ULL ^ (static_cast<std::uint64_t>(voice.seed) * 0xBF58476D1CE4E5B9ULL);
    if (rng_ == 0) {
        rng_ = 1;
    }
    if (voice_.cylinders < 4 || voice_.cylinders > 6) {
        voice_.cylinders = 8;
    }
    voice_.muffler_ratio = std::max(1.0, voice_.muffler_ratio);
    voice_.diesel = std::clamp(voice_.diesel, 0.0, 1.0);
    bank_count_ = voice_.cylinders == 8 ? 2 : 1;
    cylinders_.resize(static_cast<std::size_t>(voice_.cylinders));
    for (std::size_t i = 0; i < cylinders_.size(); ++i) {
        Cylinder& c = cylinders_[i];
        c.phase = static_cast<double>(i) / voice_.cylinders;
        c.bank = voice_.cylinders == 8 ? kV8Banks[i] : 0;
        c.gain = std::clamp(1.0 + (0.03 + 0.10 * voice_.lope) * gauss(), 0.6, 1.35);
        // Header pipes are never all the same length.
        const double seconds = std::max(0.1, voice_.header_length_m) * (1.0 + 0.13 * noise()) / kHeaderSound;
        c.down.init(seconds * rate_);
        c.up.init(seconds * rate_);
        c.loss.init(6000.0, rate_);
    }
    for (std::size_t i = 0; i < bank_count_; ++i) {
        Bank& b = banks_[i];
        const double side = i == 0 ? 0.96 : 1.04;
        const double pipe = std::max(0.1, voice_.pipe_length_m) * side / kPipeSound * rate_;
        const double chamber = std::max(0.05, voice_.muffler_length_m) / kTailSound * rate_;
        const double tail = std::max(0.1, voice_.tail_length_m) * side / kTailSound * rate_;
        b.pipe_down.init(pipe);
        b.pipe_up.init(pipe);
        b.muffler_down.init(chamber);
        b.muffler_up.init(chamber);
        b.tail_down.init(tail);
        b.tail_up.init(tail);
        b.air.init(kFarSideSeconds * rate_);
        b.wall.init(5000.0, rate_);
        b.tail_wall.init(5000.0, rate_);
        b.packing_a.init(voice_.muffler_hz, rate_);
        b.packing_b.init(voice_.muffler_hz * 1.5, rate_);
        b.open_end.init(2600.0, rate_);
    }
    jet_.init(3500.0, rate_);
    air_noise_.init(5000.0, rate_);
    dc_a_.init(24.0, rate_);
    dc_b_.init(24.0, rate_);
    top_.init(9000.0, rate_);
    plenum_.init(95.0, 1.1, rate_);
    runner_.init(330.0, 1.3, rate_);
    block_[0].init(410.0, 3.0, rate_);
    block_[1].init(1150.0, 4.0, rate_);
    block_[2].init(2700.0, 3.0, rate_);
    k_rpm_ = glide(0.035, rate_);
    k_stop_ = glide(0.45, rate_);
    k_throttle_ = glide(0.05, rate_);
    k_level_ = glide(0.18, rate_ / kLevelInterval);
    knock_decay_ = decay(0.0001, rate_);
    tick_decay_ = decay(0.0003, rate_);
    pop_decay_ = decay(0.0025, rate_);
    tables();  // built now, not on the audio thread
}

double EngineSynth::noise() {
    // xorshift64*
    rng_ ^= rng_ >> 12;
    rng_ ^= rng_ << 25;
    rng_ ^= rng_ >> 27;
    const std::uint64_t r = rng_ * 0x2545F4914F6CDD1DULL;
    return static_cast<double>(r >> 11) * (2.0 / 9007199254740992.0) - 1.0;
}

double EngineSynth::gauss() { return (noise() + noise() + noise()) * 0.577; }

// Decides how much a cylinder burns this time round.
void EngineSynth::fire(Cylinder& c, std::size_t index, double idle) {
    const double closed = 0.10 + 0.17 * idle;  // what gets past a shut throttle
    double charge = closed + (1.0 - closed) * std::pow(throttle_, 0.8);
    const double unevenness = 0.035 + (0.07 + 0.16 * voice_.lope) * idle + 0.2 * roughness_;
    charge *= c.gain * std::max(0.1, 1.0 + unevenness * gauss());
    const double misfire = 0.001 + 0.02 * voice_.lope * idle + 0.10 * roughness_ * roughness_;
    // A battered engine loses up to three cylinders for good: a steady limp.
    const bool dead = index < 3 && roughness_ > 0.45 + 0.18 * static_cast<double>(index);
    if (dead || noise() * 0.5 + 0.5 < misfire || target_rpm_ < 100.0) {
        charge *= 0.12;
    }
    c.charge = charge;
    const double spark = (0.25 + 0.75 * charge) * (0.35 + 1.6 * voice_.clatter);
    // Fuel sprayed into hot air goes off all at once, and hardest when the
    // engine is cool and idling: the knock hardly follows the pedal.
    const double spray = (kDieselKnock + kDieselIdleKnock * idle) * (0.8 + 0.2 * charge) * (1.0 + 0.25 * gauss());
    knock_ += spark + (spray - spark) * voice_.diesel;
    const bool overrun = throttle_ < 0.05 && rpm_ > voice_.idle_rpm * 2.2;
    if (overrun && noise() * 0.5 + 0.5 < 0.006 * (0.3 + 4.0 * voice_.leak)) {
        banks_[static_cast<std::size_t>(c.bank)].pop = 1.0;
    }
}

// Flow out of a cylinder into its header.
double EngineSynth::exhaust_valve(Cylinder& c, int degree, double degrees_per_second, double arriving_back) {
    const CycleTables& t = tables();
    const auto d = static_cast<std::size_t>(degree);
    if (!c.opened && degree >= kExhaustOpens) {
        c.opened = true;
        // Nothing throttles a diesel's air, so it never sucks back.
        c.pressure = c.charge * 5.2 - 0.85 * (1.0 - 0.9 * voice_.diesel);
    }
    const double lift = t.exhaust[d];
    if (lift <= 0.0) {
        return 0.0;
    }
    // Orifice flow, solved together with the pressure it raises in the pipe.
    const double drop = c.pressure - 2.0 * arriving_back;
    const double conductance = kValveFlow * lift / std::sqrt(std::fabs(drop) + 0.12);
    const double flow = drop * conductance / (1.0 + kHeaderImpedance * conductance);
    const double dt = 1.0 / rate_;
    c.pressure -= kBlowdown * flow / t.volume[d] * dt;
    c.pressure -= 1.3 * (c.pressure + 1.0) * t.growth[d] / t.volume[d] * degrees_per_second * kTau / 360.0 * dt;
    c.pressure = std::clamp(c.pressure, -0.95, 8.0);
    return flow * (1.0 + (c.charge > 0.3 ? 0.22 : 0.10) * noise());
}

// From the collector to the open air: returns what the tailpipe radiates.
double EngineSynth::exhaust(Bank& b, std::size_t bank_index) {
    const int bank = static_cast<int>(bank_index);
    const double count = static_cast<double>(cylinders_.size() / bank_count_);
    // Collector: headers and pipe share one pressure.
    double arriving = 0.0;
    for (const Cylinder& c : cylinders_) {
        if (c.bank == bank) {
            arriving += c.arriving;
        }
    }
    const double back = b.pipe_up.read();
    const double joint = 2.0 * (arriving + kCollectorArea * back) / (count + kCollectorArea);
    for (Cylinder& c : cylinders_) {
        if (c.bank == bank) {
            c.up.write(joint - c.arriving);
        }
    }
    double pop = 0.0;
    if (b.pop > 1e-3) {
        pop = 0.45 * b.pop * (0.6 + 0.4 * noise());
        b.pop *= pop_decay_;
    }
    b.pipe_down.write((joint - back) * 0.985 + pop);

    // Into the wider muffler and out again; each step in area reflects.
    const double step_in = (1.0 - voice_.muffler_ratio) / (1.0 + voice_.muffler_ratio);
    const double at_muffler = b.wall.process(b.pipe_down.read_steepened(kPipeSteepening));
    const double muffler_back = b.muffler_up.read();
    const double inlet = at_muffler * (1.0 + step_in) + muffler_back * (1.0 - step_in);
    b.pipe_up.write((inlet - at_muffler) * 0.96);
    b.muffler_down.write(inlet - muffler_back);
    const double through = b.packing_b.process(b.packing_a.process(b.muffler_down.read()));
    const double tail_back = b.tail_up.read();
    const double outlet = through * (1.0 - step_in) + tail_back * (1.0 + step_in);
    b.muffler_up.write((outlet - through) * 0.9);
    b.tail_down.write(outlet - tail_back);

    // The open end sends most of the wave back upside down.
    const double at_end = b.tail_wall.process(b.tail_down.read());
    const double reflected = -0.93 * b.open_end.process(at_end);
    b.tail_up.write(reflected);
    const double flow = at_end - reflected;
    const double radiated = (flow - b.last_flow) * rate_ / 2600.0;
    b.last_flow = flow;
    const double jet = jet_.process(noise()) * std::min(1.5, flow * flow + 0.25 * std::fabs(flow)) * kJet;
    const double leak = (voice_.leak + 0.4 * roughness_) * at_muffler * 0.5;
    const double sound = 0.5 * radiated + 0.4 * flow + jet + leak;
    b.air.write(sound);
    return bank_index == 0 ? sound : kFarSide * b.air.read();
}

double EngineSynth::step() {
    const CycleTables& t = tables();
    const double dt = 1.0 / rate_;
    const bool stopping = target_rpm_ < 100.0;
    rpm_ += (std::clamp(target_rpm_, 0.0, voice_.redline_rpm * 1.15) - rpm_) * (stopping ? k_stop_ : k_rpm_);
    throttle_ += (std::clamp(target_throttle_, 0.0, 1.0) - throttle_) * k_throttle_;
    const bool turning = rpm_ > 100.0;
    const double idle = std::clamp(1.0 - (rpm_ - voice_.idle_rpm) / 1300.0, 0.0, 1.0);
    if (turning) {
        // A big cam can't hold a steady idle: the revs hunt up and down.
        lope_phase_ += 1.7 * dt;
        lope_phase_ -= std::floor(lope_phase_);
        cycle_ += rpm_ * (1.0 + 0.12 * voice_.lope * idle * std::sin(kTau * lope_phase_)) / 120.0 * dt;
        cycle_ -= std::floor(cycle_);
    }

    double suction = 0.0;
    for (std::size_t i = 0; i < cylinders_.size(); ++i) {
        Cylinder& c = cylinders_[i];
        double phase = cycle_ - c.phase;
        if (phase < 0.0) {
            phase += 1.0;
        }
        const int degree = std::min(static_cast<int>(phase * kCycleDegrees), kCycleDegrees);
        double flow = 0.0;
        const double back = c.up.read();
        if (turning) {
            if (degree >= 90) {
                c.fired = false;
            } else if (!c.fired) {
                c.fired = true;
                c.opened = false;
                fire(c, i, idle);
                // Valves closing elsewhere in the cycle land about here too.
                tick_ = std::max(tick_, 0.4 + 0.6 * std::fabs(noise()));
            }
            flow = exhaust_valve(c, degree, rpm_ * 6.0, back);
            suction += t.intake[static_cast<std::size_t>(degree)] * (0.25 + 0.75 * c.charge);
        }
        c.down.write(c.loss.process(back) * 0.97 + kHeaderImpedance * flow);
        c.arriving = c.down.read_steepened(kHeaderSteepening);
    }

    double y = 0.0;
    for (std::size_t i = 0; i < bank_count_; ++i) {
        y += exhaust(banks_[i], i);
    }

    // Induction: the gulps, coloured by plenum and runners, and their hiss.
    const double hiss = air_noise_.process(noise());
    const double rev_share = rpm_ / voice_.redline_rpm;
    const double open = throttle_ + (1.0 - throttle_) * voice_.diesel;
    const double gulp = suction * (0.15 + 0.85 * open) * rev_share;
    y += voice_.intake * (0.7 * plenum_.process(gulp) + 0.6 * runner_.process(gulp * (0.6 + 0.8 * hiss)) +
                          0.04 * hiss * gulp * throttle_);

    // Combustion and valve gear ring the block.
    const double strike = knock_ * (0.5 + 0.5 * hiss) + tick_ * hiss * (0.25 + voice_.clatter);
    y += kBlock * (0.6 * block_[0].process(strike) + 0.55 * block_[1].process(strike) +
                   0.6 * block_[2].process(strike + tick_ * hiss));
    knock_ *= knock_decay_;
    tick_ *= tick_decay_;

    y -= dc_a_.process(y);
    y -= dc_b_.process(y);
    y = top_.process(y);

    if (--level_countdown_ <= 0) {
        level_countdown_ = kLevelInterval;
        const double wanted = std::pow((level_ + 3e-7) / kLevelReference, -0.25);
        gain_ += (wanted - gain_) * k_level_;
    }
    level_ += (y * y - level_) * k_level_ / kLevelInterval;
    // Without an engine turning there is nothing to level but filter tails.
    y *= gain_ * kOutputGain * std::clamp((rpm_ - 100.0) / 150.0, 0.0, 1.0);

    whine_ += (target_whine_ - whine_) * k_throttle_;
    if (whine_ > 1e-4) {
        whine_hz_ += (target_whine_hz_ - whine_hz_) * k_rpm_;
        whine_phase_ += whine_hz_ * dt;
        whine_phase_ -= std::floor(whine_phase_);
        const double tooth = kTau * whine_phase_;
        y += 0.06 * whine_ * (std::sin(tooth) + 0.45 * std::sin(2.0 * tooth + 0.7) + 0.2 * std::sin(3.0 * tooth));
    }
    return std::tanh(y);
}

void EngineSynth::render(float* out, int frames) {
    for (int i = 0; i < frames; ++i) {
        if (!half_) {
            last_ = now_;
            now_ = step();
            out[i] = static_cast<float>(0.5 * (last_ + now_));
        } else {
            out[i] = static_cast<float>(now_);
        }
        half_ = !half_;
    }
}

}  // namespace dh
