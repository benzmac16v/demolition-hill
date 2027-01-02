// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/damage/top_crush.hpp"

#include <algorithm>
#include <cmath>

namespace dh::damage {

namespace {

constexpr double kRoofStands = 0.24;   // m above the hood and trunk from which it's roof
constexpr double kTakesUp = 0.01;      // m over which a column takes up its load
constexpr double kLeastUpright = 0.25; // leaning on a side steeper than this folds no column

constexpr double kPostsGive = 0.35;

}  // namespace

void TopCrush::place(const TopParams& params, int column, double& x, double& z) {
    x = ((column % kTopAcross) / (kTopAcross - 1.0) * 2.0 - 1.0) * params.half_width * 0.97;
    z = ((column / kTopAcross) / (kTopAlong - 1.0) * 2.0 - 1.0) * params.half_length * 0.985;
}

void TopCrush::build(const TopParams& params, const TopGrid& heights, bool caged) {
    params_ = params;
    caged_ = caged;
    crushed_.fill(0.0);
    area_ = 4.0 * params.half_width * params.half_length / kTopColumns;
    // The hood is the lowest of it that isn't an edge; what stands well above is roof.
    double deck = 0.0;
    int counted = 0;
    for (const int row : {3, 4, 5}) {
        for (int i = 2; i < kTopAcross - 2; ++i) {
            const double h = heights[at(row * kTopAcross + i)];
            if (std::isfinite(h) && h > params.underside) {
                deck += h;
                ++counted;
            }
        }
    }
    deck = counted > 0 ? deck / counted : 0.3;
    for (int column = 0; column < kTopColumns; ++column) {
        const std::size_t i = at(column);
        double h = heights[i];
        if (!std::isfinite(h) || h < params.underside) {
            h = params.underside;
        }
        original_[i] = h;
        roof_[i] = h > deck + kRoofStands;
        double depth = column / kTopAcross < kTopAlong / 2 ? params.hood_depth : params.trunk_depth;
        if (roof_[i]) {
            depth = caged ? params.cage_depth : std::max(h - deck - params.roof_kept, 0.05);
        }
        room_[i] = std::clamp(depth, 0.0, std::max(h - params.underside - 0.1, 0.0));
    }
    built_ = true;
}

double TopCrush::roof_drop() const {
    double sum = 0.0;
    int count = 0;
    for (std::size_t i = 0; i < roof_.size(); ++i) {
        if (roof_[i]) {
            sum += crushed_[i];
            ++count;
        }
    }
    return count > 0 ? sum / count : 0.0;
}

double TopCrush::deepest() const {
    return *std::max_element(crushed_.begin(), crushed_.end());
}

double TopCrush::holds(int column, double crush) const {
    const std::size_t i = at(column);
    double yield = params_.panel_yield, stiffness = params_.panel_stiffness;
    if (roof_[i]) {
        const double cage = caged_ ? params_.caged : 1.0;
        yield = params_.roof_yield * cage;
        stiffness = params_.roof_stiffness * cage;
    }
    const double used = room_[i] > 1e-6 ? crush / room_[i] : 1.0;
    const double packed = std::clamp((used - params_.packed_from) / (1.0 - params_.packed_from), 0.0, 1.0);
    return area_ * (yield + stiffness * crush) * (1.0 + (params_.packed_force - 1.0) * packed * packed);
}

TopCrush::Lean TopCrush::lean_on(int column, const TopWheel& wheel, const Crumple& outline) const {
    Lean out;
    double x = 0.0, z = 0.0;
    place(params_, column, x, z);
    // Dented sides have drawn the metal in with them.
    z = z < 0.0 ? std::max(z, -params_.half_length + outline.dent_at(kFaceFront, x))
                : std::min(z, params_.half_length - outline.dent_at(kFaceRear, x));
    x = x < 0.0 ? std::max(x, -params_.half_width + outline.dent_at(kFaceLeft, z))
                : std::min(x, params_.half_width - outline.dent_at(kFaceRight, z));
    const double top = height(column);
    if (top <= params_.underside) {
        return out;
    }
    // The nearest a column comes to the hub is beside it, if it stands taller.
    const double y = std::clamp(wheel.y, params_.underside, top);
    const double dx = x - wheel.x, dy = y - wheel.y, dz = z - wheel.z;
    const double aside = dx * wheel.ax + dy * wheel.ay + dz * wheel.az;
    if (std::fabs(aside) > wheel.half_width) {
        return out;
    }
    const double rx = dx - aside * wheel.ax, ry = dy - aside * wheel.ay, rz = dz - aside * wheel.az;
    const double away = std::sqrt(rx * rx + ry * ry + rz * rz);
    if (away >= wheel.radius || away < 1e-4) {
        return out;
    }
    return {wheel.radius - away, -rx / away, -ry / away, -rz / away, x, y, z};
}

TopTouch TopCrush::touch(const TopWheel& wheel, const Crumple& outline) const {
    TopTouch out;
    if (!built_) {
        return out;
    }
    const double reach = wheel.radius + wheel.half_width;
    if (std::fabs(wheel.x) > params_.half_width + reach || std::fabs(wheel.z) > params_.half_length + reach) {
        return out;
    }
    double weight = 0.0, nx = 0.0, ny = 0.0, nz = 0.0, px = 0.0, py = 0.0, pz = 0.0;
    for (int column = 0; column < kTopColumns; ++column) {
        const Lean lean = lean_on(column, wheel, outline);
        if (lean.squash <= 0.0) {
            continue;
        }
        out.squash = std::max(out.squash, lean.squash);
        const double w = lean.squash * lean.squash;
        weight += w;
        nx += lean.nx * w;
        ny += lean.ny * w;
        nz += lean.nz * w;
        px += lean.px * w;
        py += lean.py * w;
        pz += lean.pz * w;
    }
    const double size = std::sqrt(nx * nx + ny * ny + nz * nz);
    if (!(weight > 0.0) || size < 1e-3 * weight) {
        return {};
    }
    out.nx = nx / size;
    out.ny = ny / size;
    out.nz = nz / size;
    out.px = px / weight;
    out.py = py / weight;
    out.pz = pz / weight;
    return out;
}

// A sheet doesn't come down in a hole: what's beside it is dragged along.
void TopCrush::pull_along() {
    const double across = params_.half_width * 2.0 / (kTopAcross - 1), along = params_.half_length * 2.0 / (kTopAlong - 1);
    const auto pull = [&](int column, int by, double away) {
        if (is_roof(column) != is_roof(by)) {
            return;
        }
        const double slope = is_roof(column) ? params_.roof_pulls : params_.panel_pulls;
        double& c = crushed_[at(column)];
        c = std::max(c, std::min(crushed(by) - slope * away, room(column)));
    };
    for (int column = 0; column < kTopColumns; ++column) {
        if (column % kTopAcross > 0) pull(column, column - 1, across);
        if (column >= kTopAcross) pull(column, column - kTopAcross, along);
    }
    for (int column = kTopColumns - 1; column >= 0; --column) {
        if (column % kTopAcross < kTopAcross - 1) pull(column, column + 1, across);
        if (column < kTopColumns - kTopAcross) pull(column, column + kTopAcross, along);
    }
}

TopPressed TopCrush::press(const TopWheel& wheel, const Crumple& outline, double force, double dt) {
    TopPressed out;
    if (!built_ || !(force > 0.0) || !std::isfinite(force) || !(dt > 0.0)) {
        return out;
    }
    std::array<Lean, kTopColumns> leans;
    double most = 0.0;
    for (int column = 0; column < kTopColumns; ++column) {
        leans[at(column)] = lean_on(column, wheel, outline);
        most = std::max(most, leans[at(column)].squash);
    }
    if (most <= 0.0) {
        return out;
    }
    // Where the tread comes to rest: as deep as the columns it has met by then
    // hold it, going by how upright each one stands under it.
    const auto upright = [&](int column) {
        // Roof posts fold down even when they're only leaned on from the side.
        const double ny = leans[at(column)].ny;
        return is_roof(column) ? std::max(ny, kPostsGive) : ny;
    };
    const auto pushed = [&](int column, double rest) {
        const Lean& lean = leans[at(column)];
        const double ny = upright(column);
        return lean.squash > rest && ny > kLeastUpright ? (lean.squash - rest) / ny : 0.0;
    };
    const auto carried = [&](double rest) {
        double sum = 0.0;
        for (int column = 0; column < kTopColumns; ++column) {
            const double down = pushed(column, rest);
            if (down > 0.0) {
                const double crush = std::min(crushed(column) + down, room(column));
                sum += holds(column, crush) * std::min(down / kTakesUp, 1.0) * upright(column);
            }
        }
        return sum;
    };
    double high = most, low = std::max(0.0, most - params_.fastest * dt);
    for (int i = 0; i < 14; ++i) {
        const double half = 0.5 * (high + low);
        (carried(half) >= force ? low : high) = half;
    }
    for (int column = 0; column < kTopColumns; ++column) {
        // What the column took up by bending springs back.
        const double down = std::min(pushed(column, high) - kTakesUp, room(column) - crushed(column));
        if (down <= 0.0) {
            continue;
        }
        crushed_[at(column)] += down;
        const double volume = down * area_;
        double x = 0.0, z = 0.0;
        place(params_, column, x, z);
        (is_roof(column) ? out.cabin : (z < 0.0 ? out.front : out.rear)) += volume;
        out.x += x * volume;
        out.y += height(column) * volume;
        out.z += z * volume;
    }
    if (out.total() > 0.0) {
        pull_along();
        out.x /= out.total();
        out.y /= out.total();
        out.z /= out.total();
    }
    return out;
}

std::array<std::uint8_t, kTopColumns> TopCrush::pack() const {
    std::array<std::uint8_t, kTopColumns> bytes{};
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        bytes[i] = room_[i] > 1e-6 ? static_cast<std::uint8_t>(std::lround(std::clamp(crushed_[i] / room_[i], 0.0, 1.0) * 255.0)) : 0;
    }
    return bytes;
}

void TopCrush::unpack(const std::array<std::uint8_t, kTopColumns>& bytes) {
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        crushed_[i] = std::max(crushed_[i], room_[i] * bytes[i] / 255.0);
    }
}

void raise_to(const TopParams& params, const Float3* corners, std::size_t count, TopGrid& heights) {
    const double across = params.half_width * 0.97, along = params.half_length * 0.985;
    for (std::size_t t = 0; t + 2 < count; t += 3) {
        const Float3 &a = corners[t], &b = corners[t + 1], &c = corners[t + 2];
        const double area = (static_cast<double>(b.x) - a.x) * (static_cast<double>(c.z) - a.z) -
                            (static_cast<double>(c.x) - a.x) * (static_cast<double>(b.z) - a.z);
        if (!std::isfinite(area) || std::fabs(area) < 1e-9) {
            continue;  // upright, or nothing
        }
        const auto index = [](double at, double half, int steps) { return (at / half + 1.0) * 0.5 * (steps - 1); };
        const auto [x0, x1] = std::minmax({a.x, b.x, c.x});
        const auto [z0, z1] = std::minmax({a.z, b.z, c.z});
        const int i0 = std::max(0, static_cast<int>(std::ceil(std::max(index(x0, across, kTopAcross), 0.0))));
        const int i1 = static_cast<int>(std::floor(std::min(index(x1, across, kTopAcross), kTopAcross - 1.0)));
        const int j0 = std::max(0, static_cast<int>(std::ceil(std::max(index(z0, along, kTopAlong), 0.0))));
        const int j1 = static_cast<int>(std::floor(std::min(index(z1, along, kTopAlong), kTopAlong - 1.0)));
        for (int j = j0; j <= j1; ++j) {
            for (int i = i0; i <= i1; ++i) {
                double x = 0.0, z = 0.0;
                TopCrush::place(params, j * kTopAcross + i, x, z);
                const double v = ((x - a.x) * (static_cast<double>(c.z) - a.z) - (static_cast<double>(c.x) - a.x) * (z - a.z)) / area;
                const double w = ((static_cast<double>(b.x) - a.x) * (z - a.z) - (x - a.x) * (static_cast<double>(b.z) - a.z)) / area;
                if (v < -1e-6 || w < -1e-6 || v + w > 1.0 + 1e-6) {
                    continue;
                }
                double& h = heights[static_cast<std::size_t>(j * kTopAcross + i)];
                h = std::max(h, a.y + v * (static_cast<double>(b.y) - a.y) + w * (static_cast<double>(c.y) - a.y));
            }
        }
    }
}

std::size_t flatten(const TopParams& params, const TopGrid& original, const TopGrid& room, const TopGrid& from,
                    const TopGrid& to, Float3* points, std::size_t count) {
    constexpr double kLeft = 0.04;     // m of it that are always left standing
    constexpr double kBuckles = 0.22;  // m sideways for every metre down
    std::size_t moved = 0;
    for (std::size_t n = 0; n < count; ++n) {
        Float3& p = points[n];
        const double u = std::clamp((p.x / (params.half_width * 0.97) + 1.0) * 0.5 * (kTopAcross - 1), 0.0, kTopAcross - 1.0);
        const double v = std::clamp((p.z / (params.half_length * 0.985) + 1.0) * 0.5 * (kTopAlong - 1), 0.0, kTopAlong - 1.0);
        const int i = std::min(static_cast<int>(u), kTopAcross - 2), j = std::min(static_cast<int>(v), kTopAlong - 2);
        const double fu = u - i, fv = v - j;
        const auto at = [&](const TopGrid& grid) {
            const auto g = [&](int across, int along) { return grid[static_cast<std::size_t>(along * kTopAcross + across)]; };
            return (g(i, j) * (1.0 - fu) + g(i + 1, j) * fu) * (1.0 - fv) + (g(i, j + 1) * (1.0 - fu) + g(i + 1, j + 1) * fu) * fv;
        };
        const double was = at(from), now = at(to);
        if (!(now - was > 1e-5)) {
            continue;
        }
        const double top = at(original);
        const double low = top - at(room) - kLeft;
        if (p.y <= low) {
            continue;
        }
        const double before = std::max(top - was - low, kLeft), after = std::max(top - now - low, kLeft * 0.5);
        const double share = std::min((p.y - low) / before, 1.0);
        // What stands above the sheet (a light bar) just comes down with it.
        const double y = p.y - low > before ? p.y - (before - after) : low + (p.y - low) * after / before;
        // Half way up is where posts and glass give.
        const double bulge = 4.0 * share * (1.0 - share) * kBuckles * (now - was);
        const double wave = std::sin(p.z * 7.3 + p.x * 3.1) + 0.5 * std::sin(p.z * 15.7 - p.x * 9.0);
        p.x += static_cast<float>(bulge * (0.5 * wave + (p.x < 0.0F ? -0.8 : 0.8)));
        p.z += static_cast<float>(bulge * 0.6 * std::sin(p.x * 8.9 + p.z * 4.7));
        p.y = static_cast<float>(y);
        ++moved;
    }
    return moved;
}

}  // namespace dh::damage
