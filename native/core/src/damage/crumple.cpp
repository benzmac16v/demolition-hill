// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/damage/crumple.hpp"

#include <algorithm>
#include <cmath>

namespace dh::damage {

Crumple::Crumple(const CrumpleParams& params) : params_(params) {
    params_.spring_back = std::max(params_.spring_back, 0.005);
    reset();
}

void Crumple::reset() {
    furthest_.fill(params_.spring_back);
}

const CrumpleLaw& Crumple::law(int face) const {
    return face == kFaceFront ? params_.front : (face == kFaceRear ? params_.rear : params_.side);
}

void Crumple::node_outline(int node, double& x, double& z) const {
    const int face = face_of(node);
    // The outermost strips sit just in from the corners.
    const double t = (static_cast<double>(node % kNodesPerFace) + 0.5) / kNodesPerFace * 2.0 - 1.0;
    const double spread = t * kNodesPerFace / (kNodesPerFace - 1.0) * 0.95;
    if (face == kFaceFront || face == kFaceRear) {
        x = spread * params_.half_width;
        z = face == kFaceFront ? -params_.half_length : params_.half_length;
    } else {
        x = face == kFaceLeft ? -params_.half_width : params_.half_width;
        z = spread * params_.half_length;
    }
}

void Crumple::face_normal(int face, double& nx, double& nz) {
    nx = face == kFaceLeft ? -1.0 : (face == kFaceRight ? 1.0 : 0.0);
    nz = face == kFaceFront ? -1.0 : (face == kFaceRear ? 1.0 : 0.0);
}

double Crumple::depth(int node) const {
    const int face = face_of(node);
    const bool door = (face == kFaceLeft || face == kFaceRight) && node % kNodesPerFace == kNodesPerFace / 2;
    return door ? params_.door_depth : law(face).depth;
}

double Crumple::dent(int node) const {
    return furthest_[static_cast<std::size_t>(node)] - params_.spring_back;
}

double Crumple::dent_at(int face, double along) const {
    const double half = (face == kFaceFront || face == kFaceRear) ? params_.half_width : params_.half_length;
    const double at = std::clamp((along / (half * 0.95) + 1.0) * 0.5 * (kNodesPerFace - 1), 0.0, kNodesPerFace - 1.0);
    const int low = std::min(static_cast<int>(at), kNodesPerFace - 2);
    const int first = face * kNodesPerFace + low;
    return dent(first) + (dent(first + 1) - dent(first)) * (at - low);
}

int Crumple::nearest_node(int face, double along) const {
    const double half = (face == kFaceFront || face == kFaceRear) ? params_.half_width : params_.half_length;
    const double at = std::clamp((along / (half * 0.95) + 1.0) * 0.5 * (kNodesPerFace - 1), 0.0, kNodesPerFace - 1.0);
    return face * kNodesPerFace + static_cast<int>(std::lround(at));
}

double Crumple::crushed_share(int face) const {
    double most = 0.0;
    for (int i = 0; i < kNodesPerFace; ++i) {
        const int node = face * kNodesPerFace + i;
        const double room = depth(node) - params_.spring_back;
        most = std::max(most, room > 0.0 ? dent(node) / room : 0.0);
    }
    return std::min(most, 1.0);
}

double Crumple::node_force(int node, double crush) const {
    const CrumpleLaw& l = law(face_of(node));
    const double packed = std::clamp((crush / depth(node) - params_.packed_from) / (1.0 - params_.packed_from), 0.0, 1.0);
    return (l.yield_force + l.stiffness * std::max(0.0, crush - params_.spring_back)) *
           (1.0 + (params_.packed_force - 1.0) * packed * packed) / kNodesPerFace;
}

double Crumple::press(int node, double crush, double closing, bool yields) {
    if (!std::isfinite(crush) || !std::isfinite(closing)) {
        return 0.0;
    }
    double& furthest = furthest_[static_cast<std::size_t>(node)];
    const double pushed = std::clamp(crush, 0.0, depth(node));
    if (yields) {
        furthest = std::max(furthest, pushed);
    }
    // Flexing: from nothing at the dented outline up to the folding force.
    const double flex = std::clamp((pushed - (furthest - params_.spring_back)) / params_.spring_back, 0.0, 1.0);
    if (flex <= 0.0) {
        return 0.0;
    }
    // Folded metal gives back little of what it took.
    const double parting = std::clamp(-closing / params_.rebound_speed, 0.0, 1.0);
    return node_force(node, furthest) * flex * (1.0 - (1.0 - params_.rebound_share) * parting);
}

double Crumple::yield_to(int node, double force, double strips, double most) {
    if (!std::isfinite(force) || !(most > 0.0)) {
        return 0.0;
    }
    double& furthest = furthest_[static_cast<std::size_t>(node)];
    const double each = force / std::max(strips, 1.0);
    const double end = std::min(furthest + most, depth(node));
    if (node_force(node, furthest) >= each || end <= furthest) {
        return 0.0;
    }
    double holds = end, gives = furthest;
    for (int i = 0; i < 12; ++i) {
        const double half = 0.5 * (holds + gives);
        (node_force(node, half) >= each ? holds : gives) = half;
    }
    const double gave = holds - furthest;
    furthest = holds;
    return gave;
}

void Crumple::ensure_crushed(int face, double share) {
    if (face < 0 || face >= kFaceCount || !std::isfinite(share)) {
        return;
    }
    for (int i = 0; i < kNodesPerFace; ++i) {
        const double room = std::max(0.0, depth(face * kNodesPerFace + i) - params_.spring_back);
        const double least = params_.spring_back + room * std::clamp(share, 0.0, 1.0);
        double& furthest = furthest_[static_cast<std::size_t>(face * kNodesPerFace + i)];
        furthest = std::max(furthest, least);
    }
}

OutlineHit enter_outline(const Crumple& car, double x0, double z0, double x1, double z1) {
    const double half_x = car.params().half_width;
    const double half_z = car.params().half_length;
    const double dx = x1 - x0;
    const double dz = z1 - z0;
    OutlineHit best;
    double enter = 0.0;
    double leave = 1.0;
    int face = -1;
    // Slabs of the undamaged box.
    const auto slab = [&](double start, double delta, double half, int low, int high) {
        if (std::fabs(delta) < 1e-9) {
            return std::fabs(start) <= half;
        }
        double a = (-half - start) / delta;
        double b = (half - start) / delta;
        int side = low;
        if (a > b) {
            std::swap(a, b);
            side = high;
        }
        if (a > enter) {
            enter = a;
            face = side;
        }
        leave = std::min(leave, b);
        return true;
    };
    if (!slab(x0, dx, half_x, kFaceLeft, kFaceRight) || !slab(z0, dz, half_z, kFaceFront, kFaceRear) ||
        enter >= leave || face < 0) {
        return best;
    }
    const bool end = face == kFaceFront || face == kFaceRear;
    const double along = end ? x0 + dx * enter : z0 + dz * enter;
    // The dented surface lies deeper along the same line.
    const double speed_in = std::fabs(end ? dz : dx);
    const double fraction = enter + car.dent_at(face, along) / speed_in;
    if (fraction >= std::min(1.0, leave)) {
        return best;
    }
    best.hit = true;
    best.face = face;
    best.along = along;
    best.fraction = fraction;
    return best;
}

}  // namespace dh::damage
