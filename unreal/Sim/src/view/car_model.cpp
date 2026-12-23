// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/view/car_model.hpp"

#include <algorithm>
#include <utility>

#include "dh/net/snapshot_codec.hpp"

namespace dh::game {
namespace {

using Float3 = ModelPart::Float3;

constexpr std::uint32_t kMagic = 0x314D4844;  // "DHM1"
constexpr std::uint32_t kMaxParts = 1024;
constexpr std::uint32_t kMaxVertices = 1U << 20;
constexpr std::size_t kVertexBytes = 36;
constexpr std::size_t kIndexBytes = 4;

constexpr double kScrapeImpulse = 1200.0;  // N*s: lighter contacts don't mark the paint
constexpr double kScrapeWidth = 0.13;      // m
// How far (radians) a panel must bend for its paint to be fully cracked.
constexpr double kBendScale = 0.6;
// Lenses in the thick of a crash shatter and go dark.
constexpr double kLampBreaks = 0.45;

class ModelReader {
public:
    explicit ModelReader(const std::vector<std::uint8_t>& data) : in_(data.data(), data.size()) {}

    std::optional<std::vector<ModelPart>> read() {
        std::uint32_t magic = 0;
        std::uint32_t count = 0;
        if (!in_.u32(magic) || magic != kMagic || !in_.u32(count) || count > kMaxParts) {
            return std::nullopt;
        }
        std::vector<ModelPart> parts(count);
        const bool good = std::all_of(parts.begin(), parts.end(), [&](ModelPart& p) { return part(p); });
        return good && in_.remaining() == 0 ? std::optional(std::move(parts)) : std::nullopt;
    }

private:
    bool part(ModelPart& p) {
        std::uint8_t wheel = 0;
        std::uint32_t vertices = 0;
        std::uint32_t indices = 0;
        // Checking the size first means a broken count can't make us set
        // aside more memory than the file is big.
        if (!text(p.name) || !text(p.material) || !in_.u8(p.flags) || !in_.u8(wheel) || wheel > dh::vehicle::kWheelCount ||
            !in_.u32(vertices) || !in_.u32(indices) || vertices > kMaxVertices || indices > kMaxVertices * 6 || indices % 3 != 0 ||
            in_.remaining() < vertices * kVertexBytes + indices * kIndexBytes) {
            return false;
        }
        p.wheel = static_cast<int>(wheel) - 1;
        p.positions.resize(vertices);
        p.normals.resize(vertices);
        p.uvs.resize(vertices);
        p.colors.resize(vertices);
        for (std::size_t i = 0; i < vertices; ++i) {
            if (!float3(p.positions[i]) || !float3(p.normals[i]) || !number(p.uvs[i][0]) || !number(p.uvs[i][1])) {
                return false;
            }
            for (std::uint8_t& channel : p.colors[i]) {
                in_.u8(channel);
            }
        }
        for (std::uint32_t i = 0; i < indices; ++i) {
            std::uint32_t index = 0;
            in_.u32(index);
            if (index >= vertices) {
                return false;
            }
            p.indices.push_back(static_cast<int>(index));
        }
        return true;
    }
    bool text(std::string& out) {
        std::uint8_t size = 0;
        if (!in_.u8(size) || in_.remaining() < size) {
            return false;
        }
        for (int i = 0; i < size; ++i) {
            std::uint8_t c = 0;
            in_.u8(c);
            out.push_back(static_cast<char>(c));
        }
        return true;
    }
    bool number(float& v) { return in_.f32(v) && std::isfinite(v); }
    bool float3(Float3& v) { return number(v.x) && number(v.y) && number(v.z); }

    dh::net::ByteReader in_;
};

Float3 to_float3(const Vec3& v) {
    return {static_cast<float>(v.x), static_cast<float>(v.y), static_cast<float>(v.z)};
}

// A face of `corners`, counter-clockwise from the front, cut up finely enough
// to be dented.
void add_face(ModelPart& part, const std::array<Vec3, 4>& corners, int across, int along) {
    const Vec3 normal = (corners[1] - corners[0]).cross(corners[3] - corners[0]).normalized();
    const int first = static_cast<int>(part.positions.size());
    for (int j = 0; j <= along; ++j) {
        for (int i = 0; i <= across; ++i) {
            const double s = static_cast<double>(i) / across;
            const double t = static_cast<double>(j) / along;
            part.positions.push_back(to_float3(mix(mix(corners[0], corners[1], s), mix(corners[3], corners[2], s), t)));
            part.normals.push_back(to_float3(normal));
            part.uvs.push_back({static_cast<float>(s), static_cast<float>(t)});
            part.colors.push_back({255, 255, 255, 255});
        }
    }
    const int row = across + 1;
    for (int j = 0; j < along; ++j) {
        for (int i = 0; i < across; ++i) {
            const int a = first + j * row + i;
            part.indices.insert(part.indices.end(), {a, a + 1, a + row + 1, a, a + row + 1, a + row});
        }
    }
}

void add_box(ModelPart& part, const Vec3& half, const Transform& at) {
    const auto corner = [&](double x, double y, double z) { return at.apply({x * half.x, y * half.y, z * half.z}); };
    const auto cuts = [](double size) { return std::clamp(static_cast<int>(std::lround(size / 0.35)), 1, 20); };
    const int nx = cuts(half.x * 2.0);
    const int ny = cuts(half.y * 2.0);
    const int nz = cuts(half.z * 2.0);
    add_face(part, {corner(-1, 1, 1), corner(1, 1, 1), corner(1, 1, -1), corner(-1, 1, -1)}, nx, nz);      // top
    add_face(part, {corner(-1, -1, -1), corner(1, -1, -1), corner(1, -1, 1), corner(-1, -1, 1)}, nx, nz);  // bottom
    add_face(part, {corner(1, -1, 1), corner(1, -1, -1), corner(1, 1, -1), corner(1, 1, 1)}, nz, ny);      // right
    add_face(part, {corner(-1, -1, -1), corner(-1, -1, 1), corner(-1, 1, 1), corner(-1, 1, -1)}, nz, ny);  // left
    add_face(part, {corner(1, -1, -1), corner(-1, -1, -1), corner(-1, 1, -1), corner(1, 1, -1)}, nx, ny);  // front
    add_face(part, {corner(-1, -1, 1), corner(1, -1, 1), corner(1, 1, 1), corner(-1, 1, 1)}, nx, ny);      // back
}

// The box round a hull: near enough for a stand-in.
void add_shape(ModelPart& part, const ShapePart& shape) {
    if (shape.points.empty()) {
        add_box(part, shape.half_size, shape.at);
        return;
    }
    Vec3 low = shape.points[0];
    Vec3 high = low;
    for (const Vec3& p : shape.points) {
        low = {std::min(low.x, p.x), std::min(low.y, p.y), std::min(low.z, p.z)};
        high = {std::max(high.x, p.x), std::max(high.y, p.y), std::max(high.z, p.z)};
    }
    add_box(part, (high - low) * 0.5, shape.at * Transform{(low + high) * 0.5, {}});
}

ModelPart wheel_part(int wheel, double radius) {
    constexpr int kSides = 20;
    constexpr double kHalfWidth = 0.13;
    ModelPart part;
    part.name = "Wheel" + std::to_string(wheel);
    part.material = "tire";
    part.wheel = wheel;
    const auto rim = [&](int side, double x) {
        const double a = 2.0 * kPi * side / kSides;
        return Vec3{x, std::cos(a) * radius, std::sin(a) * radius};
    };
    for (int i = 0; i < kSides; ++i) {
        const Vec3 left{-kHalfWidth, 0.0, 0.0};
        const Vec3 right{kHalfWidth, 0.0, 0.0};
        add_face(part, {rim(i, -kHalfWidth), rim(i + 1, -kHalfWidth), rim(i + 1, kHalfWidth), rim(i, kHalfWidth)}, 1, 1);
        add_face(part, {rim(i, kHalfWidth), rim(i + 1, kHalfWidth), right, right}, 1, 1);
        add_face(part, {rim(i + 1, -kHalfWidth), rim(i, -kHalfWidth), left, left}, 1, 1);
    }
    return part;
}

}  // namespace

std::optional<std::vector<ModelPart>> parse_model(const std::vector<std::uint8_t>& data) {
    return ModelReader(data).read();
}

std::vector<ModelPart> model_from_shape(const VehicleDesc& desc) {
    std::vector<ModelPart> parts(1);
    parts[0].name = "Body";
    parts[0].material = "paint";
    parts[0].flags = ModelPart::kCrumples | ModelPart::kPainted;
    for (const ShapePart& shape : desc.body.parts) {
        add_shape(parts[0], shape);
    }
    for (int wheel = 0; wheel < static_cast<int>(dh::vehicle::kWheelCount); ++wheel) {
        parts.push_back(wheel_part(wheel, desc.params.wheel_radius));
    }
    return parts;
}

CarModel::CarModel(std::vector<ModelPart> parts, double half_length)
    : parts_(std::move(parts)), dents_(parts_.size()), half_length_(half_length) {
    for (std::size_t i = 0; i < parts_.size(); ++i) {
        const ModelPart& part = parts_[i];
        Dents& dents = dents_[i];
        if (!part.has(ModelPart::kCrumples)) {
            continue;
        }
        dents.original = part.positions;
        // Bend is measured against normals worked out the same way as after a
        // hit, so an undamaged panel reads as unbent whatever the file says.
        dents.original_normals.resize(part.positions.size());
        dh::damage::compute_normals(part.positions.data(), part.positions.size(), part.indices.data(), part.indices.size(), false,
                                    dents.original_normals.data());
        if (part.has(ModelPart::kPainted)) {
            dents.wear.resize(part.positions.size());
            dents.mask.resize(part.positions.size());
        }
    }
}

void CarModel::hit(const Impact& impact) {
    const bool dent = impact.damage > 0.0;
    if (!dent && impact.impulse < kScrapeImpulse) {
        return;
    }
    // The normal points into the car; the metal goes that way.
    const Vec3 push = impact.normal.length() > 0.1 ? impact.normal.normalized() : -impact.point.normalized();
    const Float3 point = to_float3(impact.point);
    const Float3 direction = to_float3(push);
    Hit hit;
    hit.scrape = {point, direction, 0.9, kScrapeWidth, std::clamp(impact.impulse / 6000.0, 0.35, 1.0)};
    hit.crush.depth = 0.0;
    if (dent) {
        // Seeded from where it landed, so everyone in the game sees the metal
        // fold the same way.
        const auto cell = [](double v) { return static_cast<std::uint32_t>(static_cast<std::int32_t>(std::lround(v * 100.0))); };
        const std::uint32_t seed = cell(impact.point.x) * 73856093U ^ cell(impact.point.y) * 19349663U ^ cell(impact.point.z) * 83492791U;
        const double radius = std::clamp(0.45 + impact.impulse / 30000.0, 0.45, 1.5);
        hit.crush = {point, direction, std::clamp(impact.damage * 0.016, 0.04, 0.5), radius, seed};
        hit.scrape.length = 0.4 + radius * 0.5;
        hit.scrape.amount = 1.0;
    }
    for (std::size_t i = 0; i < parts_.size(); ++i) {
        if (parts_[i].has(ModelPart::kCrumples) && (dent || parts_[i].has(ModelPart::kPainted))) {
            dents_[i].waiting.push_back(hit);
        }
    }
}

int CarModel::work() {
    for (std::size_t step = 0; step < parts_.size(); ++step) {
        const std::size_t part = (next_ + step) % parts_.size();
        if (!dents_[part].waiting.empty() && apply(part)) {
            next_ = (part + 1) % parts_.size();
            return static_cast<int>(part);
        }
    }
    return -1;
}

// Whether anything changed: most hits are nowhere near most parts.
bool CarModel::apply(std::size_t index) {
    ModelPart& part = parts_[index];
    Dents& dents = dents_[index];
    const std::size_t count = part.positions.size();
    dh::damage::CrushParams params;
    params.half_length = half_length_;
    bool bent = false;
    bool changed = false;
    for (const Hit& hit : std::exchange(dents.waiting, {})) {
        if (hit.crush.depth > 0.0) {
            for (std::size_t i = 0; part.has(ModelPart::kLamp) && i < count; ++i) {
                if (part.colors[i][3] > 0 && dh::damage::crush_weight(part.positions[i], hit.crush) > kLampBreaks) {
                    part.colors[i][3] = 0;
                    changed = true;
                }
            }
            bent = dh::damage::apply_crush(part.positions.data(), dents.original.data(), count, hit.crush, params) > 1e-4 || bent;
        }
        if (part.has(ModelPart::kPainted)) {
            const std::vector<float> before = dents.wear;
            dh::damage::apply_scrape(dents.wear.data(), part.positions.data(), part.normals.data(), count, hit.scrape);
            changed = changed || dents.wear != before;
        }
    }
    if (bent) {
        dents.bent = true;
        // Light follows the dents.
        dh::damage::compute_normals(part.positions.data(), count, part.indices.data(), part.indices.size(), false, part.normals.data());
    }
    if ((bent || changed) && part.has(ModelPart::kPainted)) {
        dh::damage::pack_damage_mask(dents.bent ? part.normals.data() : dents.original_normals.data(), dents.original_normals.data(), dents.wear.data(), count, kBendScale,
                                     dents.mask.data()->data());
    }
    return bent || changed;
}

}  // namespace dh::game
