// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/track/track.hpp"

#include <array>

#include "dh/vehicle/surface.hpp"
#include "dhsim/random.hpp"

namespace dh::game {
namespace {

using dh::track::PathSegment;
using dh::track::Point;

constexpr double kStraight = 100.0;  // m, the oval's
constexpr double kTurnRadius = 32.0;
constexpr double kRunUp = 22.0;      // m the start line stands clear of the last turn
constexpr double kWallHeight = 1.1;
constexpr double kWallThickness = 0.7;
constexpr double kWallFooting = 0.35;  // below the surface, so banking leaves no gap
constexpr double kWallPiece = 3.0;
constexpr double kWallOverlap = 0.15;
constexpr double kWallFriction = 0.25;
constexpr double kWallBounce = 0.15;
constexpr double kEmbankmentWidth = 8.0;
constexpr double kWallShelf = 1.4;
constexpr double kLevel = 1e-4;  // rad; flatter than this isn't banked

// By paving.
constexpr std::array<double, 3> kGripFactor{1.0, 1.18, 0.7};
constexpr std::array<double, 3> kBankingDegrees{9.0, 12.0, 6.0};
// By layout: how much of that banking it gets.
constexpr std::array<double, 4> kBankingShare{1.0, 0.7, 0.45, 0.0};

// The groove as fractions of its width: fully packed, and fully loose.
constexpr double kGroovePacked = 0.55;
constexpr double kGrooveLoose = 1.05;

constexpr int kDampColumns = 36;  // half a metre each
constexpr int kDampRows = 256;
constexpr int kNoiseSize = 512;
constexpr std::uint64_t kNoiseSeed = 1;

std::vector<PathSegment> oval(double straight, double radius, double run_up) {
    std::vector<PathSegment> s{{straight - run_up, 0.0}, {kPi * radius, 1.0 / radius}, {straight, 0.0}, {kPi * radius, 1.0 / radius}};
    if (run_up > 0.0) {
        s.push_back({run_up, 0.0});
    }
    return s;
}

struct Corner {
    double x, z, radius;
};

// Straights between the corners, rounded off, starting and ending at `start`,
// which lies on the way to the first one.
std::vector<PathSegment> from_corners(Point start, const std::vector<Corner>& corners) {
    std::vector<PathSegment> s;
    Vec3 cursor{start.x, 0.0, start.z};
    for (std::size_t i = 0; i < corners.size(); ++i) {
        const Corner& next_corner = corners[(i + 1) % corners.size()];
        const Vec3 here{corners[i].x, 0.0, corners[i].z};
        const Vec3 onward = (Vec3{next_corner.x, 0.0, next_corner.z} - here).normalized();
        const double radius = corners[i].radius;
        const double bend = signed_angle(here - cursor, onward, kUp);  // + = left
        const double trim = radius * std::tan(std::fabs(bend) * 0.5);
        s.push_back({cursor.distance_to(here) - trim, 0.0});
        s.push_back({radius * std::fabs(bend), sign_of(bend) / radius});
        cursor = here + onward * trim;
    }
    s.push_back({cursor.distance_to({start.x, 0.0, start.z}), 0.0});
    return s;
}

double sample_tiled(const std::vector<float>& noise, double u, double v) {
    const double x = u * kNoiseSize - 0.5;
    const double y = v * kNoiseSize - 0.5;
    const int cx = static_cast<int>(std::floor(x));
    const int cy = static_cast<int>(std::floor(y));
    const auto at = [&](int ix, int iy) {
        const auto wx = static_cast<std::size_t>(((ix % kNoiseSize) + kNoiseSize) % kNoiseSize);
        const auto wy = static_cast<std::size_t>(((iy % kNoiseSize) + kNoiseSize) % kNoiseSize);
        return static_cast<double>(noise[wy * kNoiseSize + wx]);
    };
    const double fx = x - cx;
    return mix(mix(at(cx, cy), at(cx + 1, cy), fx), mix(at(cx, cy + 1), at(cx + 1, cy + 1), fx), y - cy);
}

// How wet the clay (or icy the snow) is, 0..1, left edge to right for each
// step along the lap.
std::vector<float> damp_map(double width, double lap) {
    static const std::vector<float> noise = tiling_noise(kNoiseSize, 4, 4, kNoiseSeed);
    std::vector<float> map(static_cast<std::size_t>(kDampColumns * kDampRows));
    for (int row = 0; row < kDampRows; ++row) {
        const double along = (row + 0.5) / kDampRows * lap;
        for (int column = 0; column < kDampColumns; ++column) {
            const double u = (column + 0.5) / kDampColumns;
            const double patchy = sample_tiled(noise, u * width * 0.035 + 0.21, along * 0.012 + 0.21);
            const double cushion = smooth_between(0.82, 0.98, u) + (1.0 - smooth_between(0.0, 0.06, u)) * 0.6;
            map[static_cast<std::size_t>(row * kDampColumns + column)] =
                static_cast<float>(std::max(0.0, smooth_between(0.56, 0.7, patchy) * (1.0 - cushion)));
        }
    }
    return map;
}

}  // namespace

Track::Track(Layout layout, Paving paving) : layout_(layout), paving_(paving) {
    shape();
    build_ground();
    build_walls(half_width() + kWallThickness * 0.5);
    if (layout_ != Layout::Arena) {
        build_walls(-half_width() - kWallThickness * 0.5);
    }
}

void Track::shape() {
    Point start{kTurnRadius, kStraight * 0.5 - kRunUp};
    double heading = 0.0;
    std::vector<PathSegment> segments;
    switch (layout_) {
        case Layout::FigureEight: {
            width_ = 16.0;
            const double radius = 30.0;
            const double lean = to_radians(35.0);           // each straight's angle to the long axis
            const double reach = radius / std::tan(lean);  // from the crossing to a loop
            const double loop = radius * (kPi + 2.0 * lean);
            start = {-std::sin(lean) * (reach - kRunUp), std::cos(lean) * (reach - kRunUp)};
            heading = -lean;
            segments = {{2.0 * reach - kRunUp, 0.0}, {loop, 1.0 / radius}, {2.0 * reach, 0.0}, {loop, -1.0 / radius}, {kRunUp, 0.0}};
            break;
        }
        case Layout::Road:
            width_ = 16.0;
            start = {68.0, 10.0};
            segments = from_corners(start, {{68, -78, 27}, {8, -78, 22}, {8, -18, 20}, {-60, -18, 24}, {-60, 68, 21}, {4, 38, 34}, {68, 68, 23}});
            break;
        case Layout::Arena:
            // An oval with nothing in the middle: the inner edge is the centre line.
            width_ = 26.0;
            start = {13.0, 13.0};
            segments = oval(26.0, 13.0, 0.0);
            break;
        default:
            segments = oval(kStraight, kTurnRadius, kRunUp);
            break;
    }
    path_->set(start, heading, segments, width_,
               to_radians(kBankingDegrees[static_cast<std::size_t>(paving_)] * kBankingShare[static_cast<std::size_t>(layout_)]));
}

Vec3 Track::point_at(double along, double lateral) const {
    const Point p = path_->point(along, lateral);
    return {p.x, path_->height(along, lateral), p.z};
}

Vec3 Track::direction(double along) const {
    const Point d = path_->direction(along);
    return {d.x, 0.0, d.z};
}

Vec3 Track::normal(double along, double lateral) const {
    constexpr double kStep = 0.5;
    const Vec3 ahead = point_at(along + kStep, lateral) - point_at(along - kStep, lateral);
    const Vec3 right = point_at(along, lateral + kStep) - point_at(along, lateral - kStep);
    return right.cross(ahead).normalized();
}

Transform Track::transform_at(double along, double lateral) const {
    const Vec3 up = std::fabs(lateral) <= half_width() ? normal(along, lateral) : kUp;
    return {point_at(along, lateral), Quat::facing(direction(along).slide(up), up)};
}

Transform Track::upright_at(double along, double lateral) const {
    return {point_at(along, lateral), Quat::facing(direction(along), kUp)};
}

Spot Track::where(BodyId who, const Vec3& point) {
    const auto last = last_along_.find(who);
    const Spot spot = path_->locate(point.x, point.z, last == last_along_.end() ? -1.0 : last->second);
    last_along_[who] = spot.along;
    return spot;
}

void Track::place(BodyId who, double along) {
    last_along_[who] = wrap(along, lap_length());
}

double Track::grip_factor() const {
    return kGripFactor[static_cast<std::size_t>(paving_)];
}

double Track::corner_speed_limit(double along, double lateral, double grip, double braking) const {
    return path_->speed_limit(along, lateral, grip * grip_factor(), braking * grip_factor());
}

bool Track::is_clear(const Vec3& point, double along, double margin) const {
    Spot other;
    return path_->other_stretch(point.x, point.z, along, other) > half_width() + margin;
}

bool Track::has_wall(double along, double side) const {
    if (layout_ == Layout::Arena && side < 0.0) {
        return false;
    }
    return is_clear(point_at(along, side * (half_width() + kWallThickness * 0.5)), along, kWallThickness * 0.5);
}

Groove Track::groove() const {
    switch (layout_) {
        case Layout::Oval:
            return {0.38, 0.32};
        case Layout::Arena:
            return {0.4, 0.9};
        default:
            return {0.5, 0.42};
    }
}

Track::Stand Track::stand() const {
    switch (layout_) {
        case Layout::FigureEight:  // in the fork, looking at the crossing
            return {{-22.5, 0.0, 0.0}, {-1.0, 0.0, 0.0}, 24.0};
        case Layout::Road:
            return {{68.0 + half_width() + 3.0, 0.0, -10.0}, {1.0, 0.0, 0.0}, 50.0};
        case Layout::Arena:
            return {{-29.0, 0.0, 0.0}, {-1.0, 0.0, 0.0}, 36.0};
        default:
            return {{-kTurnRadius - half_width() - 3.0, 0.0, 0.0}, {-1.0, 0.0, 0.0}, kStraight * 0.6};
    }
}

void Track::build_ground() {
    ground_ = std::make_shared<dh::vehicle::GroundMap>();
    ground_->path = *path_;
    if (paving_ == Paving::Paved) {
        ground_->kind = dh::vehicle::paved_ground();
        return;
    }
    ground_->kind = paving_ == Paving::Snow ? dh::vehicle::snow_ground() : dh::vehicle::clay_ground();
    const Groove g = groove();
    ground_->groove_center = (g.center - 0.5) * width_;
    ground_->groove_half_width = kGroovePacked * g.width * width_;
    ground_->groove_fade = (kGrooveLoose - kGroovePacked) * g.width * width_;
    ground_->damp = damp_map(width_, lap_length());
    ground_->damp_columns = kDampColumns;
    ground_->damp_rows = kDampRows;
}

void Track::build_walls(double lateral) {
    constexpr int kSamples = 200;
    double length = 0.0;
    for (int i = 0; i < kSamples; ++i) {
        length += point_at(lap_length() * i / kSamples, lateral).distance_to(point_at(lap_length() * (i + 1) / kSamples, lateral));
    }
    const int count = static_cast<int>(std::ceil(length / kWallPiece));
    const double tall = kWallHeight + kWallFooting;
    for (int i = 0; i < count; ++i) {
        // Walk the centreline so the ends line up with the wall's own path.
        const double d0 = lap_length() * i / count;
        const double d1 = lap_length() * (i + 1) / count;
        if (!has_wall((d0 + d1) * 0.5, sign_of(lateral))) {
            continue;  // the track crosses here
        }
        const Vec3 p0 = point_at(d0, lateral);
        const Vec3 p1 = point_at(d1, lateral);
        const Vec3 middle = (p0 + p1) * 0.5 + kUp * (tall * 0.5 - kWallFooting);
        walls_.push_back({{middle, Quat::facing(p1 - p0, kUp)}, {kWallThickness, tall, p0.distance_to(p1) + kWallOverlap}});
    }
}

// Two triangles facing up, between two distances and two laterals.
void Track::add_quad(std::vector<Triangle>& out, double d0, double d1, double left, double right) const {
    const Vec3 a = point_at(d0, left);
    const Vec3 b = point_at(d0, right);
    const Vec3 c = point_at(d1, left);
    const Vec3 d = point_at(d1, right);
    out.push_back({a, b, c});
    out.push_back({b, d, c});
}

std::vector<Triangle> Track::banking() const {
    constexpr int kColumns = 6;
    std::vector<Triangle> out;
    const int steps = static_cast<int>(lap_length() / 1.5);
    for (int i = 0; i < steps; ++i) {
        const double d0 = lap_length() * i / steps;
        const double d1 = lap_length() * (i + 1) / steps;
        if (std::fabs(path_->bank(d0)) < kLevel && std::fabs(path_->bank(d1)) < kLevel) {
            continue;
        }
        for (int k = 0; k < kColumns; ++k) {
            add_quad(out, d0, d1, mix(-half_width(), half_width(), k / static_cast<double>(kColumns)),
                     mix(-half_width(), half_width(), (k + 1) / static_cast<double>(kColumns)));
        }
    }
    return out;
}

std::vector<Triangle> Track::embankment() const {
    std::vector<Triangle> out;
    const int steps = static_cast<int>(lap_length() / 1.5);
    const double half = half_width();
    // On the high side: a level footing for the wall, then down to the ground.
    const std::array<std::array<double, 2>, 2> strips{{{half, half + kWallShelf}, {half + kWallShelf, half + kEmbankmentWidth}}};
    for (int i = 0; i < steps; ++i) {
        const double d0 = lap_length() * i / steps;
        const double d1 = lap_length() * (i + 1) / steps;
        if (std::fabs(path_->bank(d0)) < kLevel && std::fabs(path_->bank(d1)) < kLevel) {
            continue;
        }
        for (const auto& [inner, outer] : strips) {
            if (path_->bank(d0) + path_->bank(d1) > 0.0) {
                add_quad(out, d0, d1, inner, outer);
            } else {
                add_quad(out, d0, d1, -outer, -inner);
            }
        }
    }
    return out;
}

MeshData Track::surface_mesh() const {
    constexpr int kColumns = 6;
    const int steps = static_cast<int>(lap_length() / (layout_ == Layout::Arena ? 1.0 : 2.0));
    MeshData mesh;
    for (int i = 0; i <= steps; ++i) {
        const double f = static_cast<double>(i) / steps;
        const double d = lap_length() * f;
        for (int k = 0; k <= kColumns; ++k) {
            const double u = static_cast<double>(k) / kColumns;
            const double lateral = mix(-half_width(), half_width(), u);
            MeshData::Vertex v;
            v.position = point_at(d, lateral);
            Spot other;
            const double gap = path_->other_stretch(v.position.x, v.position.z, d, other);
            const double walled = std::isfinite(gap) ? smooth_between(half_width() - 1.0, half_width() + 3.0, gap) : 1.0;
            // Where it crosses itself one stretch has to lie on top.
            v.position.y += 0.01 + (layout_ == Layout::FigureEight && f > 0.4 ? 0.012 * (1.0 - walled) : 0.0);
            v.normal = normal(d, lateral);
            v.u = u;
            v.v = f;
            v.wall_right = walled;
            v.wall_left = layout_ == Layout::Arena ? 0.0 : walled;
            mesh.vertices.push_back(v);
        }
    }
    for (int i = 0; i < steps; ++i) {
        for (int k = 0; k < kColumns; ++k) {
            const auto a = static_cast<std::uint32_t>(i * (kColumns + 1) + k);
            const std::uint32_t c = a + kColumns + 1;
            for (const std::uint32_t index : {a, a + 1, c, a + 1, c + 1, c}) {
                mesh.indices.push_back(index);
            }
        }
    }
    return mesh;
}

void Track::build(World& world) const {
    StaticDesc ground;
    ShapePart flat;
    flat.half_size = {300.0, 1.0, 300.0};
    flat.at.origin = {0.0, -1.0, 0.0};
    ground.parts = {flat};
    ground.surface = static_cast<int>(dh::vehicle::Surface::PackedDirt);
    ground.ground = ground_;
    ground.triangles = banking();
    const std::vector<Triangle> bank = embankment();
    ground.triangles.insert(ground.triangles.end(), bank.begin(), bank.end());
    world.add_static(ground);

    StaticDesc wall;
    wall.friction = kWallFriction;
    wall.bounce = kWallBounce;
    wall.surface = static_cast<int>(dh::vehicle::Surface::Concrete);
    for (const WallPiece& piece : walls_) {
        ShapePart part;
        part.half_size = piece.size * 0.5;
        part.at = piece.at;
        wall.parts.push_back(part);
    }
    world.add_static(wall);
}

}  // namespace dh::game
