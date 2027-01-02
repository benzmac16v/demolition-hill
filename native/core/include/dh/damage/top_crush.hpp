// SPDX-License-Identifier: GPL-3.0-or-later
// A car's hood, roof and trunk lid as something to drive over.
//
// Crumple is the metal seen from above; this is the same car seen as a sheet of
// heights: a grid of columns, each standing as tall as the bodywork there. A
// big wheel that leans on it rests on the tallest columns under its tread, and
// they fold until enough of them carry the load. Pillars fold at little more
// than the car's own weight, a hood goes down onto the engine, and from there
// the pile of metal holds nearly anything. What has folded stays folded.
//
// Car space, metres: nose toward -Z, y up.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

#include "dh/damage/crumple.hpp"
#include "dh/damage/crush.hpp"

namespace dh::damage {

constexpr int kTopAcross = 9;
constexpr int kTopAlong = 23;
constexpr int kTopColumns = kTopAcross * kTopAlong;
using TopGrid = std::array<double, kTopColumns>;

struct TopParams {
    double half_length = 2.7;
    double half_width = 1.0;
    double underside = -0.4;  // the floor pan: nothing to stand on below it
    // N/m^2 it takes to fold the metal, and more for every metre it has gone down.
    double panel_yield = 14e3, panel_stiffness = 50e3;  // hood and trunk
    double roof_yield = 6e3, roof_stiffness = 13e3;     // glass gone and the pillars rusty
    double caged = 9.0;       // times that for a roof with a cage under it
    // How far it goes, metres.
    double hood_depth = 0.24;  // then the engine is in the way
    double trunk_depth = 0.38;
    double roof_kept = 0.1;    // above the doors: seats, sills and what the roof has become
    double cage_depth = 0.16;
    double roof_pulls = 0.3, panel_pulls = 0.9;  // m the metal beside it stays higher, for every m away
    double packed_from = 0.75, packed_force = 12.0;  // the last of it, as in CrumpleParams
    double fastest = 6.0;      // m/s it can fold at
};

// A tire, as the car sees it.
struct TopWheel {
    double x = 0.0, y = 0.0, z = 0.0;         // its middle
    double ax = 1.0, ay = 0.0, az = 0.0;      // along the axle, unit length
    double radius = 0.84;
    double half_width = 0.5;
};

struct TopTouch {
    double squash = 0.0;  // m the tire is pressed in, straight toward its hub; 0 = not touching
    double nx = 0.0, ny = 1.0, nz = 0.0;  // out of the car
    double px = 0.0, py = 0.0, pz = 0.0;
};

// What one tick of it did, in m^3 of car pressed flat.
struct TopPressed {
    double front = 0.0, cabin = 0.0, rear = 0.0;
    double x = 0.0, y = 0.0, z = 0.0;  // where, on average
    double total() const { return front + cabin + rear; }
};

class TopCrush {
public:
    TopCrush() = default;

    // `heights`: how high the undamaged bodywork stands at each column
    // (across first, left to right, then nose to tail). Heights that aren't
    // numbers or lie below the floor count as no metal there.
    void build(const TopParams& params, const TopGrid& heights, bool caged);
    bool built() const { return built_; }
    void reset() { crushed_.fill(0.0); }

    const TopParams& params() const { return params_; }
    static void place(const TopParams& params, int column, double& x, double& z);
    double height(int column) const { return original_[at(column)] - crushed_[at(column)]; }
    double original(int column) const { return original_[at(column)]; }
    double crushed(int column) const { return crushed_[at(column)]; }
    double room(int column) const { return room_[at(column)]; }  // m it can go down at all
    bool is_roof(int column) const { return roof_[at(column)]; }
    // How far the top has come down under the roof on average, and at most.
    double roof_drop() const;
    double deepest() const;

    // `outline`: the same car's sides, which may have been pushed in.
    TopTouch touch(const TopWheel& wheel, const Crumple& outline) const;
    // Folds what's under a wheel that presses with `force` newtons.
    TopPressed press(const TopWheel& wheel, const Crumple& outline, double force, double dt);

    // One byte a column, for the network: 0 whole .. 255 as far as it goes.
    std::array<std::uint8_t, kTopColumns> pack() const;
    // Never un-crushes.
    void unpack(const std::array<std::uint8_t, kTopColumns>& bytes);

private:
    static std::size_t at(int column) { return static_cast<std::size_t>(column); }
    struct Lean {  // of a tire on one column
        double squash = 0.0;
        double nx = 0.0, ny = 0.0, nz = 0.0;
        double px = 0.0, py = 0.0, pz = 0.0;
    };
    Lean lean_on(int column, const TopWheel& wheel, const Crumple& outline) const;
    double holds(int column, double crush) const;  // N
    void pull_along();

    TopParams params_;
    bool built_ = false;
    bool caged_ = false;
    TopGrid original_{}, crushed_{}, room_{};
    std::array<bool, kTopColumns> roof_{};
    double area_ = 0.0;  // m^2 a column stands for
};

// Raises `heights` to where the triangles (three points each, car space) pass
// over the columns' places.
void raise_to(const TopParams& params, const Float3* corners, std::size_t count, TopGrid& heights);

// Brings drawn metal (car space) down with the columns, from how far they had
// gone when it was last drawn to how far they have now. What's under the lowest
// that a column can go stays where it is; the rest is squeezed into what's left,
// and what stood upright buckles sideways. Returns how many points moved.
std::size_t flatten(const TopParams& params, const TopGrid& original, const TopGrid& room, const TopGrid& from,
                    const TopGrid& to, Float3* points, std::size_t count);

}  // namespace dh::damage
