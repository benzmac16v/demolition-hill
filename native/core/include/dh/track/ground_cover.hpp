// SPDX-License-Identifier: GPL-3.0-or-later
// Where grass and weeds stand on and round a circuit. Hundreds of thousands of
// places are looked at while a round loads.
#pragma once

#include <array>
#include <cstdint>
#include <optional>
#include <unordered_set>
#include <vector>

#include "dh/track/track_path.hpp"

namespace dh::track {

// Repeatable chances, the same on every computer.
class Chances {
public:
    explicit Chances(std::uint64_t seed) : state_(seed) {}
    double next();  // 0 to 1
    double between(double low, double high) { return low + (high - low) * next(); }

private:
    std::uint64_t state_;
};

class GroundCover {
public:
    enum Kind { kNear, kFar, kRough, kWeeds, kDocks, kNettles, kDock, kSorrel, kKinds };

    struct Root {
        double height = 0.0;
        double worn = 0.0;  // how worn the ground is there
    };
    // Plants of one kind in one piece of the ground, 16 numbers each, the way
    // Godot's MultiMesh wants them: three rows of a transform round the middle
    // of the piece, and a colour.
    struct Bed {
        Kind kind = kNear;
        double x = 0.0;
        double z = 0.0;
        std::vector<float> plants;
    };
    struct Area {
        double x = 0.0;
        double z = 0.0;
        double width = 0.0;
        double depth = 0.0;
    };

    static constexpr int kNoiseSize = 512;
    // Metres outside the walls it grows, and across a piece of the thin kinds.
    static constexpr double kBelt = 46.0;
    static constexpr double kThinPiece = 96.0;

    // The shaders' noise, kNoiseSize pixels square: the grass has to thin out
    // where they draw worn ground. Returns false unless it's that size.
    bool set_noise(const std::uint8_t* pixels, std::size_t count);
    // `reach` is from the centreline to behind the wall.
    void set_track(const TrackPath& path, double reach);
    // The plan of what has been driven and walked on: bare, sunk and wet for
    // each square of `pixel` metres from (x, z) on.
    bool set_trodden(const std::uint8_t* rgb, std::size_t count, int across, int down, double x, double z, double pixel);
    // A half-metre square where nothing tall comes through.
    void cover(int x, int z) { covered_.insert(key(x, z)); }

    double noise(double u, double v) const;
    double wear(double x, double z, double worn) const;
    // How likely tall grass stands `beyond` metres from a wall.
    double unmown(double x, double z, double beyond) const;
    // Which weed comes up beside a tuft, or kKinds for none; `chance` is 0-1.
    Kind herb(double x, double z, double worn, double beyond, double wild, double chance) const;
    // Nothing on the track, under its walls and far outside.
    std::optional<Root> root(double x, double z, double chance) const;

    // Everything in `area`, in pieces `piece` metres across. In snow only dry
    // stalks stick out.
    std::vector<Bed> grow(const Area& area, double piece, bool snowy) const;

private:
    struct Place {
        Spot spot;
        double beyond = 0.0;  // metres from the wall, on either side of it
        bool infield = false;
    };

    static std::uint64_t key(int x, int z) {
        return static_cast<std::uint64_t>(static_cast<std::uint32_t>(x)) << 32 | static_cast<std::uint32_t>(z);
    }
    Place place(double x, double z) const;
    std::optional<Root> root_at(const Place& place, double x, double z, double chance) const;
    double trodden(double x, double z) const;
    double mown(double z, double x) const;
    void grow_piece(double x, double z, double size, bool snowy, std::array<std::vector<float>, kKinds>& found) const;

    std::vector<float> noise_;
    TrackPath path_;
    double reach_ = 0.0;
    std::vector<std::uint8_t> plan_;
    int across_ = 0;
    int down_ = 0;
    double plan_x_ = 0.0;
    double plan_z_ = 0.0;
    double pixel_ = 1.0;
    std::unordered_set<std::uint64_t> covered_;
};

}  // namespace dh::track
