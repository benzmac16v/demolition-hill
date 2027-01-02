// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/damage/crush.hpp"

#include <algorithm>
#include <cmath>

namespace dh::damage {

namespace {

constexpr double kTau = 6.28318530717958647692;

// Height of a fold against its length: a steeper slope than about 35 degrees
// shows the mesh's own corners, and real paint would long have come off.
constexpr double kSteepestRipple = 0.11;
constexpr double kSteepestHump = 0.16;

struct V {
    double x, y, z;
};

V to_v(const Float3& f) { return {f.x, f.y, f.z}; }
Float3 to_f(const V& v) { return {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)}; }
V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
V operator*(V a, double s) { return {a.x * s, a.y * s, a.z * s}; }
double dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
double length(V a) { return std::sqrt(dot(a, a)); }
V normalized(V a, V fallback) {
    const double l = length(a);
    return l > 1e-9 ? a * (1.0 / l) : fallback;
}

double hash01(std::uint32_t x) {
    x ^= x >> 16;
    x *= 0x7feb352dU;
    x ^= x >> 15;
    x *= 0x846ca68bU;
    x ^= x >> 16;
    return static_cast<double>(x) / 4294967296.0;
}

// Everything about a hit that doesn't depend on the vertex.
struct Frame {
    V point, dir, fold_axis;
    double radius, reach, wavelength, phase;
    double plateau;  // share of the radius pushed at full depth
    double end_on;   // 1 for a hit along the car's length
};

Frame frame_for(const CrushHit& hit) {
    Frame f;
    f.point = to_v(hit.point);
    f.dir = normalized(to_v(hit.direction), V{0.0, 0.0, 1.0});
    // End-on hits crush the whole nose or tail, not just a patch.
    const double end_on = std::fabs(f.dir.z);
    f.radius = std::max(0.05, hit.radius) * (1.0 + 0.7 * end_on);
    // ...and the bumper and frame rails push back nearly as one piece.
    f.plateau = 0.45 * end_on;
    f.end_on = end_on;
    // Harder hits fold the structure further back from the contact. End-on
    // hits push down the frame rails; a side hit stays on its side (the
    // floor pan and roof hold the far side).
    f.reach = 0.3 + std::max(0.0, hit.depth) * (0.6 + 1.0 * end_on);
    // Creases run across the push: perpendicular to it, mostly upright.
    V up{0.0, 1.0, 0.0};
    V across = cross(f.dir, up);
    if (length(across) < 0.2) {
        across = cross(f.dir, V{0.0, 0.0, 1.0});  // roof or floor hit
    }
    across = normalized(across, V{1.0, 0.0, 0.0});
    // Folds stack along the push for end-on hits (an accordion), and run
    // across the panel for side hits.
    const double tilt = (hash01(hit.seed * 3u + 1u) - 0.5) * 0.6;
    V stack = normalized(f.dir * end_on + across * (1.0 - end_on) + up * tilt, across);
    f.fold_axis = stack;
    // Accordion folds in a crumple zone are longer than skin creases.
    f.wavelength = (0.16 + 0.12 * hash01(hit.seed * 3u + 2u)) * (1.0 + 0.8 * end_on);
    f.phase = kTau * hash01(hit.seed * 3u + 3u);
    return f;
}

double reach_weight(const Frame& f, V position, double* lateral_out, double* along_out) {
    const V r = position - f.point;
    const double along = dot(r, f.dir);  // >0: deeper inside the car
    const V side = r - f.dir * along;
    const double lateral = length(side);
    *lateral_out = lateral;
    *along_out = along;
    if (lateral >= f.radius * 1.45) {
        return 0.0;
    }
    const double q = lateral / f.radius;
    double lateral_w = 0.0;
    if (q < 1.0) {
        const double t = std::clamp((q - f.plateau) / (1.0 - f.plateau), 0.0, 1.0);
        lateral_w = 1.0 - t * t * (3.0 - 2.0 * t);
    }
    const double depth_w = along > 0.0 ? std::exp(-along / f.reach) : 1.0;
    return lateral_w * depth_w;
}

}  // namespace

double crush_weight(const Float3& position, const CrushHit& hit) {
    const Frame f = frame_for(hit);
    double lateral = 0.0, along = 0.0;
    return reach_weight(f, to_v(position), &lateral, &along);
}

double apply_crush(Float3* vertices, const Float3* original, std::size_t count, const CrushHit& hit,
                   const CrushParams& params) {
    const Frame f = frame_for(hit);
    const double depth = std::max(0.0, hit.depth);
    double moved_most = 0.0;
    for (std::size_t i = 0; i < count; ++i) {
        const V c = to_v(vertices[i]);
        double lateral = 0.0, along = 0.0;
        const double w = reach_weight(f, c, &lateral, &along);
        // The rim just outside the crushed area bulges out a little.
        const double q = lateral / f.radius;
        double rim = 0.0;
        if (q > 0.75 && q < 1.45) {
            const double t = (q - 0.75) / 0.7;
            rim = std::sin(t * 3.14159265358979) * 0.18 * (along > 0.0 ? std::exp(-along / f.reach) : 1.0);
        }
        if (w <= 0.0 && rim <= 0.0) {
            continue;
        }
        // Buckling: the push varies in folds along the fold axis.
        const double u = dot(c - f.point, f.fold_axis);
        const double crease = 1.0 + params.crease_amount * std::sin(kTau * u / f.wavelength + f.phase);
        const double push = depth * (w * crease - rim);
        V next = c + f.dir * push;
        // Buckling: the lost length folds out away from the hit's axis, in
        // peaks along the fold axis. Metal below the axis mostly stays put
        // (the floor pan and ground are in the way).
        if (w > 0.0) {
            V out = (c - f.point) - f.dir * along;
            if (out.y < 0.0) {
                out.y *= 0.3;
            }
            out = normalized(out, V{0.0, 1.0, 0.0});
            // Rounded folds: sheet metal bends over a radius, it doesn't spike.
            const double wave = 0.5 + 0.5 * std::sin(kTau * u / f.wavelength + f.phase * 1.7);
            const double buckle = depth * w * params.buckle_amount * (0.35 + 0.65 * f.end_on) * wave;
            next = next + out * buckle;
        }

        // Bound the total damage: crumple zones give, the cabin holds.
        const V o = to_v(original[i]);
        const double end = std::clamp((std::fabs(o.z) / params.half_length - 0.35) / 0.55, 0.0, 1.0);
        const double limit = params.cabin_limit + (params.end_limit - params.cabin_limit) * end * end * (3.0 - 2.0 * end);
        V offset = next - o;
        const double off_len = length(offset);
        if (off_len > limit) {
            next = o + offset * (limit / off_len);
        }
        moved_most = std::max(moved_most, length(next - c));
        vertices[i] = to_f(next);
    }
    return moved_most;
}

double apply_fold(Float3* vertices, const Float3* original, std::size_t count, const CrushHit& hit,
                  const CrushParams& params) {
    const Frame f = frame_for(hit);
    const double depth = std::max(0.0, hit.depth);
    // Sheet bends over a radius. Folds no shorter than five steps of the
    // modelled bodies' mesh, and no steeper than metal goes before it tears.
    const double ripple_length = (0.30 + 0.16 * hash01(hit.seed * 5u + 1u)) * (1.0 + 0.3 * f.end_on);
    const double ripple = std::min(depth * params.crease_amount * 0.7, kSteepestRipple * ripple_length);
    // The long hump the metal makes as it is pushed together (a hood's tent).
    const double hump_length = (0.55 + 0.25 * hash01(hit.seed * 5u + 2u)) * (1.0 + 0.4 * f.end_on);
    const double hump = std::min(depth * params.buckle_amount * (0.35 + 0.65 * f.end_on), kSteepestHump * hump_length);
    // No fold runs dead straight.
    const V run = normalized(cross(f.fold_axis, V{0.31, 0.90, 0.30}), V{1.0, 0.0, 0.0});
    const double wander = 0.16 + 0.14 * hash01(hit.seed * 5u + 3u);
    double moved_most = 0.0;
    for (std::size_t i = 0; i < count; ++i) {
        const V c = to_v(vertices[i]);
        double lateral = 0.0, along = 0.0;
        const double w = reach_weight(f, c, &lateral, &along);
        const double q = lateral / f.radius;
        double rim = 0.0;
        if (q > 0.75 && q < 1.45) {
            const double s = std::sin((q - 0.75) / 0.7 * 3.14159265358979);
            rim = s * s * 0.12 * (along > 0.0 ? std::exp(-along / f.reach) : 1.0);
        }
        if (w <= 0.0 && rim <= 0.0) {
            continue;
        }
        const V o = to_v(original[i]);
        // Measured on the undamaged panel: in metal already pushed together the
        // next hit's folds would come out ever shorter.
        const V r = o - f.point;
        const double across = dot(r, run);
        const double u = dot(r, f.fold_axis) + 0.07 * std::sin(kTau * across / (wander * 4.0) + f.phase * 2.3);
        V delta = f.dir * (depth * (w - rim) + ripple * w * std::sin(kTau * u / ripple_length + f.phase));
        V out = (c - f.point) - f.dir * along;
        if (out.y < 0.0) {
            out.y *= 0.3;
        }
        // On the hit's own axis there's no way out to choose: metal either side
        // must not be parted, so it comes up there.
        out = out + V{0.0, 0.25, 0.0};
        const double wave = 0.5 + 0.5 * std::sin(kTau * u / hump_length + f.phase * 1.7);
        delta = delta + out * (hump * w * wave / std::sqrt(dot(out, out) + 0.04));

        // Crumple zones give, the cabin holds; the nearer its limit, the less
        // a hit still moves it, without ever meeting a hard stop.
        const double end = std::clamp((std::fabs(o.z) / params.half_length - 0.35) / 0.55, 0.0, 1.0);
        const double limit = params.cabin_limit + (params.end_limit - params.cabin_limit) * end * end * (3.0 - 2.0 * end);
        const V before = c - o;
        const double room = std::max(0.0, limit - length(before));
        const double wanted = length(delta);
        if (wanted > 1e-9) {
            delta = delta * (room / std::sqrt(room * room + wanted * wanted));
        }
        V offset = before + delta;
        const double off_len = length(offset);
        if (off_len > limit) {
            offset = offset * (limit / off_len);
        }
        const V next = o + offset;
        moved_most = std::max(moved_most, length(next - c));
        vertices[i] = to_f(next);
    }
    return moved_most;
}

namespace {

// Where a place along a face falls among its strips, 0..4.
double strip_at(double along, double half) {
    return std::clamp((along / (half * 0.95) + 1.0) * 0.5 * (kFitStrips - 1.0), 0.0, kFitStrips - 1.0);
}

double fit_at(const OutlineFit& fit, std::size_t face, double strip) {
    const std::size_t low = std::min(static_cast<std::size_t>(strip), kFitStrips - 2);
    const double a = fit[face * kFitStrips + low];
    const double b = fit[face * kFitStrips + low + 1];
    return a + (b - a) * (strip - static_cast<double>(low));
}

constexpr double kLeastDrawn = 0.02;  // m; less than this isn't worth fitting
constexpr double kMostGrown = 1.6;    // times a dent that's drawn too shallow is deepened

// A displacement along one axis times its strip's share. Only metal pushed in is
// deepened, and only as deep as the strip goes: a strip's outermost point can stay
// too shallow fit after fit, and the rest would grow by the same factor each time.
double fitted(double moved, double undamaged, double share, double depth) {
    if (share <= 1.0) {
        return moved * share;
    }
    if (moved * undamaged >= 0.0) {
        return moved;
    }
    const double far = std::fabs(moved);
    return std::copysign(std::max(far, std::min(far * share, depth)), moved);
}

}  // namespace

OutlineFit fit_outline(const Float3* vertices, const Float3* original, std::size_t count, const OutlineFit& dents,
                       double half_length, double half_width, double slack) {
    OutlineFit fit;
    fit.fill(1.0);
    // How far out the bodywork reaches in each strip, before and now.
    OutlineFit before, now;
    before.fill(-1e9);
    now.fill(-1e9);
    for (std::size_t i = 0; i < count; ++i) {
        const Float3& o = original[i];
        const Float3& v = vertices[i];
        const auto x_strip = static_cast<std::size_t>(std::lround(strip_at(o.x, half_width)));
        const auto z_strip = static_cast<std::size_t>(std::lround(strip_at(o.z, half_length)));
        const std::array<std::array<double, 2>, kFitFaces> reach{{{-o.z, -v.z}, {o.z, v.z}, {-o.x, -v.x}, {o.x, v.x}}};
        for (std::size_t face = 0; face < kFitFaces; ++face) {
            const std::size_t strip = face * kFitStrips + (face < 2 ? x_strip : z_strip);
            before[strip] = std::max(before[strip], reach[face][0]);
            now[strip] = std::max(now[strip], reach[face][1]);
        }
    }
    for (std::size_t strip = 0; strip < fit.size(); ++strip) {
        const double drawn = before[strip] - now[strip];
        if (drawn > kLeastDrawn && std::isfinite(dents[strip])) {
            const double wanted = std::max(0.0, dents[strip]) + std::min(slack, drawn);
            fit[strip] = std::min(wanted / drawn, kMostGrown);
        }
    }
    return fit;
}

void apply_fit(Float3* vertices, const Float3* original, std::size_t count, const OutlineFit& fit,
               const OutlineFit& depths, double half_length, double half_width) {
    for (std::size_t i = 0; i < count; ++i) {
        const V o = to_v(original[i]);
        V moved = to_v(vertices[i]) - o;
        if (length(moved) < 1e-5) {
            continue;
        }
        const double t = std::clamp((std::fabs(o.z) / half_length - 0.3) / 0.4, 0.0, 1.0);
        const double ends = t * t * (3.0 - 2.0 * t);
        const double sides = std::clamp(std::fabs(o.x) / half_width, 0.0, 1.0);
        const std::size_t end_face = o.z < 0.0 ? 0 : 1, side_face = o.x < 0.0 ? 2 : 3;
        const double across = strip_at(o.x, half_width), along = strip_at(o.z, half_length);
        const double end = 1.0 + (fit_at(fit, end_face, across) - 1.0) * ends;
        const double side = 1.0 + (fit_at(fit, side_face, along) - 1.0) * sides;
        moved.z = fitted(moved.z, o.z, end, fit_at(depths, end_face, across));
        // Metal that bulges out does so because the end was pushed in.
        moved.x = moved.x * o.x < 0.0 ? fitted(moved.x, o.x, side, fit_at(depths, side_face, along))
                                      : moved.x * std::min(end, 1.0);
        moved.y *= std::min({end, side, 1.0});
        vertices[i] = to_f(o + moved);
    }
}

std::size_t hold_near(Float3* vertices, const Float3* original, std::size_t count, double most) {
    std::size_t strays = 0;
    for (std::size_t i = 0; i < count; ++i) {
        const V o = to_v(original[i]);
        const V moved = to_v(vertices[i]) - o;
        const double far2 = dot(moved, moved);
        if (far2 <= most * most) {  // false for what isn't a number, too
            continue;
        }
        vertices[i] = std::isfinite(far2) ? to_f(o + moved * (0.999 * most / std::sqrt(far2))) : original[i];
        ++strays;
    }
    return strays;
}

void compute_normals(const Float3* vertices, std::size_t vertex_count, const int* indices,
                     std::size_t index_count, bool clockwise, Float3* normals) {
    for (std::size_t i = 0; i < vertex_count; ++i) {
        normals[i] = Float3{};
    }
    const std::size_t tris = (indices != nullptr ? index_count : vertex_count) / 3;
    for (std::size_t t = 0; t < tris; ++t) {
        std::size_t a = t * 3, b = t * 3 + 1, c = t * 3 + 2;
        if (indices != nullptr) {
            a = static_cast<std::size_t>(indices[t * 3]);
            b = static_cast<std::size_t>(indices[t * 3 + 1]);
            c = static_cast<std::size_t>(indices[t * 3 + 2]);
        }
        if (a >= vertex_count || b >= vertex_count || c >= vertex_count) {
            continue;
        }
        const V pa = to_v(vertices[a]), pb = to_v(vertices[b]), pc = to_v(vertices[c]);
        V n = cross(pb - pa, pc - pa);  // area-weighted
        if (clockwise) {
            n = n * -1.0;
        }
        for (std::size_t k : {a, b, c}) {
            normals[k] = to_f(to_v(normals[k]) + n);
        }
    }
    for (std::size_t i = 0; i < vertex_count; ++i) {
        normals[i] = to_f(normalized(to_v(normals[i]), V{0.0, 1.0, 0.0}));
    }
}

void apply_scrape(float* scrape, const Float3* vertices, const Float3* normals, std::size_t count,
                  const ScrapeHit& hit) {
    const V point = to_v(hit.point);
    const V push = normalized(to_v(hit.direction), V{1.0, 0.0, 0.0});
    // The rub runs level and across the push: along the side for a side
    // contact, across the nose for a frontal one; a roof contact rubs
    // lengthwise.
    const V along = normalized(cross(push, V{0.0, 1.0, 0.0}), V{0.0, 0.0, 1.0});
    const V across = normalized(cross(along, push), V{0.0, 1.0, 0.0});
    const double half_length = std::max(0.05, hit.length);
    const double half_width = std::max(0.02, hit.width);
    const double amount = std::clamp(hit.amount, 0.0, 1.0);
    for (std::size_t i = 0; i < count; ++i) {
        const V d = to_v(vertices[i]) - point;
        const double a = dot(d, along) / half_length;
        const double b = dot(d, across) / half_width;
        const double c = dot(d, push) / 0.3;  // depth into the car
        const double r2 = a * a + b * b + c * c;
        if (r2 > 9.0) {
            continue;
        }
        // Only skin that faces the thing it rubbed against.
        const double facing = -dot(to_v(normals[i]), push);
        if (facing <= 0.15) {
            continue;
        }
        const double face_w = std::min(1.0, (facing - 0.15) / 0.35);
        const double w = amount * face_w * std::exp(-2.0 * a * a - 2.0 * b * b - c * c);
        scrape[i] = std::max(scrape[i], static_cast<float>(w));
    }
}

void pack_damage_mask(const Float3* normals, const Float3* original_normals, const float* scrape,
                      std::size_t count, double bend_scale, std::uint8_t* rgba) {
    const double inv = 1.0 / std::max(1e-3, bend_scale);
    for (std::size_t i = 0; i < count; ++i) {
        // Most of a car is untouched by any one hit: don't work out its angle.
        double bend = 0.0;
        if (normals[i].x != original_normals[i].x || normals[i].y != original_normals[i].y ||
            normals[i].z != original_normals[i].z) {
            const V n = normalized(to_v(normals[i]), V{0.0, 1.0, 0.0});
            const V o = normalized(to_v(original_normals[i]), V{0.0, 1.0, 0.0});
            bend = std::clamp(std::acos(std::clamp(dot(n, o), -1.0, 1.0)) * inv, 0.0, 1.0);
        }
        const double wear = scrape != nullptr ? std::clamp(static_cast<double>(scrape[i]), 0.0, 1.0) : 0.0;
        rgba[i * 4] = static_cast<std::uint8_t>(std::lround(bend * 255.0));
        rgba[i * 4 + 1] = static_cast<std::uint8_t>(std::lround(wear * 255.0));
        rgba[i * 4 + 2] = 0;
        rgba[i * 4 + 3] = 0;
    }
}

}  // namespace dh::damage
