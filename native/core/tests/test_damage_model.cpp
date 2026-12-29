// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>
#include <cmath>
#include <limits>
#include "dh/damage/damage_model.hpp"

using namespace dh::damage;

namespace {

// Builders for hits on each face of the car (local frame, forward is -Z).
ImpactEvent front_hit(double impulse) { return {0.0, 0.0, -2.3, impulse}; }
ImpactEvent rear_hit(double impulse) { return {0.0, 0.0, 2.3, impulse}; }
ImpactEvent left_hit(double impulse) { return {-0.9, 0.0, 0.0, impulse}; }

}  // namespace

TEST_SUITE("DamageModel") {
    TEST_CASE("a gentle shove below the threshold does no damage") {
        // Arrange
        DamageModel model;

        // Act
        const double dealt = model.apply_impact(front_hit(2500.0));

        // Assert
        CHECK(dealt == 0.0);
        CHECK(model.health(kFront) == kFullHealth);
    }

    TEST_CASE("a wall hurts more than a car hit just as hard") {
        // Arrange
        DamageModel by_wall;
        DamageModel by_car;
        ImpactEvent hit = front_hit(20000.0);

        // Act
        by_car.apply_impact(hit);
        hit.wall = true;
        by_wall.apply_impact(hit);

        // Assert
        CHECK(kFullHealth - by_wall.health(kFront) > 1.5 * (kFullHealth - by_car.health(kFront)));
        CHECK(by_wall.alive());
    }

    TEST_CASE("no single hit on a wall wrecks a fresh car") {
        DamageModel model;
        ImpactEvent hit = front_hit(1e6);
        hit.wall = true;

        model.apply_impact(hit);

        CHECK(model.alive());
        CHECK(model.health(kEngine) > 5.0);
    }

    TEST_CASE("the faster a car hits a wall, the more it hurts") {
        // Regression: everything from 22 mph up did the same damage.
        double last = kFullHealth;
        for (const double speed : {4.0, 8.0, 12.0, 16.0, 20.0}) {
            DamageModel model;
            ImpactEvent hit = front_hit(1900.0 * 1.12 * speed);
            hit.wall = true;
            model.apply_impact(hit);
            CHECK(model.health(kEngine) < last - 5.0);
            last = model.health(kEngine);
        }
        CHECK(last > 0.0);
    }

    TEST_CASE("a 5 mph bump against a wall does no harm, whatever the car weighs") {
        for (const double mass : {1000.0, 1900.0, 2600.0}) {
            DamageModel model;
            ImpactEvent bump = front_hit(mass * 2.3);
            bump.wall = true;
            bump.mass = mass;
            CHECK(model.apply_impact(bump) == 0.0);
            bump.impulse = mass * 4.0;
            CHECK(model.apply_impact(bump) > 0.0);
        }
    }

    TEST_CASE("hits are assigned to the face of the car they land on") {
        // Arrange
        DamageModel model;

        // Act / Assert
        CHECK(model.body_zone_for(0.0, -2.0) == kFront);
        CHECK(model.body_zone_for(0.0, 2.0) == kRear);
        CHECK(model.body_zone_for(-0.85, 0.3) == kLeft);
        CHECK(model.body_zone_for(0.85, -0.3) == kRight);
    }

    TEST_CASE("a hard frontal hit damages front, engine and radiator") {
        // Arrange
        DamageModel model;

        // Act
        model.apply_impact(front_hit(12000.0));

        // Assert
        CHECK(model.health(kFront) < 80.0);
        CHECK(model.health(kEngine) < kFullHealth);
        CHECK(model.health(kRadiator) < model.health(kEngine));
        CHECK(model.health(kRear) == kFullHealth);
    }

    TEST_CASE("backing into a car protects the engine compared to a frontal hit") {
        // Arrange
        DamageModel front_first;
        DamageModel rear_first;

        // Act
        front_first.apply_impact(front_hit(12000.0));
        rear_first.apply_impact(rear_hit(12000.0));

        // Assert
        CHECK(rear_first.health(kEngine) > front_first.health(kEngine));
        CHECK(rear_first.health(kRadiator) == kFullHealth);
    }

    TEST_CASE("a single huge hit is capped so nobody dies to one crash") {
        // Arrange
        DamageModel model;

        // Act
        model.apply_impact(front_hit(1.0e7));

        // Assert
        CHECK(model.alive());
        CHECK(model.health(kEngine) == doctest::Approx(kFullHealth - model.params().max_single_hit * model.params().engine_share_front));
    }

    TEST_CASE("repeated frontal hits eventually kill the car") {
        // Arrange
        DamageModel model;

        // Act
        int hits = 0;
        while (model.alive() && hits < 50) {
            model.apply_impact(front_hit(20000.0));
            ++hits;
        }

        // Assert
        CHECK_FALSE(model.alive());
        CHECK(hits > 3);
        CHECK(model.effects().engine_power == 0.0);
    }

    TEST_CASE("a destroyed radiator overheats the engine over time") {
        // Arrange
        DamageModel model;
        while (model.health(kRadiator) > 0.0) model.apply_impact(front_hit(8000.0));
        const double engine_before = model.health(kEngine);

        // Act: ten seconds of driving.
        for (int i = 0; i < 1200; ++i) model.step(1.0 / 120.0, 0.5);

        // Assert
        CHECK(model.health(kEngine) == doctest::Approx(engine_before - 10.0 * model.params().overheat_rate).epsilon(0.01));
    }

    TEST_CASE("without a radiator an engine lasts longer idling than flat out") {
        const auto left_after = [](double load) {
            DamageModel model;
            while (model.health(kRadiator) > 0.0) model.apply_impact(front_hit(8000.0));
            const double before = model.health(kEngine);
            for (int i = 0; i < 1200; ++i) model.step(1.0 / 120.0, load);
            return before - model.health(kEngine);
        };

        CHECK(left_after(1.0) > 3.0 * left_after(0.0));
    }

    TEST_CASE("hits near a wheel damage that wheel and bend it outward") {
        // Arrange: impact right at the front-left wheel.
        DamageModel model;
        const ImpactEvent at_wheel{-0.9, 0.0, -1.5, 15000.0};

        // Act
        model.apply_impact(at_wheel);
        const DamageEffects fx = model.effects();

        // Assert
        CHECK(model.health(kWheelFL) < kFullHealth);
        CHECK(model.health(kWheelRR) == kFullHealth);
        CHECK(fx.wheel_grip[0] < 1.0);
        CHECK(fx.wheel_toe[0] < 0.0);  // points left
        CHECK(fx.wheel_drag[0] > 0.0);
        CHECK(fx.wheel_toe[3] == 0.0);
        CHECK(fx.wheel_drag[3] == 0.0);
    }

    TEST_CASE("a hit square on a wheel's side ruins it sooner than one on the nose") {
        DamageModel side, nose;
        side.apply_impact({-0.95, 0.0, -1.5, 18000.0});
        nose.apply_impact({-0.8, 0.0, -2.4, 18000.0});

        CHECK(side.health(kWheelFL) < 50.0);
        CHECK(nose.health(kWheelFL) > side.health(kWheelFL) + 20.0);
    }

    TEST_CASE("only a wheel that's nearly gone rubs and goes flat") {
        const auto with = [](std::uint8_t left) {
            DamageModel model;
            auto state = model.pack();
            state[kWheelRL] = left;
            model.unpack(state);
            return model.effects();
        };

        CHECK(with(30).wheel_rub[2] == 0.0);
        CHECK(with(30).wheel_flat[2] == 0.0);
        CHECK(with(0).wheel_rub[2] > 200.0);
        CHECK(with(5).wheel_flat[2] == doctest::Approx(1.0));
        CHECK(with(0).wheel_flat[1] == 0.0);
    }

    TEST_CASE("a lightly damaged engine keeps full power and a badly damaged one loses it") {
        // Arrange
        DamageModel light;
        DamageModel heavy;
        light.apply_impact(left_hit(6000.0));
        for (int i = 0; i < 4; ++i) heavy.apply_impact(front_hit(20000.0));
        REQUIRE(heavy.alive());

        // Act
        const DamageEffects light_fx = light.effects();
        const DamageEffects heavy_fx = heavy.effects();

        // Assert
        CHECK(light_fx.engine_power == doctest::Approx(1.0));
        CHECK(heavy_fx.engine_power < 0.9);
        CHECK(heavy_fx.engine_power >= 0.35);
    }

    TEST_CASE("non-finite impacts are ignored") {
        // Arrange
        DamageModel model;

        // Act
        const double dealt = model.apply_impact({0.0, 0.0, -2.0, std::numeric_limits<double>::quiet_NaN()});

        // Assert
        CHECK(dealt == 0.0);
        CHECK(model.health(kFront) == kFullHealth);
    }

    TEST_CASE("packing round-trips and never turns a living engine dead") {
        // Arrange
        DamageModel model;
        // Small hits just over the threshold walk the engine down to a fraction of a point.
        while (model.health(kEngine) > 0.5) model.apply_impact(front_hit(3100.0));
        REQUIRE(model.alive());

        // Act
        DamageModel copy;
        copy.unpack(model.pack());

        // Assert
        CHECK(copy.alive());
        CHECK(copy.health(kFront) == doctest::Approx(model.health(kFront)).epsilon(0.02));
    }

    TEST_CASE("a corner's spring breaks when there's nothing left of it") {
        DamageModel model;
        auto left = model.pack();
        left[kWheelFL] = 0;
        left[kRear] = left[kRight] = 0;
        left[kWheelRL] = 1;
        model.unpack(left);
        const auto broken = model.effects().spring_broken;
        CHECK(broken[0]);        // its wheel mount is gone
        CHECK_FALSE(broken[1]);
        CHECK_FALSE(broken[2]);  // one bit of health holds it
        CHECK(broken[3]);        // both sides of the corner are gone
    }

    TEST_CASE("a bashed body twists more easily") {
        DamageModel sound;
        CHECK(sound.effects().body_stiffness == doctest::Approx(1.0));
        DamageModel wreck;
        auto left = wreck.pack();
        for (const Zone zone : {kFront, kRear, kLeft, kRight}) left[static_cast<std::size_t>(zone)] = 20;
        wreck.unpack(left);
        CHECK(wreck.effects().body_stiffness < 0.3);
        CHECK(wreck.effects().body_stiffness >= 0.05);
    }

    TEST_CASE("a bashed corner loses its stiffness and the far one keeps it") {
        DamageModel model;
        CHECK(model.effects().corner_stiffness[0] == doctest::Approx(1.0));

        ImpactEvent hit;
        hit.px = -0.7;
        hit.pz = -2.4;
        hit.impulse = 40000.0;
        for (int i = 0; i < 2; ++i) model.apply_impact(hit);

        const auto stiff = model.effects().corner_stiffness;
        CHECK(stiff[0] < 0.75);                // front left, where it was hit
        CHECK(stiff[0] > 0.2);                 // never nothing: the car still stands
        CHECK(stiff[0] < stiff[1]);
        CHECK(stiff[3] == doctest::Approx(1.0));  // rear right
    }
}
