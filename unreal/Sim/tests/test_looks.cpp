// SPDX-License-Identifier: GPL-3.0-or-later
// Car models, dents, sounds and the way into Unreal's space.
#include <doctest/doctest.h>

#include <limits>

#include "dh/net/snapshot_codec.hpp"
#include "dhsim/view/car_model.hpp"
#include "dhsim/view/car_sound.hpp"
#include "dhsim/view/units.hpp"
#include "helpers.hpp"

using namespace dh::game;
using namespace dh::game::testing;

namespace {

using Bytes = std::vector<std::uint8_t>;

// One triangle on the front left wheel, in the layout of the file.
Bytes a_model_file(float x = 1.0F, std::uint32_t last_index = 2) {
    dh::net::ByteWriter out;
    const auto text = [&](const std::string& s) {
        out.u8(static_cast<std::uint8_t>(s.size()));
        for (const char c : s) {
            out.u8(static_cast<std::uint8_t>(c));
        }
    };
    out.u32(0x314D4844);
    out.u32(1);
    text("Hub");
    text("metal");
    out.u8(ModelPart::kPainted);
    out.u8(1);
    out.u32(3);
    out.u32(3);
    for (int v = 0; v < 3; ++v) {
        for (const float f : {x, 2.0F, 3.0F, 0.0F, 1.0F, 0.0F, 0.25F, 0.75F}) {
            out.f32(f);
        }
        for (const int channel : {10, 20, 30, 40}) {
            out.u8(static_cast<std::uint8_t>(channel));
        }
    }
    for (const std::uint32_t index : {0U, 1U, last_index}) {
        out.u32(index);
    }
    return out.bytes();
}

Impact a_crash(double damage = 60.0, double impulse = 15000.0) {
    return {{0.0, 0.0, -2.7}, {0.0, 0.0, 1.0}, impulse, damage, kNoBody};
}

int work_all(CarModel& model) {
    int parts = 0;
    while (model.work() >= 0) {
        ++parts;
    }
    return parts;
}

double volume(const ModelPart& part) {
    double sum = 0.0;
    for (std::size_t i = 0; i < part.indices.size(); i += 3) {
        const auto at = [&](std::size_t k) {
            const auto& p = part.positions[static_cast<std::size_t>(part.indices[i + k])];
            return Vec3{static_cast<double>(p.x), static_cast<double>(p.y), static_cast<double>(p.z)};
        };
        sum += at(0).dot(at(1).cross(at(2))) / 6.0;
    }
    return sum;
}

}  // namespace

TEST_CASE("forward, right and up mean the same in Unreal") {
    CHECK(units::to_unreal(Vec3{0.0, 0.0, -1.0}).distance_to({100.0, 0.0, 0.0}) == 0.0);
    CHECK(units::to_unreal(Vec3{1.0, 0.0, 0.0}).distance_to({0.0, 100.0, 0.0}) == 0.0);
    CHECK(units::to_unreal(Vec3{0.0, 1.0, 0.0}).distance_to({0.0, 0.0, 100.0}) == 0.0);
    CHECK(units::from_unreal(units::to_unreal(Vec3{1.0, -2.0, 3.0})).distance_to({1.0, -2.0, 3.0}) < 1e-12);
}

TEST_CASE("a rotation does the same in Unreal's space") {
    const Quat q = (Quat::about(kUp, 0.7) * Quat::about({1.0, 0.0, 0.0}, -0.4)).normalized();
    const Vec3 v{0.3, -1.2, 2.5};

    const Vec3 turned_then_moved = units::direction_to_unreal(q.rotate(v));
    const Vec3 moved_then_turned = units::to_unreal(q).rotate(units::direction_to_unreal(v));

    CHECK(turned_then_moved.distance_to(moved_then_turned) < 1e-12);
    CHECK(std::fabs(units::from_unreal(units::to_unreal(q)).dot(q)) == doctest::Approx(1.0));
}

TEST_CASE("a model file is read back") {
    const auto parts = parse_model(a_model_file());

    REQUIRE(parts);
    REQUIRE(parts->size() == 1);
    const ModelPart& part = parts->front();
    CHECK(part.name == "Hub");
    CHECK(part.material == "metal");
    CHECK(part.wheel == 0);
    CHECK(part.has(ModelPart::kPainted));
    CHECK_FALSE(part.has(ModelPart::kLamp));
    CHECK(part.positions[2].z == 3.0F);
    CHECK(part.uvs[1][1] == 0.75F);
    CHECK(part.colors[0][3] == 40);
    CHECK(part.indices == std::vector<int>{0, 1, 2});
}

TEST_CASE("a damaged model file is refused") {
    const Bytes good = a_model_file();
    for (std::size_t size = 0; size < good.size(); ++size) {
        CHECK_FALSE(parse_model(Bytes(good.begin(), good.begin() + static_cast<std::ptrdiff_t>(size))));
    }
    Bytes longer = good;
    longer.push_back(1);

    CHECK_FALSE(parse_model(longer));
    CHECK_FALSE(parse_model(a_model_file(std::numeric_limits<float>::infinity())));
    CHECK_FALSE(parse_model(a_model_file(1.0F, 3)));
}

TEST_CASE("the stand-in model is closed and faces outward") {
    const std::vector<ModelPart> parts = model_from_shape(sedan());

    REQUIRE(parts.size() == 5);
    CHECK(volume(parts[0]) == doctest::Approx(2.0 * 0.7 * 5.4 + 1.8 * 0.6 * 2.6).epsilon(0.01));
    CHECK(volume(parts[1]) == doctest::Approx(kPi * 0.36 * 0.36 * 0.26).epsilon(0.05));
    CHECK(parts[4].wheel == 3);
}

TEST_CASE("a crash folds the nose in and marks the paint") {
    CarModel model(model_from_shape(sedan()));
    const double before = volume(model.parts()[0]);

    model.hit(a_crash());
    CHECK(work_all(model) == 1);

    CHECK(volume(model.parts()[0]) < before - 0.02);
    int marked = 0;
    for (const auto& m : model.mask(0)) {
        marked += m[0] > 20 || m[1] > 20 ? 1 : 0;
    }
    CHECK(marked > 0);
    CHECK(model.mask(1).empty());
    CHECK(work_all(model) == 0);
}

TEST_CASE("the same crash looks the same everywhere") {
    CarModel a(model_from_shape(sedan()));
    CarModel b(model_from_shape(sedan()));

    a.hit(a_crash());
    b.hit(a_crash());
    work_all(a);
    work_all(b);

    for (std::size_t i = 0; i < a.parts()[0].positions.size(); ++i) {
        REQUIRE(a.parts()[0].positions[i].z == b.parts()[0].positions[i].z);
    }
}

TEST_CASE("a rub scrapes the paint without bending anything") {
    CarModel model(model_from_shape(sedan()));
    const double before = volume(model.parts()[0]);

    model.hit({{1.0, 0.0, 0.0}, {-1.0, 0.0, 0.0}, 3000.0, 0.0, kNoBody});
    model.hit({{1.0, 0.0, 0.0}, {-1.0, 0.0, 0.0}, 500.0, 0.0, kNoBody});  // too light to see
    work_all(model);

    CHECK(volume(model.parts()[0]) == doctest::Approx(before));
    int scraped = 0;
    for (const auto& m : model.mask(0)) {
        CHECK(m[0] == 0);
        scraped += m[1] > 0 ? 1 : 0;
    }
    CHECK(scraped > 0);
}

TEST_CASE("lamps near a crash go out") {
    std::vector<ModelPart> parts = model_from_shape(sedan());
    parts[0].flags = ModelPart::kCrumples | ModelPart::kLamp;
    CarModel model(parts);

    model.hit(a_crash());
    work_all(model);

    int out = 0;
    int lit = 0;
    for (const auto& c : model.parts()[0].colors) {
        (c[3] == 0 ? out : lit) += 1;
    }
    CHECK(out > 0);
    CHECK(lit > out);
}

TEST_CASE("a car always gets the same engine, and styles differ") {
    CHECK(engine_for_style(0, 5).voice.muffler_hz == engine_for_style(0, 5).voice.muffler_hz);
    CHECK(engine_for_style(0, 5).voice.seed != engine_for_style(0, 6).voice.seed);
    for (std::uint64_t seed = 0; seed < 20; ++seed) {
        CHECK(engine_for_style(3, seed).voice.cylinders == 4);
        CHECK(engine_for_style(5, seed).voice.cylinders == 8);
        CHECK(engine_for_style(4, seed).gearing > 0.8);
    }
    CHECK(truck_engine().voice.clatter == 1.0);
}

TEST_CASE("bigger crashes are louder, deeper and use bigger recordings") {
    CHECK(crash_sound(500.0) == CrashSound::None);
    CHECK(crash_sound(2000.0) == CrashSound::Light);
    CHECK(crash_sound(5000.0) == CrashSound::Medium);
    CHECK(crash_sound(20000.0) == CrashSound::Heavy);
    CHECK(crash_volume_db(18000.0) - crash_volume_db(9000.0) == doctest::Approx(5.7).epsilon(0.02));
    CHECK(crash_pitch(1200.0) == doctest::Approx(1.2));
    CHECK(crash_pitch(1.0e6) == doctest::Approx(0.8));
}

TEST_CASE("more of the same contact isn't a new hit, a harder one is") {
    ContactListener listener;

    CHECK(listener.is_new_hit(5000.0, 1000.0));
    CHECK_FALSE(listener.is_new_hit(4000.0, 1100.0));
    CHECK(listener.is_new_hit(9000.0, 1200.0));
    CHECK(listener.is_new_hit(4000.0, 2000.0));
}

TEST_CASE("tyres are quiet when parked and heard when rolling and sliding") {
    auto world = flat_world();
    Vehicle car(*world, sedan(), {{0.0, 0.62, 0.0}, {}});
    run(*world, {&car}, 1.0);
    const TyreSound parked = tyre_sound(car);

    world->set_velocity(car.body(), {10.0, 0.0, -10.0}, {});
    run(*world, {&car}, 0.1);
    const TyreSound sliding = tyre_sound(car);

    CHECK(parked.roll < 0.05);
    CHECK(parked.slide + parked.squeal < 0.05);
    CHECK(sliding.roll > 0.2);
    CHECK(sliding.slide > 0.5);
    CHECK(sliding.squeal == 0.0);
}
