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

#include <array>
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

// The same for finely modelled bodies, whose metal must look like sheet: it
// folds in long, rounded waves that the mesh can follow and never parts or
// turns inside out. Same reach and bounds as apply_crush.
double apply_fold(Float3* vertices, const Float3* original, std::size_t count, const CrushHit& hit,
                  const CrushParams& params);

// How far the bodywork as drawn may differ from the metal as crushed: a hit is
// drawn before the metal has finished folding, by a rule of thumb. For each
// strip of the outline (Crumple's nodes: front, rear, left, right, five each)
// what the drawn displacement has to be multiplied by.
constexpr std::size_t kFitFaces = 4, kFitStrips = 5;
using OutlineFit = std::array<double, kFitFaces * kFitStrips>;

// `dents` is how far each strip's metal has moved in, metres. The body is drawn
// up to `slack` deeper than that, never by more than it was drawn already.
OutlineFit fit_outline(const Float3* vertices, const Float3* original, std::size_t count, const OutlineFit& dents,
                       double half_length, double half_width, double slack);

// Scales the displacements of any part of the car by that. The middle of the car
// belongs to its sides, the ends to the nose and tail. `depths` is how far in
// each strip may be drawn (its dent and the slack): metal drawn too shallow is
// deepened up to there, however often it is fitted.
void apply_fit(Float3* vertices, const Float3* original, std::size_t count, const OutlineFit& fit,
               const OutlineFit& depths, double half_length, double half_width);

// The last word on a car's shape: puts any vertex further than `most` metres
// from its undamaged place back at that distance, and one that isn't a number
// back in its place. Returns how many there were; there should be none.
std::size_t hold_near(Float3* vertices, const Float3* original, std::size_t count, double most);

// Weight in [0, 1] of how hard the hit pressed at `position` (1 at the
// contact, 0 outside its reach). Used to break lamps and similar effects.
double crush_weight(const Float3& position, const CrushHit& hit);

// Smooth per-vertex normals for an indexed triangle list (index_count / 3
// triangles; null indices means consecutive triples). Writes `normals`.
// Godot winds front faces clockwise, so `clockwise` flips the cross product.
void compute_normals(const Float3* vertices, std::size_t vertex_count, const int* indices,
                     std::size_t index_count, bool clockwise, Float3* normals);

// A rub against a wall or another car: paint worn through to bare steel in
// a streak along the rub, on the surfaces facing the contact.
struct ScrapeHit {
    Float3 point;      // contact, car space
    Float3 direction;  // the push into the car (the contact normal)
    double length = 0.8;  // streak half length along the rub, metres
    double width = 0.12;  // streak half height across it, metres
    double amount = 1.0;  // 0..1, how far through the paint it wears
};

// Wears `scrape` (one value per vertex, 0..1) by one rub. A rub over worn
// paint never makes it less worn, and the same rub repeated doesn't add up:
// each vertex keeps the most any rub wore it. `normals` are the current
// shading normals.
void apply_scrape(float* scrape, const Float3* vertices, const Float3* normals, std::size_t count,
                  const ScrapeHit& hit);

// Packs the paint shader's damage mask, four bytes per vertex: R how far
// the skin is bent (the angle between its current and undamaged normal,
// full at `bend_scale` radians: cracked, flaking paint), G the scrape wear,
// B and A zero. Bend rather than movement, so a panel shoved over whole
// keeps its paint. `scrape` may be null.
void pack_damage_mask(const Float3* normals, const Float3* original_normals, const float* scrape,
                      std::size_t count, double bend_scale, std::uint8_t* rgba);

}  // namespace dh::damage
