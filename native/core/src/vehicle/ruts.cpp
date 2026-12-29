// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/vehicle/ruts.hpp"

#include <algorithm>
#include <cmath>
#include <utility>

namespace dh::vehicle {
namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kGravity = 9.81;
constexpr double kQuarter = 4600.0;  // N, about a quarter of a car
// The same load again goes less far in each time: after n of them it's as deep
// as the first one times n^(1/3). Published fits for soft soil have the root
// between 2 and 3, for firm soil 3 and up. Bekker's plate goes in with the
// load, a round wheel with its power of 2/3.
constexpr double kByLoad = 2.0 / 3.0;
constexpr double kMostLoad = 3.0;     // quarters: what lands on its wheels isn't digging a well
constexpr double kDigs = 1.2;         // times deeper than rolling, sliding or spinning
constexpr double kHeaps = 0.5;        // of what's pushed out goes up beside the tire; the rest is packed
constexpr double kHeapMost = 0.4;     // of the deepest a rut gets there
constexpr double kHeapWide = 0.16;    // m
constexpr double kCrumbles = 1.2;     // how fast a heap goes flat under a tire, per pass
constexpr double kTireWidth = 0.24;   // m
constexpr double kHalfTire = kTireWidth * 0.5;
constexpr double kSteepest = 0.45;    // rise over run that earth stands at next to a tire
// A wheel and its share of the axle on the tire's spring, 200 N per mm: that
// bounces ten times a second, and the dampers take 0.4 of what would stop it dead.
constexpr double kWheelMass = 48.0;  // kg
constexpr double kHops = 2.0 * kPi * 10.0, kHopDamping = 0.4;
constexpr int kHopSteps = 4;          // to a tick
constexpr double kMostPress = 2.0;    // times its load
constexpr double kPacked = 0.05, kPolished = 0.03, kCrumbs = 0.03;  // m deep or high that's all the way
constexpr double kPacksTo = 0.6, kPolishesTo = 0.25, kCrumblesTo = 0.6;
// The table's rolling resistance is that of fresh ground, sinking in and all.
// What the sinking costs goes with the root of how far (Bekker); this much is
// left on ground that no longer gives.
constexpr double kFirmDrag = 0.5;
// Mud, worked through by wheels, is slicker, and doesn't get easier to roll through.
constexpr double kChurned = 0.08;     // m deep that's all the way
constexpr double kChurnCosts = 0.15;  // of its grip
constexpr double kMudStands = 0.2;    // rise over run that wet mud stays at
constexpr double kSlides = 45.0;      // s until what's steeper than that has gone down by 2/3
constexpr double kSettleEvery = 2.0;  // s between two looks at the same row
// Rain in a rut is pushed away: half its density times speed squared, times what
// the tire shows of itself to it, times this (NASA's and the FAA's for one wheel
// in standing water).
constexpr double kWaterDrag = 0.75, kWaterWeighs = 1000.0;
constexpr double kFills = 0.3;        // of a rut's depth, in rain
constexpr double kClearOfCrossing = 5.0;  // m past the other stretch's edge until ruts are at their full depth
constexpr double kEarlier = 0.35;     // of the deepest, from the events before
constexpr int kWorthTelling = 2;      // steps
// Laid along the lap, cells shrink to nothing where a turn's inside edge is
// nearly a point. A place as small as an arena is mapped from above instead.
constexpr double kTightest = 3.0;          // m, inside radius
constexpr double kSmallEnough = 6000.0;    // m^2

double mix(double a, double b, double t) { return a + (b - a) * t; }

double smooth(double from, double to, double x) {
    const double t = std::clamp((x - from) / (to - from), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

double hashed(int x, int y) {
    std::uint32_t h = static_cast<std::uint32_t>(x) * 374761393u + static_cast<std::uint32_t>(y) * 668265263u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return (h ^ (h >> 16)) / 4294967295.0;
}

// 0..1, `turns`: how many of its steps along go once round.
double noise(double x, double y, int turns) {
    const int x0 = static_cast<int>(std::floor(x)), y0 = static_cast<int>(std::floor(y));
    const double u = smooth(0.0, 1.0, x - x0), v = smooth(0.0, 1.0, y - y0);
    const auto at = [&](int dx, int dy) { return hashed(x0 + dx, ((y0 + dy) % turns + turns) % turns); };
    return mix(mix(at(0, 0), at(1, 0), u), mix(at(0, 1), at(1, 1), u), v);
}

}  // namespace

Give give_of(Surface surface) {
    switch (surface) {
        case Surface::PackedDirt: return {0.004, 0.045};
        case Surface::LooseDirt: return {0.015, 0.10};
        case Surface::Mud: return {0.028, 0.12};
        case Surface::Grass: return {0.006, 0.06};
        case Surface::PackedSnow: return {0.004, 0.04};
        case Surface::LooseSnow: return {0.045, 0.13};
        case Surface::Ice: return {0.0002, 0.004};
        default: return {};
    }
}

void Ruts::lay_out(const GroundMap& ground) {
    const double half = path_.half_width(), lap = path_.lap();
    double tightest = 1e9;
    track::Point low{1e9, 1e9}, high{-1e9, -1e9};
    for (double d = 0.0; d < lap; d += 0.5) {
        const double bend = std::fabs(path_.curvature(d));
        tightest = bend > 1e-9 ? std::min(tightest, 1.0 / bend - half) : tightest;
        for (const double side : {-half, half}) {
            const track::Point p = path_.point(d, side);
            low = {std::min(low.x, p.x), std::min(low.z, p.z)};
            high = {std::max(high.x, p.x), std::max(high.z, p.z)};
        }
    }
    from_above_ = tightest < kTightest && (high.x - low.x) * (high.z - low.z) < kSmallEnough;
    snowy_ = ground.kind.line == Surface::PackedSnow;
    corner_ = from_above_ ? low : track::Point{};
    wide_ = from_above_ ? high.x - low.x : 2.0 * half;
    long_ = from_above_ ? high.z - low.z : lap;
    columns_ = static_cast<int>(std::ceil(wide_ / (from_above_ ? kArenaCell : kAcross)));
    // Whole pieces of them.
    rows_ = static_cast<int>(std::ceil(long_ / (from_above_ ? kArenaCell : kAlong) / kRowsAPiece)) * kRowsAPiece;
    cell_across_ = wide_ / columns_;
    cell_along_ = long_ / rows_;
}

Ruts::Ruts(const GroundMap& ground, bool raining) : path_(ground.path), raining_(raining) {
    const Give firm = give_of(ground.kind.line), loose = give_of(ground.kind.edge), slick = give_of(ground.kind.patch);
    if (firm.most <= 0.0) {
        return;
    }
    lay_out(ground);
    const std::size_t cells = static_cast<std::size_t>(columns_) * static_cast<std::size_t>(rows_);
    depth_.assign(cells, 0.0f);
    first_ = most_ = loose_ = wet_ = depth_;
    known_.assign(cells, 0);
    stale_.assign(static_cast<std::size_t>(rows_ / kRowsAPiece), 0);
    changed_ = true;

    const double half = path_.half_width();
    const int bends = std::max(static_cast<int>(long_ / 45.0), 1);
    for (int row = 0; row < rows_; ++row) {
        const double along = (row + 0.5) * cell_along_;
        for (int column = 0; column < columns_; ++column) {
            const double lateral = (column + 0.5) * cell_across_ - wide_ * 0.5;
            track::Spot here{along, lateral};
            double open = 1.0;
            if (from_above_) {
                here = path_.locate(corner_.x + wide_ * 0.5 + lateral, corner_.z + along);
                if (std::fabs(here.lateral) > half) {
                    continue;
                }
            } else {
                // Two pieces of the lap share the ground at a crossing: flat.
                const track::Point p = path_.point(along, lateral);
                track::Spot other;
                open = smooth(half, half + kClearOfCrossing, path_.other_stretch(p.x, p.z, along, other));
            }
            const double looseness = ground.looseness(here.lateral);
            const double wet = ground.dampness(here.along, here.lateral);
            const auto blend = [&](double Give::*of) {
                return open * mix(mix(firm.*of, loose.*of, looseness), slick.*of, wet);
            };
            const std::size_t i = index(row, column);
            first_[i] = static_cast<float>(blend(&Give::first));
            most_[i] = static_cast<float>(blend(&Give::most));
            loose_[i] = static_cast<float>(looseness * (1.0 - wet));
            wet_[i] = static_cast<float>(snowy_ ? 0.0 : open * wet);
            const double way = along / long_ * bends;
            const double worn = from_above_ ? noise(lateral / 2.2 + 300.0, along / 2.2, 1 << 20)
                                            : noise(lateral / 0.7 + 300.0 + 2.0 * noise(7.5, way, bends), way, bends);
            depth_[i] = static_cast<float>(most_[i] * kEarlier * smooth(0.35, 0.85, worn));
            known_[i] = static_cast<std::int8_t>(told(row, column));
        }
    }
    built_ = known_;
}

Ruts::Place Ruts::place(double x, double z) const {
    if (from_above_) {
        return {{z - corner_.z, x - corner_.x - wide_ * 0.5}, {1.0, 0.0}, {0.0, 1.0}};
    }
    const track::Spot at = path_.locate(x, z);
    const track::Point on = path_.direction(at.along);
    return {at, {-on.z, on.x}, on};
}

double Ruts::at(double row, double column) const {
    const int r = static_cast<int>(std::floor(row)), c = static_cast<int>(std::floor(column));
    const double v = row - r, u = column - c;
    const int c0 = std::clamp(c, 0, columns_ - 1), c1 = std::clamp(c + 1, 0, columns_ - 1);
    const int r0 = wrapped(r), r1 = wrapped(r + 1);
    return mix(mix(depth(r0, c0), depth(r0, c1), u), mix(depth(r1, c0), depth(r1, c1), u), v);
}

RutSample Ruts::under(const track::Spot& where) const {
    RutSample out;
    if (!any() || !(std::fabs(where.lateral) <= wide_ * 0.5) || !std::isfinite(where.along)) {
        return out;
    }
    const double column = (where.lateral + wide_ * 0.5) / cell_across_ - 0.5, row = where.along / cell_along_ - 0.5;
    // Across the tread, and the same a bit to each side and ahead for the slope.
    const double side = kHalfTire / cell_across_, on = kHalfTire / cell_along_;
    const double left = at(row, column - side), middle = at(row, column), right = at(row, column + side);
    out.depth = 0.25 * left + 0.5 * middle + 0.25 * right;
    out.outward = std::clamp((left - right) / (2.0 * kHalfTire), -kSteepest, kSteepest);
    out.ahead = std::clamp((at(row - on, column) - at(row + on, column)) / (2.0 * kHalfTire), -kSteepest, kSteepest);
    const std::size_t i = index(wrapped(static_cast<int>(std::lround(row))),
                                std::clamp(static_cast<int>(std::lround(column)), 0, columns_ - 1));
    const double first = first_[i], most = most_[i], deep = std::max(out.depth, 0.0);
    const double sinks = deep >= most ? 0.0 : std::min(std::cbrt(deep * deep * deep + first * first * first), most) - deep;
    out.fresh = first > 0.0 ? std::clamp(sinks / first, 0.0, 1.0) : 1.0;
    out.packs = kPacksTo * loose_[i] * std::clamp(deep / kPacked, 0.0, 1.0);
    out.polish = snowy_ ? kPolishesTo * (1.0 - loose_[i]) * std::clamp(deep / kPolished, 0.0, 1.0) : 0.0;
    out.crumbs = kCrumblesTo * std::clamp(-out.depth / kCrumbs, 0.0, 1.0);
    out.wet = wet_[i];
    out.churned = out.wet * std::clamp(deep / kChurned, 0.0, 1.0);
    out.water = raining_ ? kFills * deep * out.wet : 0.0;
    return out;
}

void Ruts::touch(int row) {
    changed_ = true;
    stale_[static_cast<std::size_t>(row / kRowsAPiece)] = 1;
}

void Ruts::press(const track::Spot& where, double out, double on, double travel, double load, double slide) {
    if (!any() || !(travel > 0.0) || !(load > 0.0) || !(std::fabs(where.lateral) <= wide_ * 0.5) || !std::isfinite(where.along)) {
        return;
    }
    const double sinks = std::pow(std::min(load / kQuarter, kMostLoad), kByLoad) * (1.0 + kDigs * std::clamp(slide, 0.0, 1.0));
    // A line is at least as wide as the cells it goes over can show.
    const double half = kHalfTire + 0.25 * (std::fabs(on) * cell_across_ + std::fabs(out) * cell_along_);
    const double soft = 0.5 * (std::fabs(on) * cell_across_ + std::fabs(out) * cell_along_);
    const double length = std::max(std::fabs(on) * cell_along_ + std::fabs(out) * cell_across_, 0.15);
    const double wide = half + soft + kHeapWide;
    const double reach_out = std::fabs(on) * wide + std::fabs(out) * length;
    const double reach_on = std::fabs(out) * wide + std::fabs(on) * length;
    const double middle = where.lateral + wide_ * 0.5;
    const int c0 = std::max(static_cast<int>(std::ceil((middle - reach_out) / cell_across_ - 0.5)), 0);
    const int c1 = std::min(static_cast<int>(std::floor((middle + reach_out) / cell_across_ - 0.5)), columns_ - 1);
    const int r0 = static_cast<int>(std::ceil((where.along - reach_on) / cell_along_ - 0.5));
    const int r1 = static_cast<int>(std::floor((where.along + reach_on) / cell_along_ - 0.5));

    double moved = 0.0, room = 0.0;
    for (const bool heaping : {false, true}) {
        if (heaping && (moved <= 0.0 || room <= 0.0)) {
            break;
        }
        for (int row = r0; row <= r1; ++row) {
            const int r = wrapped(row);
            for (int column = c0; column <= c1; ++column) {
                const double dx = (column + 0.5) * cell_across_ - middle, dy = (row + 0.5) * cell_along_ - where.along;
                const double aside = std::fabs(dx * on - dy * out);
                const double share = std::max(1.0 - std::fabs(dx * out + dy * on) / length, 0.0);  // adds up to one pass
                if (share <= 0.0 || aside >= wide) {
                    continue;
                }
                const std::size_t i = index(r, column);
                const double under = 1.0 - smooth(half - soft * 0.5, half + soft * 0.5, aside);
                const double beside = (1.0 - under) * (1.0 - smooth(half + soft * 0.5, wide, aside));
                double now = depth_[i];
                if (!heaping) {
                    room += beside * share;
                    const double pass = under * share * travel / length;
                    if (pass <= 0.0) {
                        continue;
                    }
                    if (now < 0.0) {
                        now *= std::exp(-kCrumbles * pass);
                    }
                    const double before = std::max(now, 0.0), sunk = first_[i] * sinks, most = most_[i];
                    if (before < most) {
                        const double after = std::min(std::cbrt(before * before * before + sunk * sunk * sunk * pass), most);
                        moved += after - before;
                        now += after - before;
                    }
                } else {
                    const double least = -kHeapMost * most_[i];
                    now = now <= least ? now : std::max(now - moved * kHeaps * beside * share / room, least);
                }
                if (static_cast<float>(now) != depth_[i]) {
                    depth_[i] = static_cast<float>(now);
                    touch(r);
                }
            }
        }
    }
}

void Ruts::settle(double dt) {
    if (!any() || snowy_ || !(dt > 0.0)) {
        return;
    }
    settled_ += rows_ * dt / kSettleEvery;
    // Half the difference levels two cells; no more than half of that at once, as
    // each has another beside it.
    const double share = 0.5 * std::min(1.0 - std::exp(-kSettleEvery / kSlides), 0.5);
    const auto slide = [&](std::size_t a, std::size_t b, double apart) {
        const double wet = std::min(wet_[a], wet_[b]);
        const double lower = static_cast<double>(depth_[b]) - depth_[a], steep = std::fabs(lower) - kMudStands * apart;
        if (wet < 0.05 || steep <= kStep) {
            return false;
        }
        const float by = static_cast<float>(std::copysign(steep * share * wet, lower));
        depth_[a] += by;
        depth_[b] -= by;
        return true;
    };
    for (; settled_ >= 1.0; settled_ -= 1.0) {
        const int row = settling_, next = wrapped(row + 1);
        settling_ = next;
        for (int column = 0; column < columns_; ++column) {
            const std::size_t here = index(row, column);
            bool moved = column + 1 < columns_ && slide(here, here + 1, cell_across_);
            if (slide(here, index(next, column), cell_along_)) {
                moved = true;
                touch(next);
            }
            if (moved) {
                touch(row);
            }
        }
    }
}

bool Ruts::take_changed() { return std::exchange(changed_, false); }

int Ruts::told(int row, int column) const {
    return std::clamp(static_cast<int>(std::lround(depth(row, column) / kStep)), -127, 127);
}

// Which piece, then runs of columns, row after row: how many are as they were,
// how many aren't, and those.
std::vector<std::uint8_t> Ruts::tell() {
    int worst = 0, piece = -1;
    for (int p = 0; p < static_cast<int>(stale_.size()); ++p) {
        if (!stale_[static_cast<std::size_t>(p)]) {
            continue;
        }
        int off = 0;
        for (int row = p * kRowsAPiece; row < (p + 1) * kRowsAPiece; ++row) {
            for (int column = 0; column < columns_; ++column) {
                const int by = std::abs(told(row, column) - known_[index(row, column)]);
                off += by >= kWorthTelling ? by : 0;
            }
        }
        if (off == 0) {
            stale_[static_cast<std::size_t>(p)] = 0;
        } else if (off > worst) {
            worst = off;
            piece = p;
        }
    }
    std::vector<std::uint8_t> out;
    if (piece < 0) {
        return out;
    }
    out.push_back(static_cast<std::uint8_t>(piece & 0xff));
    out.push_back(static_cast<std::uint8_t>(piece >> 8));
    const std::size_t from = index(piece * kRowsAPiece, 0), cells = static_cast<std::size_t>(columns_) * kRowsAPiece;
    const auto now = [&](std::size_t i) {
        return told(piece * kRowsAPiece + static_cast<int>(i) / columns_, static_cast<int>(i) % columns_);
    };
    const auto news = [&](std::size_t i) { return std::abs(now(i) - known_[from + i]) >= kWorthTelling; };
    std::size_t i = 0;
    // What doesn't fit goes next time.
    while (i < cells && out.size() + 2 + 255 < kMostNews) {
        std::size_t same = 0, other = 0;
        while (i + same < cells && same < 255 && !news(i + same)) {
            ++same;
        }
        while (i + same + other < cells && other < 255 && news(i + same + other)) {
            ++other;
        }
        out.push_back(static_cast<std::uint8_t>(same));
        out.push_back(static_cast<std::uint8_t>(other));
        for (std::size_t k = i + same; k < i + same + other; ++k) {
            known_[from + k] = static_cast<std::int8_t>(now(k));
            out.push_back(static_cast<std::uint8_t>(known_[from + k] + 128));
        }
        i += same + other;
    }
    return out;
}

void Ruts::tell_anew() {
    known_ = built_;
    std::fill(stale_.begin(), stale_.end(), std::uint8_t{1});
}

bool Ruts::hear(const std::uint8_t* news, std::size_t size) {
    if (!any() || news == nullptr || size < 2 || size > kMostNews) {
        return false;
    }
    const std::size_t piece = news[0] | static_cast<std::size_t>(news[1]) << 8;
    if (piece >= stale_.size()) {
        return false;
    }
    const std::size_t cells = static_cast<std::size_t>(columns_) * kRowsAPiece, from = piece * cells;
    std::vector<std::pair<std::size_t, float>> heard;
    std::size_t i = 0, read = 2;
    while (read < size) {
        if (size - read < 2) {
            return false;
        }
        const std::size_t same = news[read], other = news[read + 1];
        read += 2;
        if (size - read < other || i + same + other > cells) {
            return false;
        }
        i += same;
        for (std::size_t k = 0; k < other; ++k, ++i, ++read) {
            if (news[read] == 0) {
                return false;
            }
            heard.emplace_back(from + i, static_cast<float>((news[read] - 128) * kStep));
        }
    }
    for (const auto& [where, is] : heard) {
        // Nothing gets deeper than it does here.
        depth_[where] = std::clamp(is, static_cast<float>(-kHeapMost) * most_[where], most_[where]);
    }
    changed_ = changed_ || !heard.empty();
    return true;
}

void RutFeel::follow(double ground, double carried, double dt) {
    if (!on) {
        *this = {true, ground, 0.0, 1.0};
        return;
    }
    if (!(dt > 0.0)) {
        return;
    }
    const double before = speed, step = dt / kHopSteps;
    for (int i = 0; i < kHopSteps; ++i) {
        speed += (kHops * kHops * (ground - height) - 2.0 * kHopDamping * kHops * speed) * step;
        height += speed * step;
    }
    // Throwing the wheel up takes a push from the ground.
    load = std::clamp(1.0 + kWheelMass * (speed - before) / dt / std::max(carried, kWheelMass * kGravity), 0.0, kMostPress);
}

SurfaceGrip grip_in(const GroundSample& ground, const RutSample& rut, bool snowy, const RutFeel& feel, const RutWheel& wheel) {
    SurfaceGrip grip = ground.grip;
    const auto towards = [&](Surface to, double share) {
        if (share > 0.0) {
            const double water = grip.water;
            grip = blend_grip(grip, surface_grip(static_cast<int>(to), wheel.tires), share);
            grip.water = water;
        }
    };
    towards(snowy ? Surface::PackedSnow : Surface::PackedDirt, rut.packs);
    towards(Surface::Ice, rut.polish);
    const double firm = grip.mu;
    towards(snowy ? Surface::LooseSnow : Surface::LooseDirt, rut.crumbs);
    grip.mu = std::min(grip.mu, firm);  // a heap of mud or ice is no better than what it came from
    grip.mu *= 1.0 - kChurnCosts * rut.churned;
    // Pressed harder a tire holds better, but not by as much: what it loses going
    // light over a bump it doesn't get back.
    const double carried = std::max(wheel.carried, kWheelMass * kGravity);
    grip.mu *= feel.load * std::max(1.0 - grip.load_sensitivity * carried / wheel.nominal_load * (feel.load - 1.0), 0.5);
    const double water = 0.5 * kWaterWeighs * wheel.speed * wheel.speed * kWaterDrag * kTireWidth * rut.water /
                         std::max(carried, kQuarter * 0.5);
    grip.rolling_resistance = grip.rolling_resistance * mix(mix(kFirmDrag, 1.0, std::sqrt(rut.fresh)), 1.0, rut.wet) + water;
    return grip;
}

double dig_share(double slip_ratio, double slip_angle, double speed) {
    const double spins = std::clamp((std::fabs(slip_ratio) - 0.3) / 0.7, 0.0, 1.0);
    const double slides = speed > 1.0 ? std::clamp((std::fabs(std::sin(slip_angle)) - 0.2) / 0.6, 0.0, 1.0) : 0.0;
    return std::max(spins, slides);
}

double worked_distance(double speed, double tread_speed, double dt) {
    // On the spot it digs, but not a well.
    return (speed + 0.25 * std::clamp(std::fabs(tread_speed) - speed, 0.0, 4.0)) * dt;
}

}  // namespace dh::vehicle
