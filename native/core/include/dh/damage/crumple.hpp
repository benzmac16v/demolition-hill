// SPDX-License-Identifier: GPL-3.0-or-later
// The crushable metal round a car's rigid core.
//
// A rigid box stops dead in one physics step. Real sheet metal holds until it
// yields, then folds at a force that rises with how far it has folded, and
// springs back only a little. Crash investigators use the same picture: force
// per width of car = A + B x crush. Here the car's outline is ringed with
// nodes, each owning a strip of metal that follows that law and remembers how
// far it was crushed, so a crash takes a tenth of a second instead of a step
// and a crushed nose stays short.
//
// Everything works in car space, seen from above (metres, nose toward -Z).
#pragma once

#include <array>
#include <cstddef>

namespace dh::damage {

enum CrumpleFace { kFaceFront = 0, kFaceRear, kFaceLeft, kFaceRight, kFaceCount };
constexpr int kNodesPerFace = 5;
constexpr int kCrumpleNodes = kFaceCount * kNodesPerFace;

// One face's metal; forces are for the whole face, shared by its nodes.
struct CrumpleLaw {
    double yield_force = 0.0;  // N, where it starts to fold
    double stiffness = 0.0;    // N per metre of crush after that
    double depth = 0.0;        // m of crushable metal ahead of the rigid core
};

struct CrumpleParams {
    double half_length = 2.7;
    double half_width = 1.0;
    CrumpleLaw front{130e3, 900e3, 0.6};
    CrumpleLaw rear{120e3, 800e3, 0.6};
    CrumpleLaw side{170e3, 1300e3, 0.2};
    double door_depth = 0.35;      // m, between the axles, where there's no wheel to run into
    double spring_back = 0.04;     // m the metal recovers when the load goes
    double rebound_share = 0.1;    // of the force left while it springs back
    // The last part of the metal is packed solid: over it the force climbs to
    // this many times the law's, so the core is seldom reached.
    double packed_from = 0.75;     // share of the depth
    double packed_force = 2.0;
    double rebound_speed = 0.3;    // m/s of parting speed at which it drops to that
};

class Crumple {
public:
    explicit Crumple(const CrumpleParams& params = {});
    void reset();

    const CrumpleParams& params() const { return params_; }
    const CrumpleLaw& law(int face) const;

    static int face_of(int node) { return node / kNodesPerFace; }
    // Where a node sits on the undamaged outline, and which way is out.
    void node_outline(int node, double& x, double& z) const;
    static void face_normal(int face, double& nx, double& nz);
    double depth(int node) const;  // m of metal a node has to give

    // How far the outline has moved in for good at a node, metres.
    double dent(int node) const;
    // The same at a place along a face (x for the ends, z for the sides).
    double dent_at(int face, double along) const;
    int nearest_node(int face, double along) const;
    // The deepest dent on a face, as a share of its crushable metal.
    double crushed_share(int face) const;

    // Pushes a node's strip in to `crush` metres from the undamaged outline and
    // returns the force it pushes back with (N). `closing` is how fast it is
    // being pushed in (m/s, negative while the two part). With `yields` false
    // the metal only flexes.
    double press(int node, double crush, double closing, bool yields = true);

    // Pushed at with `force` newtons by something soft (a tire) that bears on
    // `strips` of them: folds the strip until it holds that, by at most `most`
    // metres. Returns how far it gave.
    double yield_to(int node, double force, double strips, double most);

    // At least this share of a face's metal is crushed (a client catching up
    // with the host's damage). Never un-crushes.
    void ensure_crushed(int face, double share);

private:
    double node_force(int node, double crush) const;

    CrumpleParams params_;
    // Furthest each strip has been pushed, including the part that springs back.
    std::array<double, kCrumpleNodes> furthest_{};
};

// Where a segment first enters a car's current (dented) outline.
struct OutlineHit {
    bool hit = false;
    int face = 0;
    double along = 0.0;     // place along that face
    double fraction = 0.0;  // of the segment, 0..1
};
// From (x0, z0) toward (x1, z1), in that car's space. A segment that starts
// inside reports no hit: the rigid cores deal with that.
OutlineHit enter_outline(const Crumple& car, double x0, double z0, double x1, double z1);

}  // namespace dh::damage
