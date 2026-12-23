// SPDX-License-Identifier: GPL-3.0-or-later
// A vehicle's looks: the model file written by unreal/Scripts/export_models.gd
// and what crashes do to it.
//
// The file (.dhm), little-endian, numbers unsigned unless said otherwise:
//   "DHM1", u32 parts, then per part:
//   u8 length and a name; u8 length and a material name; u8 flags; u8 wheel
//   (0 = on the body, 1..4 = turns with that wheel); u32 vertices; u32 indices;
//   per vertex f32 x 3 position, f32 x 3 normal, f32 x 2 UV, u8 x 4 colour;
//   u32 per index.
// Metres in the space of the car (or of the wheel), triangles
// counter-clockwise seen from the front.
#pragma once

#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "dh/damage/crush.hpp"
#include "dhsim/vehicle/vehicle.hpp"

namespace dh::game {

struct ModelPart {
    using Float3 = dh::damage::Float3;
    using Bytes4 = std::array<std::uint8_t, 4>;
    enum Flags : std::uint8_t {
        kCrumples = 1,  // bends with the body
        kPainted = 2,   // scrapes show
        kLamp = 4,      // goes dark when it's hit
    };

    std::string name;
    std::string material;
    std::uint8_t flags = 0;
    int wheel = -1;  // 0..3, or -1 on the body
    std::vector<Float3> positions;
    std::vector<Float3> normals;
    std::vector<std::array<float, 2>> uvs;
    std::vector<Bytes4> colors;
    std::vector<int> indices;

    bool has(Flags flag) const { return (flags & flag) != 0; }
};

// Nothing if the file is damaged in any way.
std::optional<std::vector<ModelPart>> parse_model(const std::vector<std::uint8_t>& data);

// Stand-in for a missing model file: the vehicle's colliders and four wheels.
std::vector<ModelPart> model_from_shape(const VehicleDesc& desc);

// The parts of one particular car, with its dents.
class CarModel {
public:
    explicit CarModel(std::vector<ModelPart> parts, double half_length = 2.72);

    const std::vector<ModelPart>& parts() const { return parts_; }
    // Red: how far the metal is bent, green: scraped paint. One per vertex of
    // painted parts, else empty.
    const std::vector<ModelPart::Bytes4>& mask(std::size_t part) const { return dents_[part].mask; }

    // A crash. Showing it is work, so that's done part by part below.
    void hit(const Impact& impact);
    // Bends the next part that has hits waiting. Returns which part changed,
    // or -1 if there's nothing left to do.
    int work();

private:
    struct Hit {
        dh::damage::CrushHit crush;  // depth 0 = only a scrape
        dh::damage::ScrapeHit scrape;
    };
    struct Dents {
        std::vector<ModelPart::Float3> original;
        std::vector<ModelPart::Float3> original_normals;
        std::vector<float> wear;
        std::vector<ModelPart::Bytes4> mask;
        std::vector<Hit> waiting;
        bool bent = false;  // its normals are ours by now, not the file's
    };

    bool apply(std::size_t part);

    std::vector<ModelPart> parts_;
    std::vector<Dents> dents_;
    double half_length_;
    std::size_t next_ = 0;
};

}  // namespace dh::game
