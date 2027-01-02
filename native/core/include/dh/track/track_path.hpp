// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <vector>

namespace dh::track {

// One piece of a circuit: straight, or an arc of constant radius.
struct PathSegment {
    double length = 0.0;     // m along the centreline
    double curvature = 0.0;  // 1/m, + = turns left, 0 = straight
};

// A place on a circuit: metres along the lap, and metres off the centreline
// (+ = to the right of the direction of travel).
struct Spot {
    double along = 0.0;
    double lateral = 0.0;
};

struct Point {
    double x = 0.0;
    double z = 0.0;
};

// A dip where the banking changed sides too quickly, and was rounded off.
struct Sag {
    double along = 0.0;  // m along the lap, at the bottom
    double angle = 0.0;  // rad the road's slope turned through there
    double lift = 0.0;   // m the bottom was raised
    double reach = 0.0;  // m either side that were raised
};

// The shape of a closed circuit, seen from above (x right, z toward the
// viewer, y up), built from straights and arcs so every question has an
// exact answer. It may cross itself. Turns can be banked: the surface rises
// from the inside edge to the outside one, easing in and out. Banked turns of
// opposite hand close together would leave a V between them; one too sharp to
// drive over is rounded off (see Sag).
class TrackPath {
public:
    // The county-fair oval.
    TrackPath();

    // `start` and `heading` (rad, 0 = toward -z, + = turned left) place the
    // start line. Returns false, changing nothing, unless the segments are
    // sane and close into a loop.
    bool set(Point start, double heading, const std::vector<PathSegment>& segments, double width, double bank);

    double lap() const { return lap_; }
    double half_width() const { return half_width_; }

    Point point(double along, double lateral) const;
    // Direction of travel (unit vector).
    Point direction(double along) const;
    double curvature(double along) const;

    // Nearest spot on the circuit. Where the track crosses itself two can be
    // equally near: pass the last known `along` as `hint` (negative = none)
    // to stay on the same stretch until clearly on another.
    Spot locate(double x, double z, double hint = -1.0) const;
    // The nearest spot on a stretch that's elsewhere on the lap from `along`.
    // Returns the distance to its centreline (infinite if there is none).
    double other_stretch(double x, double z, double along, Spot& spot) const;
    // Whether the circuit runs round this point.
    bool encloses(double x, double z) const;

    // How far the surface leans, rad: + = the right side is higher (a left turn).
    double bank(double along) const;
    // Height of the surface. Level outside the wall, then a grass bank down
    // to the ground.
    double height(double along, double lateral) const;
    // How much of that is a dip's rounding.
    double lift(double along) const;
    const std::vector<Sag>& sags() const { return sags_; }

    // Metres to the next arc, 0 when in one.
    double distance_to_turn(double along) const;
    // Fastest speed from which the next turns can be taken with `grip` (g),
    // braking at `braking` (m/s^2) on the way.
    double speed_limit(double along, double lateral, double grip, double braking) const;

private:
    struct Piece {
        double begin = 0.0;
        double length = 0.0;
        double curvature = 0.0;
        Point at;
        Point forward;
    };

    double wrap(double along) const;
    const Piece& piece_at(double wrapped) const;
    static Point right_of(const Point& forward) { return {-forward.z, forward.x}; }
    // Nearest spot on one piece, and its distance from (x, z).
    static double nearest_on(const Piece& piece, double x, double z, Spot& spot);
    void build_banking(double bank);
    void build_sags();
    void build_outline();

    std::vector<Piece> pieces_;
    double lap_ = 0.0;
    double half_width_ = 9.0;
    std::vector<double> bank_;     // one sample a metre or so
    std::vector<Sag> sags_;
    std::vector<Point> outline_;  // the centreline as a polygon
};

}  // namespace dh::track
