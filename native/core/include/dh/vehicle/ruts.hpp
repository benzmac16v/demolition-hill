// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstddef>
#include <cstdint>
#include <vector>

#include "dh/vehicle/surface.hpp"

// The ground gives way under the cars: every tire presses it in and heaps some
// of it up beside its line, and whoever comes by next drives on what's left.
namespace dh::vehicle {

// How far a tire with a quarter of a car on it sinks into untouched ground,
// and how deep a line gets that everybody takes. The depths, the heaps and how
// firm a line gets are our estimates; their shape follows Bekker's work on
// wheels in soil (docs/VEHICLE_PHYSICS.md, "Ruts").
struct Give {
    double first = 0.0;  // m
    double most = 0.0;   // m
};
Give give_of(Surface surface);

// What a tire standing in a rut finds.
struct RutSample {
    double depth = 0.0;    // m below the track as built; negative on what's heaped up
    double outward = 0.0;  // m the ground rises per metre across the map...
    double ahead = 0.0;    // ...and along it
    double fresh = 1.0;    // 0..1, how much of what untouched ground gives is still there to press in
    double packs = 0.0;    // 0..1 of the way from loose to firm, where it's been driven in
    double polish = 0.0;   // likewise from packed snow to ice
    double crumbs = 0.0;   // likewise from firm to loose, on a heap
    double wet = 0.0;      // 0..1, how much of a mud hole it is; never on snow
    double churned = 0.0;  // 0..1, how far wheels have worked that mud through
    double water = 0.0;    // m of rain standing in it
};

class Ruts {
public:
    static constexpr double kAcross = 0.125;     // m a cell is wide, at most...
    static constexpr double kAlong = 0.5;        // ...and long
    static constexpr double kArenaCell = 0.15;   // both ways where it's mapped from above
    static constexpr double kStep = 0.001;       // m, what guests are told is rounded to
    static constexpr int kRowsAPiece = 8;        // that are told of at once
    static constexpr std::size_t kMostNews = 600;  // bytes

    // None: hard ground.
    Ruts() = default;
    // As the track is before the first car's on it: worked by earlier events.
    // `raining`: ruts in mud fill with water.
    Ruts(const GroundMap& ground, bool raining);

    // False on pavement: nothing gives there.
    bool any() const { return !depth_.empty(); }
    int columns() const { return columns_; }
    int rows() const { return rows_; }
    bool snowy() const { return snowy_; }
    // Laid out along the lap, or for an arena, where nobody goes along
    // anything, from above: rows along z and columns along x, from `corner`.
    bool from_above() const { return from_above_; }
    track::Point corner() const { return corner_; }
    double width() const { return wide_; }   // m, of the map
    double length() const { return long_; }

    // Where a point is on the map (metres along it, and across from its
    // middle), and which way its axes point there.
    struct Place {
        track::Spot at;
        track::Point out{1.0, 0.0}, on{0.0, 1.0};
    };
    Place place(double x, double z) const;

    RutSample under(const track::Spot& at) const;

    // A tire with `load` (N) on it rolled `travel` metres over the ground
    // there, the way (`out`, `on`) goes across and along the map. `slide`:
    // 0 rolling .. 1 sliding or spinning, which digs.
    void press(const track::Spot& at, double out, double on, double travel, double load, double slide);

    // Time goes by: wet mud doesn't stand up beside a rut, but slides into it.
    // Once a tick; it takes the map a few rows at a time.
    void settle(double dt);

    double depth(int row, int column) const { return depth_[index(row, column)]; }
    const std::vector<float>& depths() const { return depth_; }
    // Whether anything has moved since this was last asked, for what's drawn.
    bool take_changed();

    // Host: whatever differs most from what the guests know, if anything does
    // by enough; empty if not. Each of them has to get every one of these.
    std::vector<std::uint8_t> tell();
    // Host: a guest has come who has the ground as it was built. Tells all of
    // it again, which costs the others nothing but the reading.
    void tell_anew();
    // Guest: false, changing nothing, for anything that doesn't fit.
    bool hear(const std::uint8_t* news, std::size_t size);

private:
    std::size_t index(int row, int column) const {
        return static_cast<std::size_t>(row) * static_cast<std::size_t>(columns_) + static_cast<std::size_t>(column);
    }
    int wrapped(int row) const { return ((row % rows_) + rows_) % rows_; }
    double at(double row, double column) const;
    int told(int row, int column) const;
    void touch(int row);
    void lay_out(const GroundMap& ground);

    track::TrackPath path_;
    track::Point corner_;
    bool from_above_ = false, snowy_ = false, raining_ = false;
    int columns_ = 0, rows_ = 0;
    double wide_ = 0.0, long_ = 0.0;
    double cell_across_ = 1.0, cell_along_ = 1.0;  // m
    std::vector<float> depth_;                     // m, + pressed in
    std::vector<float> first_, most_, loose_, wet_;  // Give, and how loose and wet it was to begin with
    std::vector<std::int8_t> known_, built_;       // what the guests have, and began with, in steps
    std::vector<std::uint8_t> stale_;              // by piece, for tell
    double settled_ = 0.0;                         // rows due to settle
    int settling_ = 0;                             // the next of them
    bool changed_ = false;
};

// What one wheel makes of the ruts. It has a weight of its own between two
// springs, the tire below and the car's above: a bump throws it up, it presses
// harder on the near side and goes light behind.
struct RutFeel {
    bool on = false;
    double height = 0.0;  // m, of what the suspension stands on, against the track as built
    double speed = 0.0;   // m/s, upwards
    double load = 1.0;    // of what the suspension puts on it, that the tire presses on the ground with

    // The ground below is `ground` metres high now, and the suspension puts
    // `carried` newtons on the wheel.
    void follow(double ground, double carried, double dt);
};

// What the ground there is like once it's been driven in. `carried`: N on the
// wheel; `speed`: m/s over the ground.
struct RutWheel {
    Tires tires = Tires::AllTerrain;
    double carried = 0.0;
    double nominal_load = 4600.0;
    double speed = 0.0;
};
SurfaceGrip grip_in(const GroundSample& ground, const RutSample& rut, bool snowy, const RutFeel& feel, const RutWheel& wheel);

// How much a wheel digs rather than rolls, 0..1, and how far it works the
// ground in `dt`: one that spins on the spot digs with its tread.
double dig_share(double slip_ratio, double slip_angle, double speed);
double worked_distance(double speed, double tread_speed, double dt);

}  // namespace dh::vehicle
