// SPDX-License-Identifier: GPL-3.0-or-later
// Visual crush deformation for car body meshes.
//
// Sheet-metal cars don't dimple like clay. A hit folds the structure behind
// the contact back on itself (a frontal hit shortens the whole nose), and
// the length it loses has to go somewhere: the panels buckle out sideways
// in accordion folds (the hood tents up, fenders bow out). Creases run
// across the push, and the metal around a dent bulges out. The crumple
// zones at each end give far more than the cabin.
//
// Everything works in car space (metres, nose toward -Z), on plain arrays,
// so it can be unit tested and shared by the body, cabin and the bolted-on
// parts: deforming them all with the same hit keeps bumpers on the body.
#pragma once

#include <cstddef>
#include <cstdint>

namespace dh::damage {

struct Float3 {
    float x = 0.0f, y = 0.0f, z = 0.0f;
};

struct CrushHit {
    Float3 point;          // contact point, car space
    Float3 direction;      // push direction into the car (need not be unit)
    double depth = 0.1;    // how far the contact area moves in, metres
    double radius = 0.8;   // lateral extent of the crushed area, metres
    std::uint32_t seed = 1;  // crease placement
};

struct CrushParams {
    double half_length = 2.7;   // car's half length; ends crumple more
    double cabin_limit = 0.28;  // most a vertex near the middle can move, metres
    double end_limit = 0.75;    // most a vertex at the bumpers can move, metres
    double crease_amount = 0.45;  // 0 = smooth dent, 1 = deep folds
    double buckle_amount = 0.35;  // metal folding out sideways, per metre pushed in
};

// Deforms `vertices` (count entries, already crushed by earlier hits) by
// one hit. `original` holds the undamaged positions and bounds the total
// displacement. Returns the largest movement this hit caused.
double apply_crush(Float3* vertices, const Float3* original, std::size_t count, const CrushHit& hit,
                   const CrushParams& params);

// Weight in [0, 1] of how hard the hit pressed at `position` (1 at the
// contact, 0 outside its reach). Used to break lamps and similar effects.
double crush_weight(const Float3& position, const CrushHit& hit);

// Smooth per-vertex normals for an indexed triangle list (index_count / 3
// triangles; null indices means consecutive triples). Writes `normals`.
// Godot winds front faces clockwise, so `clockwise` flips the cross product.
void compute_normals(const Float3* vertices, std::size_t vertex_count, const int* indices,
                     std::size_t index_count, bool clockwise, Float3* normals);

}  // namespace dh::damage
