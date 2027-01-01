// SPDX-License-Identifier: GPL-3.0-or-later
#include "dh/track/ground_cover.hpp"

#include <algorithm>
#include <cmath>
#include <map>
#include <utility>

namespace dh::track {

namespace {

constexpr double kTau = 6.28318530717958647693;
constexpr double kFarPerM2 = 15.0;
constexpr double kWeedsPerM2 = 0.35;
// Real blades between the cards, where a camera can get close: along the walls.
constexpr double kNearPerM2 = 2.5;
constexpr double kNearStrip = 11.0;
// Where nobody mows: tall tufts gone to seed.
constexpr double kRoughPerM2 = 1.1;
constexpr double kDocksPerM2 = 0.3;
// From here on the belt outside gets sparse.
constexpr double kBeltThins = 14.0;
// How worn the infield, the bank behind the walls and the fields beyond are;
// the same as in the materials (see PhotoGround).
constexpr double kInfieldWorn = 0.3;
constexpr double kBankWorn = 0.24;
constexpr double kFieldWorn = 0.62;

double lerp(double a, double b, double t) { return a + (b - a) * t; }

double smoothstep(double from, double to, double x) {
    const double t = std::clamp((x - from) / (to - from), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

struct Tint {
    double r = 1.0;
    double g = 1.0;
    double b = 1.0;
    void by(double red, double green, double blue) {
        r *= red;
        g *= green;
        b *= blue;
    }
};

// A plant at (x, y, z) turned by `turn`, `wide` and `tall` times its size.
void add(std::vector<float>& plants, double x, double y, double z, double turn, double wide, double tall,
         const Tint& tint, double dry) {
    const double c = std::cos(turn) * wide;
    const double s = std::sin(turn) * wide;
    for (const double value : {c, 0.0, s, x, 0.0, tall, 0.0, y, -s, 0.0, c, z, tint.r, tint.g, tint.b, dry}) {
        plants.push_back(static_cast<float>(value));
    }
}

}  // namespace

double Chances::next() {
    state_ += 0x9e3779b97f4a7c15ULL;  // splitmix64
    std::uint64_t z = state_;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return static_cast<double>((z ^ (z >> 31)) >> 11) * 0x1.0p-53;
}

bool GroundCover::set_noise(const std::uint8_t* pixels, std::size_t count) {
    if (count != static_cast<std::size_t>(kNoiseSize) * kNoiseSize) {
        return false;
    }
    noise_.resize(count);
    std::transform(pixels, pixels + count, noise_.begin(), [](std::uint8_t v) { return static_cast<float>(v) / 255.0f; });
    return true;
}

void GroundCover::set_track(const TrackPath& path, double reach) {
    path_ = path;
    reach_ = reach;
}

bool GroundCover::set_trodden(const std::uint8_t* rgb, std::size_t count, int across, int down, double x, double z,
                              double pixel) {
    if (across <= 0 || down <= 0 || !(pixel > 0.0) ||
        count < static_cast<std::size_t>(across) * static_cast<std::size_t>(down) * 3) {
        return false;
    }
    plan_.assign(rgb, rgb + static_cast<std::size_t>(across) * static_cast<std::size_t>(down) * 3);
    across_ = across;
    down_ = down;
    plan_x_ = x;
    plan_z_ = z;
    pixel_ = pixel;
    return true;
}

double GroundCover::noise(double u, double v) const {
    if (noise_.empty()) {
        return 0.5;
    }
    const auto x = static_cast<std::int64_t>(std::floor(u * kNoiseSize)) & (kNoiseSize - 1);
    const auto y = static_cast<std::int64_t>(std::floor(v * kNoiseSize)) & (kNoiseSize - 1);
    return noise_[static_cast<std::size_t>(y * kNoiseSize + x)];
}

// The same sums as ground_photo.gdshader.
double GroundCover::wear(double x, double z, double worn) const {
    const double macro = noise(x * 0.009, z * 0.009);
    const double middling = noise(x * 0.037 + 0.5, z * 0.037 + 0.2);
    const double small = noise(x * 0.15 + 0.2, z * 0.15 + 0.9);
    const double path = noise(x * 0.0045 + 0.7, z * 0.0045 + 0.1);
    const double trampled = smoothstep(0.035, 0.008, std::abs(path - 0.5)) * 0.42;
    return worn + trampled + (macro - 0.5) * 1.1 + (middling - 0.5) * 0.7 + (small - 0.5) * 0.35;
}

// Along the walls, where a mower can't get, and in patches further off.
double GroundCover::unmown(double x, double z, double beyond) const {
    const double ragged = noise(x * 0.11, z * 0.11);
    const double patchy = smoothstep(0.555, 0.585, noise(x * 0.0135 + 0.15, z * 0.0135 + 0.45) + (ragged - 0.5) * 0.05);
    return std::clamp(patchy * smoothstep(0.3, 0.6, ragged) + smoothstep(1.3, 0.35, beyond) * (0.35 + ragged), 0.0, 1.0);
}

// Nettles in beds along the walls and in rough corners, docks where the ground
// has been opened, and sorrel in mats in the thin turf.
GroundCover::Kind GroundCover::herb(double x, double z, double worn, double beyond, double wild, double chance) const {
    const double bed = smoothstep(0.5, 0.6, noise(x * 0.083 + 0.9, z * 0.083 + 0.2));
    const double nettles =
        0.17 * bed * smoothstep(0.35, 0.8, wild) * (1.0 - smoothstep(0.5, 0.8, worn)) * smoothstep(0.1, 0.25, beyond);
    const double docks = 0.045 * smoothstep(0.3, 0.55, worn) + 0.012 * wild;
    const double mat = smoothstep(0.58, 0.66, noise(x * 0.19 + 0.4, z * 0.19 + 0.7));
    const double sorrel = 0.24 * mat * (1.0 - wild) * smoothstep(0.1, 0.3, worn) * (1.0 - smoothstep(0.7, 0.9, worn));
    if (chance < nettles) {
        return kNettles;
    }
    if (chance < nettles + docks) {
        return kDock;
    }
    return chance < nettles + docks + sorrel ? kSorrel : kKinds;
}

// How worn it is for a tuft that spreads some way round (x, z).
double GroundCover::trodden(double x, double z) const {
    constexpr double kSpread = 0.34;
    constexpr std::array<std::pair<double, double>, 5> kRound{
        {{0.0, 0.0}, {kSpread, 0.0}, {-kSpread, 0.0}, {0.0, kSpread}, {0.0, -kSpread}}};
    double most = 0.0;
    for (const auto& [dx, dz] : kRound) {
        const double column = std::floor((x + dx - plan_x_) / pixel_);
        const double row = std::floor((z + dz - plan_z_) / pixel_);
        if (column < 0.0 || row < 0.0 || column >= across_ || row >= down_) {
            continue;
        }
        const std::uint8_t* rgb =
            &plan_[(static_cast<std::size_t>(row) * static_cast<std::size_t>(across_) + static_cast<std::size_t>(column)) * 3];
        most = std::max(most, (rgb[0] * 0.9 + rgb[1] * 0.5 + rgb[2]) / 255.0);
    }
    return most;
}

// The stripes a mower leaves going up and down the infield; the same as in
// ground_photo.gdshader.
double GroundCover::mown(double z, double x) const {
    const double way = z + (noise(x * 0.006, z * 0.006) - 0.5) * 9.0;
    return lerp(0.9, 1.08, smoothstep(-0.25, 0.25, std::sin(way * kTau / 5.2)));
}

GroundCover::Place GroundCover::place(double x, double z) const {
    Place found;
    found.spot = path_.locate(x, z);
    found.beyond = std::abs(found.spot.lateral) - reach_;
    found.infield = found.beyond >= 0.0 && path_.encloses(x, z);
    return found;
}

std::optional<GroundCover::Root> GroundCover::root(double x, double z, double chance) const {
    return root_at(place(x, z), x, z, chance);
}

std::optional<GroundCover::Root> GroundCover::root_at(const Place& place, double x, double z, double chance) const {
    if (place.beyond < 0.12) {
        return std::nullopt;
    }
    if (place.infield) {
        double worn = wear(x, z, kInfieldWorn);
        // The clay thrown over the wall keeps a ragged strip behind it bare; the
        // same as in ground_photo.gdshader.
        const double small = noise(x * 0.15 + 0.2, z * 0.15 + 0.9);
        worn += smoothstep(4.5, 0.3, place.beyond + (small - 0.5) * 5.0) * 0.5;
        worn += trodden(x, z);
        // Nothing drives or mows right along the wall.
        return Root{0.02, std::min(worn, lerp(0.45, worn, smoothstep(0.35, 0.8, place.beyond)))};
    }
    if (chance < smoothstep(kBeltThins, kBelt, place.beyond)) {
        return std::nullopt;  // ever sparser, so there's no line where it ends
    }
    const Point ground = path_.point(place.spot.along, place.spot.lateral);
    if (std::hypot(ground.x - x, ground.z - z) > 0.5) {
        return std::nullopt;  // nearer to another stretch of the lap
    }
    const double height = path_.height(place.spot.along, place.spot.lateral);
    return Root{height, wear(x, z, height > 0.03 ? kBankWorn : kFieldWorn)};
}

void GroundCover::grow_piece(double left, double top, double size, bool snowy,
                             std::array<std::vector<float>, kKinds>& found) const {
    // From its place, so a piece comes out the same whichever others there are.
    Chances chances(key(static_cast<int>(std::floor(left * 16.0)), static_cast<int>(std::floor(top * 16.0))));
    const double middle_x = left + size * 0.5;
    const double middle_z = top + size * 0.5;
    const auto count = static_cast<int>(size * size * kFarPerM2);
    for (int i = 0; i < count; ++i) {
        const double x = left + chances.next() * size;
        const double z = top + chances.next() * size;
        const Place here = place(x, z);
        const auto root = root_at(here, x, z, chances.next());
        if (!root) {
            continue;
        }
        const double y = root->height;
        const double worn = root->worn;
        if (chances.next() > 1.0 - smoothstep(0.3, 0.95, worn)) {
            continue;
        }
        if (snowy) {
            if (chances.next() > lerp(0.005, 0.07, smoothstep(0.45, 0.75, noise(x * 0.05, z * 0.05)))) {
                continue;
            }
            const double bright = chances.between(0.88, 1.1) * 0.62;  // last summer's, wet through
            const double wide = chances.between(0.45, 1.15) * lerp(1.1, 0.7, std::clamp(worn, 0.0, 1.0));
            const Tint tint{bright * chances.between(0.9, 1.12), bright, bright * 1.3};
            add(found[kNear], x - middle_x, y, z - middle_z, chances.next() * kTau, wide, wide, tint, 1.0);
            continue;
        }
        double dry = std::clamp(worn * 1.1 + chances.between(-0.12, 0.16), 0.0, 1.0);
        const double bright = chances.between(0.88, 1.1);
        Tint tint{bright * chances.between(0.9, 1.12), bright, bright * 0.9};
        double wide = chances.between(0.45, 1.15) * lerp(1.1, 0.7, std::clamp(worn, 0.0, 1.0));
        // In tussocks, lusher here and yellower there.
        wide *= lerp(0.5, 1.5, smoothstep(0.3, 0.7, noise(x * 0.24, z * 0.24)));
        const double lush = smoothstep(0.36, 0.64, noise(x * 0.021 + 0.6, z * 0.021 + 0.3));
        tint.by(lerp(1.16, 0.78, lush), lerp(1.06, 0.88, lush), lerp(0.9, 0.85, lush));
        const double wild = unmown(x, z, here.beyond);
        if (here.infield) {
            const double shade = lerp(mown(z, x), 1.0, std::min(1.0, wild * 2.0));
            tint.by(shade, shade, shade);
        }
        // Each clump its own kind of grass: bluish, yellow-green, or brown with
        // seed.
        const double kind = noise(x * 0.47 + 0.3, z * 0.47 + 0.8);
        const double yellow = smoothstep(0.38, 0.62, kind);
        tint.by(lerp(0.8, 1.1, yellow), lerp(0.95, 1.02, yellow), lerp(1.1, 0.76, yellow));
        dry = std::clamp(dry + 0.45 * smoothstep(0.62, 0.74, kind) + 0.15 * wild, 0.0, 1.0);
        wide *= 1.0 + 0.75 * wild;
        const bool open = covered_.count(key(static_cast<int>(std::floor(x * 2.0)), static_cast<int>(std::floor(z * 2.0)))) == 0;
        if (chances.next() < kDocksPerM2 / kFarPerM2 * (0.1 + wild) * (1.0 + 2.0 * smoothstep(0.5, 0.9, worn)) && open) {
            const double tall = chances.between(0.5, 1.2);
            const double browned = 0.35 * chances.next() * chances.next();
            add(found[kDocks], x, y, z, chances.next() * kTau, tall, tall, {bright * 1.05, bright, bright * 0.9}, browned);
        }
        const Kind weed = herb(x, z, worn, here.beyond, wild, chances.next());
        if (weed != kKinds && open) {
            const double tall = chances.between(0.65, 1.3) * (weed == kNettles ? 1.0 : weed == kDock ? 1.25 : 1.5);
            const double pale = chances.between(0.85, 1.12);
            // Flat to the ground where feet go, and each leaning its own way.
            const double high = tall * chances.between(0.8, 1.15);
            const double old = 0.5 * std::pow(chances.next(), 3.0);
            add(found[weed], x, y, z, chances.next() * kTau, tall, high, {pale * 0.88, pale, pale * 0.84}, old);
        }
        if (chances.next() < kRoughPerM2 / kFarPerM2 * wild) {
            const double high = chances.between(0.55, 1.25);
            add(found[kRough], x, y, z, chances.next() * kTau, high, high, tint,
                std::clamp(dry + chances.between(0.1, 0.65), 0.0, 1.0));
        }
        const double turn = chances.next() * kTau;
        add(found[kFar], x - middle_x, y, z - middle_z, turn, wide, wide, tint, dry);
        if (chances.next() < kNearPerM2 / kFarPerM2 && here.beyond < kNearStrip) {
            add(found[kNear], x - middle_x, y, z - middle_z, turn, wide, wide, tint, dry);
        }
        if (chances.next() < kWeedsPerM2 / kFarPerM2) {
            add(found[kWeeds], x, y, z, turn, wide, wide, {bright, bright, bright}, 0.0);
        }
    }
}

std::vector<GroundCover::Bed> GroundCover::grow(const Area& area, double piece, bool snowy) const {
    std::vector<Bed> beds;
    if (!(piece >= 1.0) || !std::isfinite(area.width) || !std::isfinite(area.depth)) {
        return beds;
    }
    // What grows too thinly for small pieces, by large one.
    std::map<std::array<int, 3>, std::vector<float>> thin;
    const auto columns = static_cast<int>(std::ceil(area.width / piece));
    const auto rows = static_cast<int>(std::ceil(area.depth / piece));
    for (int column = 0; column < columns; ++column) {
        for (int row = 0; row < rows; ++row) {
            const double left = area.x + column * piece;
            const double top = area.z + row * piece;
            const Place middle = place(left + piece * 0.5, top + piece * 0.5);
            if (middle.beyond > kBelt + piece && !middle.infield) {
                continue;
            }
            std::array<std::vector<float>, kKinds> found;
            grow_piece(left, top, piece, snowy, found);
            for (const Kind kind : {kNear, kFar}) {
                if (!found[kind].empty()) {
                    beds.push_back({kind, left + piece * 0.5, top + piece * 0.5, std::move(found[kind])});
                }
            }
            for (int kind = kRough; kind < kKinds; ++kind) {
                const std::vector<float>& plants = found[static_cast<std::size_t>(kind)];
                for (std::size_t i = 0; i < plants.size(); i += 16) {
                    const auto x = static_cast<int>(std::floor(plants[i + 3] / kThinPiece));
                    const auto z = static_cast<int>(std::floor(plants[i + 11] / kThinPiece));
                    std::vector<float>& bed = thin[{kind, x, z}];
                    const auto at = static_cast<std::ptrdiff_t>(i);
                    bed.insert(bed.end(), plants.begin() + at, plants.begin() + at + 16);
                    bed[bed.size() - 13] -= static_cast<float>((x + 0.5) * kThinPiece);
                    bed[bed.size() - 5] -= static_cast<float>((z + 0.5) * kThinPiece);
                }
            }
        }
    }
    for (auto& [where, plants] : thin) {
        beds.push_back({static_cast<Kind>(where[0]), (where[1] + 0.5) * kThinPiece, (where[2] + 0.5) * kThinPiece, std::move(plants)});
    }
    return beds;
}

}  // namespace dh::track
