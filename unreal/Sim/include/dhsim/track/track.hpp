// SPDX-License-Identifier: GPL-3.0-or-later
// A circuit between concrete walls: an oval, a figure 8, a road course or an
// open arena, in clay, asphalt or snow. The shape is a dh::track::TrackPath;
// everything else, from the walls to the mesh, is placed by asking it.
#pragma once

#include <cstdint>
#include <memory>
#include <unordered_map>
#include <vector>

#include "dh/track/track_path.hpp"
#include "dhsim/physics/world.hpp"

namespace dh::game {

enum class Paving : int { Dirt, Paved, Snow, Count };
enum class Layout : int { Oval, FigureEight, Road, Arena, Count };
// Layouts with a lap to drive, the ones a host may choose.
constexpr int kCircuitCount = 3;

// A place on the track: metres along the lap, metres right of the centreline.
using Spot = dh::track::Spot;

// Triangles for drawing, counter-clockwise seen from the front.
struct MeshData {
    struct Vertex {
        Vec3 position;
        Vec3 normal;
        double u = 0.0;  // across the track, 0 left to 1 right
        double v = 0.0;  // along the lap, 0 to 1
        // How much of a wall there is beside it on the right and the left:
        // dirt piles up against walls. (Red and green in the vertex colour.)
        double wall_right = 0.0;
        double wall_left = 0.0;
    };
    std::vector<Vertex> vertices;
    std::vector<std::uint32_t> indices;
};

struct WallPiece {
    Transform at;  // the middle; the wall runs along Z
    Vec3 size;     // thickness, height, length
};

struct Groove {
    double center = 0.5;  // as fractions of the track's width
    double width = 0.42;
};

class Track {
public:
    Track(Layout layout, Paving paving);

    Layout layout() const { return layout_; }
    Paving paving() const { return paving_; }
    double width() const { return width_; }
    double half_width() const { return width_ * 0.5; }
    double lap_length() const { return path_->lap(); }
    const dh::track::TrackPath& path() const { return *path_; }

    // On the surface; beyond the walls, on the ground there.
    Vec3 point_at(double along, double lateral = 0.0) const;
    Vec3 direction(double along) const;
    Vec3 normal(double along, double lateral) const;
    // On the surface facing the way the race goes, leaning with the track.
    Transform transform_at(double along, double lateral = 0.0) const;
    // The same, upright however the track leans.
    Transform upright_at(double along, double lateral = 0.0) const;
    // The inverse of point_at.
    Spot locate(const Vec3& point) const { return path_->locate(point.x, point.z); }

    // locate() for something that moves: remembers which stretch `who` is on,
    // so it keeps its place where the track crosses itself.
    Spot where(BodyId who, const Vec3& point);
    // Tells where() that `who` was put down at `along`.
    void place(BodyId who, double along);
    // Fraction of the lap, 0 to 1.
    double lap_fraction(BodyId who, const Vec3& point) { return std::clamp(where(who, point).along / lap_length(), 0.0, 1.0); }

    // The fastest sensible speed here for what the turns ahead allow, given
    // the grip (g) and braking (m/s^2) of clay; other surfaces are scaled.
    double corner_speed_limit(double along, double lateral = 0.0, double grip = 0.6, double braking = 5.0) const;
    // How the grip compares with clay.
    double grip_factor() const;

    // Whether a wall stands on this side (+1 right, -1 left): not where the
    // track crosses itself, nor down the middle of the arena.
    bool has_wall(double along, double side) const;
    // Whether a point beside `along` is `margin` metres off every other stretch.
    bool is_clear(const Vec3& point, double along, double margin = 0.0) const;
    Groove groove() const;

    // --- For building it ---
    const std::vector<WallPiece>& walls() const { return walls_; }
    std::shared_ptr<const dh::vehicle::GroundMap> ground() const { return ground_; }
    // What the banked turns are made of, and the grass bank behind them.
    std::vector<Triangle> banking() const;
    std::vector<Triangle> embankment() const;
    MeshData surface_mesh() const;
    // The middle of the grandstand's front, the way back from it, its length.
    struct Stand {
        Vec3 front;
        Vec3 back;
        double length = 0.0;
    };
    Stand stand() const;

    // Adds the ground, the banking and the walls to a world.
    void build(World& world) const;

private:
    void shape();
    void build_walls(double lateral);
    void build_ground();
    void add_quad(std::vector<Triangle>& out, double d0, double d1, double left, double right) const;

    Layout layout_;
    Paving paving_;
    double width_ = 18.0;
    std::unique_ptr<dh::track::TrackPath> path_ = std::make_unique<dh::track::TrackPath>();
    std::vector<WallPiece> walls_;
    std::shared_ptr<dh::vehicle::GroundMap> ground_;
    std::unordered_map<BodyId, double> last_along_;
};

}  // namespace dh::game
