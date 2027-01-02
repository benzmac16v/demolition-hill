// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/track/track_path.hpp"

#include <algorithm>
#include <cmath>
#include <limits>

namespace dh::track {
namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kGravity = 9.81;
constexpr double kClosingGap = 0.05;       // m the ends may miss by
constexpr double kSameStretch = 30.0;      // m along the lap that still count as "here"
constexpr double kSwitchPenalty = 18.0;    // m nearer another stretch has to be
constexpr double kBankEase = 20.0;         // m over which banking builds up, twice
constexpr double kWallShelf = 1.4;         // m of level ground outside the track for the wall
constexpr double kEmbankment = 0.6;        // slope of the grass bank behind it
constexpr double kLookAhead = 250.0;       // m; anything can stop in this
// Slope change at the bottom of a banking V that cars take unharmed at racing
// speed; anything sharper is rounded to a curve of this radius.
constexpr double kSharpSag = 0.17;         // rad
constexpr double kSagRadius = 40.0;        // m
constexpr double kMaxLift = 1.5;           // m; a wilder V than this can fill stays sharper
constexpr double kBankTrust = 0.7;         // share of the banking drivers count on

double dot(const Point& a, const Point& b) {
    return a.x * b.x + a.z * b.z;
}

Point along_and_across(const Point& origin, const Point& u, double a, const Point& v, double b) {
    return {origin.x + u.x * a + v.x * b, origin.z + u.z * a + v.z * b};
}

}  // namespace

TrackPath::TrackPath() {
    const double turn = kPi * 32.0;
    set({32.0, 50.0}, 0.0, {{100.0, 0.0}, {turn, 1.0 / 32.0}, {100.0, 0.0}, {turn, 1.0 / 32.0}}, 18.0, 0.0);
}

bool TrackPath::set(Point start, double heading, const std::vector<PathSegment>& segments, double width, double bank) {
    if (segments.empty() || !(width > 0.0) || !(std::fabs(bank) < 1.0) || !std::isfinite(heading)) {
        return false;
    }
    std::vector<Piece> pieces;
    Point at = start;
    Point forward{-std::sin(heading), -std::cos(heading)};
    double begin = 0.0;
    for (const PathSegment& s : segments) {
        if (!(s.length > 0.0) || !std::isfinite(s.curvature) || std::fabs(s.length * s.curvature) >= 2.0 * kPi) {
            return false;
        }
        const Piece piece{begin, s.length, s.curvature, at, forward};
        pieces.push_back(piece);
        begin += s.length;
        const Point right = right_of(forward);
        if (s.curvature == 0.0) {
            at = along_and_across(at, forward, s.length, right, 0.0);
        } else {
            // Turning left moves the point toward -right.
            const double angle = s.length * s.curvature;
            at = along_and_across(at, forward, std::sin(angle) / s.curvature, right,
                                  (std::cos(angle) - 1.0) / s.curvature);
            forward = along_and_across({0.0, 0.0}, forward, std::cos(angle), right, -std::sin(angle));
        }
    }
    const Point& first = pieces.front().forward;
    if (std::hypot(at.x - start.x, at.z - start.z) > kClosingGap || dot(forward, first) < 0.9999) {
        return false;
    }
    pieces_ = std::move(pieces);
    lap_ = begin;
    half_width_ = 0.5 * width;
    build_banking(bank);
    build_sags();
    build_outline();
    return true;
}

double TrackPath::wrap(double along) const {
    const double d = along - lap_ * std::floor(along / lap_);
    return d < lap_ ? d : 0.0;
}

const TrackPath::Piece& TrackPath::piece_at(double wrapped) const {
    for (std::size_t i = pieces_.size(); i-- > 1;) {
        if (wrapped >= pieces_[i].begin) {
            return pieces_[i];
        }
    }
    return pieces_.front();
}

Point TrackPath::point(double along, double lateral) const {
    const double d = wrap(along);
    const Piece& p = piece_at(d);
    const double t = d - p.begin;
    const Point right = right_of(p.forward);
    if (p.curvature == 0.0) {
        return along_and_across(p.at, p.forward, t, right, lateral);
    }
    const double a = t * p.curvature;
    const double r = 1.0 / p.curvature + lateral;  // signed: negative on right turns
    return along_and_across(p.at, p.forward, r * std::sin(a), right, r * std::cos(a) - 1.0 / p.curvature);
}

Point TrackPath::direction(double along) const {
    const double d = wrap(along);
    const Piece& p = piece_at(d);
    const double a = (d - p.begin) * p.curvature;
    return along_and_across({0.0, 0.0}, p.forward, std::cos(a), right_of(p.forward), -std::sin(a));
}

double TrackPath::curvature(double along) const {
    return piece_at(wrap(along)).curvature;
}

double TrackPath::nearest_on(const Piece& p, double x, double z, Spot& spot) {
    const Point right = right_of(p.forward);
    const Point v{x - p.at.x, z - p.at.z};
    if (p.curvature == 0.0) {
        const double t = std::clamp(dot(v, p.forward), 0.0, p.length);
        const double lateral = dot(v, right);
        spot = {p.begin + t, lateral};
        return std::hypot(dot(v, p.forward) - t, lateral);
    }
    const double radius = 1.0 / std::fabs(p.curvature);
    const double side = p.curvature > 0.0 ? 1.0 : -1.0;
    // From the arc's centre: `out` toward its start, `forward` ahead.
    const double out = dot(v, right) * side + radius;
    const double ahead = dot(v, p.forward);
    const double sweep = p.length / radius;
    double angle = std::atan2(ahead, out);
    if (angle < 0.0) {
        angle += 2.0 * kPi;
    }
    const double from_centre = std::hypot(out, ahead);
    const double lateral = (from_centre - radius) * side;
    if (angle > sweep) {
        // Beyond an end of the arc: whichever is nearer.
        const double end = angle - sweep < 2.0 * kPi - angle ? sweep : 0.0;
        spot = {p.begin + end * radius, lateral};
        return std::hypot(out - radius * std::cos(end), ahead - radius * std::sin(end));
    }
    spot = {p.begin + angle * radius, lateral};
    return std::fabs(lateral);
}

Spot TrackPath::locate(double x, double z, double hint) const {
    Spot best;
    double best_cost = std::numeric_limits<double>::infinity();
    for (const Piece& p : pieces_) {
        Spot spot;
        double cost = nearest_on(p, x, z, spot);
        if (hint >= 0.0 && std::fabs(std::remainder(spot.along - hint, lap_)) > kSameStretch) {
            cost += kSwitchPenalty;
        }
        if (cost < best_cost) {
            best_cost = cost;
            best = spot;
        }
    }
    best.along = wrap(best.along);
    return best;
}

double TrackPath::other_stretch(double x, double z, double along, Spot& spot) const {
    double nearest = std::numeric_limits<double>::infinity();
    for (const Piece& p : pieces_) {
        Spot candidate;
        const double distance = nearest_on(p, x, z, candidate);
        if (distance < nearest && std::fabs(std::remainder(candidate.along - along, lap_)) > kSameStretch) {
            nearest = distance;
            spot = candidate;
        }
    }
    return nearest;
}

void TrackPath::build_outline() {
    const int count = std::max(16, static_cast<int>(lap_ / 2.0));
    outline_.resize(static_cast<std::size_t>(count));
    for (int i = 0; i < count; ++i) {
        outline_[static_cast<std::size_t>(i)] = point(lap_ * i / count, 0.0);
    }
}

bool TrackPath::encloses(double x, double z) const {
    bool inside = false;
    for (std::size_t i = 0, j = outline_.size() - 1; i < outline_.size(); j = i++) {
        const Point& a = outline_[i];
        const Point& b = outline_[j];
        if ((a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x) {
            inside = !inside;
        }
    }
    return inside;
}

void TrackPath::build_banking(double bank) {
    const int count = std::max(8, static_cast<int>(lap_));
    std::vector<double> lean(static_cast<std::size_t>(count));
    for (int i = 0; i < count; ++i) {
        const double k = piece_at(lap_ * i / count).curvature;
        lean[static_cast<std::size_t>(i)] = k == 0.0 ? 0.0 : (k > 0.0 ? bank : -bank);
    }
    // Two moving averages: a smooth S from level to banked and back.
    const int reach = std::max(1, static_cast<int>(kBankEase * count / lap_ * 0.5));
    for (int pass = 0; pass < 2; ++pass) {
        std::vector<double> smooth(lean.size());
        for (int i = 0; i < count; ++i) {
            double sum = 0.0;
            for (int k = -reach; k <= reach; ++k) {
                sum += lean[static_cast<std::size_t>((i + k + count) % count)];
            }
            smooth[static_cast<std::size_t>(i)] = sum / (2 * reach + 1);
        }
        lean = std::move(smooth);
    }
    bank_ = std::move(lean);
}

double TrackPath::bank(double along) const {
    const double at = wrap(along) / lap_ * static_cast<double>(bank_.size());
    const std::size_t i = std::min(static_cast<std::size_t>(at), bank_.size() - 1);
    const double t = at - static_cast<double>(i);
    return bank_[i] + (bank_[(i + 1) % bank_.size()] - bank_[i]) * t;
}

void TrackPath::build_sags() {
    sags_.clear();
    const std::size_t count = bank_.size();
    const double spacing = lap_ / static_cast<double>(count);
    for (std::size_t i = 0; i < count; ++i) {
        const double a = bank_[i];
        const double b = bank_[(i + 1) % count];
        if (!((a > 0.0 && b <= 0.0) || (a < 0.0 && b >= 0.0))) {
            continue;
        }
        const double along = wrap((static_cast<double>(i) + a / (a - b)) * spacing);
        // The centreline is at nothing here and climbs both ways.
        const double angle = half_width_ * (std::tan(std::fabs(bank(along - 1.0))) + std::tan(std::fabs(bank(along + 1.0))));
        if (angle > kSharpSag) {
            const double length = std::min(angle * kSagRadius, 8.0 * kMaxLift / angle);
            sags_.push_back({along, angle, angle * length / 8.0, 0.5 * length});
        }
    }
}

// A parabola on each side of the bottom, meeting the V's faces without a kink.
double TrackPath::lift(double along) const {
    double lift = 0.0;
    for (const Sag& s : sags_) {
        const double after = wrap(along - s.along);
        const double short_of = s.reach - std::min(after, lap_ - after);
        if (short_of > 0.0) {
            lift = std::max(lift, s.lift * (short_of / s.reach) * (short_of / s.reach));
        }
    }
    return lift;
}

double TrackPath::height(double along, double lateral) const {
    const double lean = bank(along);
    const double raised = sags_.empty() ? 0.0 : lift(along);  // called very often
    if (std::fabs(lean) < 1e-6 && raised == 0.0) {
        return 0.0;
    }
    const double rise = std::tan(std::fabs(lean));
    const double across = half_width_ + (lean > 0.0 ? lateral : -lateral);  // from the low edge
    const double width = 2.0 * half_width_;
    if (across >= 0.0 && across <= width) {
        return rise * across + raised;
    }
    // Past an edge: a shelf for the wall, then the grass bank. Only a rounded
    // dip puts the low side above the ground.
    const double edge = across < 0.0 ? raised : rise * width + raised;
    const double beyond = std::max(0.0, (across < 0.0 ? -across : across - width) - kWallShelf);
    return std::max(0.0, edge - beyond * kEmbankment);
}

double TrackPath::distance_to_turn(double along) const {
    const double d = wrap(along);
    if (piece_at(d).curvature != 0.0) {
        return 0.0;
    }
    double nearest = lap_;
    for (const Piece& p : pieces_) {
        if (p.curvature != 0.0) {
            nearest = std::min(nearest, wrap(p.begin - d));
        }
    }
    return nearest;
}

double TrackPath::speed_limit(double along, double lateral, double grip, double braking) const {
    const double d = wrap(along);
    double limit = std::numeric_limits<double>::infinity();
    for (const Piece& p : pieces_) {
        if (p.curvature == 0.0) {
            continue;
        }
        const bool inside = d >= p.begin && d < p.begin + p.length;
        const double distance = inside ? 0.0 : wrap(p.begin - d);
        if (distance > kLookAhead) {
            continue;
        }
        const double side = p.curvature > 0.0 ? 1.0 : -1.0;
        const double radius = std::max(1.0 / std::fabs(p.curvature) + lateral * side, 5.0);
        const double lean = std::tan(kBankTrust * std::fabs(bank(p.begin + 0.5 * p.length)));
        const double pull = (grip + lean) / std::max(1.0 - grip * lean, 0.2);
        limit = std::min(limit, pull * kGravity * radius + 2.0 * braking * distance);
    }
    return std::sqrt(limit);
}

}  // namespace dh::track
