// SPDX-License-Identifier: GPL-3.0-or-later
// Tires that are springs of their own, a steered back axle, and cars driven over.
#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>

#include "dh/damage/damage_model.hpp"
#include "dh/damage/top_crush.hpp"
#include "dh/vehicle/steering.hpp"
#include "dh/vehicle/vehicle_sim.hpp"

using namespace dh;
using namespace dh::vehicle;

namespace {

constexpr double kDt = 1.0 / 120.0;
constexpr double kCornerMass = 1350.0;  // kg, a quarter of a truck

SuspensionParams truck_shock() {
    SuspensionParams p;
    p.rest_length = 1.05;
    p.travel = 0.66;
    p.spring_rate = 42000.0;
    p.gas_rise = 1.2;
    p.bump_damping = 6500.0;
    p.rebound_damping = 11000.0;
    p.bump_stop_rate = 500000.0;
    return p;
}

TireSpring truck_tire() {
    TireSpring tire;
    tire.rate = 330000.0;
    tire.damping = 2000.0;
    return tire;
}

// A quarter of a truck dropped with its tire `height` above the ground.
struct Drop {
    double bounced = 0.0;  // m the tire came off the ground again
    double shock = 0.0;    // m at the end
    double speed = 0.0;    // m/s at the end
    double deepest_squash = 0.0;
    bool finite = true;
};

Drop drop_from(double height, double seconds) {
    const SuspensionParams p = truck_shock();
    const TireSpring tire = truck_tire();
    double body = height, speed = 0.0, shock = 0.0;  // body: 0 with everything hanging and the tire just touching
    Drop out;
    bool landed = false;
    for (int i = 0; i < static_cast<int>(seconds / kDt); ++i) {
        const double squash = -body - shock;
        const SoftCorner now = settle_soft_corner(p, tire, shock, {squash, -speed, 1.0}, {}, 0.0, kDt);
        shock = now.shock;
        speed += (now.ground / kCornerMass - 9.81) * kDt;
        body += speed * kDt;
        landed = landed || now.ground > 0.0;
        if (landed) {
            out.bounced = std::max(out.bounced, body + shock);
        }
        out.deepest_squash = std::max(out.deepest_squash, squash);
        out.finite = out.finite && std::isfinite(body) && std::isfinite(shock);
    }
    out.shock = shock;
    out.speed = speed;
    return out;
}

damage::TopGrid sedan_top() {
    damage::TopGrid heights{};
    const damage::TopParams params;
    for (int i = 0; i < damage::kTopColumns; ++i) {
        double x = 0.0, z = 0.0;
        damage::TopCrush::place(params, i, x, z);
        heights[static_cast<std::size_t>(i)] = z > -0.9 && z < 1.4 && std::fabs(x) < 0.75 ? 0.95 : 0.35;
    }
    return heights;
}

damage::TopCrush sedan(bool caged = false) {
    damage::TopCrush top;
    top.build({}, sedan_top(), caged);
    return top;
}

// Rests `force` on the car through one tire for a while, hub sinking with it.
double lean_on(damage::TopCrush& top, double z, double force, int ticks) {
    const damage::Crumple sides;
    damage::TopWheel wheel;
    wheel.z = z;
    wheel.y = 0.95 + wheel.radius - 0.04;
    double volume = 0.0;
    for (int i = 0; i < ticks; ++i) {
        const damage::TopTouch touch = top.touch(wheel, sides);
        // The tire's own squash follows the load.
        wheel.y -= (force / 330000.0 - touch.squash) * 0.5;
        volume += top.press(wheel, sides, force, kDt).total();
    }
    return volume;
}

}  // namespace

TEST_SUITE("shock on a soft tire") {
    TEST_CASE("a 2 m drop bounces the tire off the ground and settles within 6 s") {
        const Drop drop = drop_from(2.0, 6.0);

        CHECK(drop.finite);
        CHECK(drop.bounced > 0.1);
        CHECK(std::fabs(drop.speed) < 0.02);
    }

    TEST_CASE("at rest shock and tire each carry the whole weight") {
        const Drop drop = drop_from(0.05, 10.0);
        const SuspensionParams p = truck_shock();

        const double used = drop.shock / p.travel;
        CHECK(p.spring_rate * drop.shock * (1.0 + p.gas_rise * used * used) == doctest::Approx(kCornerMass * 9.81).epsilon(0.02));
    }

    TEST_CASE("the shock can't be pulled out past full droop in the air") {
        const SoftCorner now = settle_soft_corner(truck_shock(), truck_tire(), 0.02, {}, {}, 50000.0, kDt);

        CHECK(now.shock == doctest::Approx(0.0));
        CHECK(now.ground == 0.0);
    }

    TEST_CASE("a wall pushes back without moving the shock") {
        const SoftCorner now = settle_soft_corner(truck_shock(), truck_tire(), 0.3, {}, {0.1, 0.0, 0.0}, 0.0, kDt);

        CHECK(now.other == doctest::Approx(33000.0));
    }

    TEST_CASE("ordinary suspension is the same as before the gas charge came in") {
        const SuspensionParams p;

        CHECK(suspension_force(p, 0.1, 0.0) == doctest::Approx(p.spring_rate * 0.1));
    }
}

TEST_SUITE("steered back axle") {
    RearSteerParams steered() {
        RearSteerParams p;
        p.max_angle = 0.4;
        return p;
    }

    double after_a_second(RearSteering & rear, double input, bool automatic, double front, double speed) {
        for (int i = 0; i < 120; ++i) rear.update(kDt, input, automatic, front, speed);
        return rear.angle();
    }

    TEST_CASE("a car without one keeps its back wheels straight") {
        RearSteering rear;

        CHECK(after_a_second(rear, 1.0, true, 0.5, 2.0) == 0.0);
    }

    TEST_CASE("steering right by hand points the back wheels left") {
        RearSteering rear(steered());

        CHECK(after_a_second(rear, 1.0, false, 0.0, 10.0) == doctest::Approx(-0.4));
    }

    TEST_CASE("the automatic turns them against the front at walking pace and not at speed") {
        RearSteering slow(steered()), fast(steered());

        CHECK(after_a_second(slow, 0.0, true, 0.3, 3.0) == doctest::Approx(-0.24));
        CHECK(after_a_second(fast, 0.0, true, 0.3, 20.0) == doctest::Approx(0.0));
    }

    TEST_CASE("a hand on the lever beats the automatic") {
        RearSteering rear(steered());

        CHECK(after_a_second(rear, -0.5, true, 0.3, 3.0) == doctest::Approx(0.2));
    }

    TEST_CASE("garbage from the network is no steering") {
        DriverInput input;
        input.rear_steer = std::numeric_limits<double>::quiet_NaN();

        CHECK(sanitize(input).rear_steer == 0.0);
    }
}

TEST_SUITE("car driven over") {
    TEST_CASE("a truck's wheel folds a rusty roof by more than 20 cm and comes to rest") {
        damage::TopCrush top = sedan();

        lean_on(top, 0.2, 13000.0, 240);
        const double folded = top.deepest();
        lean_on(top, 0.2, 13000.0, 240);

        CHECK(folded > 0.2);
        CHECK(top.deepest() - folded < 0.03);
    }

    TEST_CASE("a cage holds the roof up") {
        damage::TopCrush plain = sedan(), caged = sedan(true);

        lean_on(plain, 0.2, 13000.0, 240);
        lean_on(caged, 0.2, 13000.0, 240);

        CHECK(caged.deepest() < 0.6 * plain.deepest());
    }

    TEST_CASE("nothing folds further than it can go however hard it's hit") {
        damage::TopCrush top = sedan();

        lean_on(top, -1.6, 4e5, 600);
        lean_on(top, 0.2, 4e5, 600);

        for (int i = 0; i < damage::kTopColumns; ++i) {
            CHECK(top.crushed(i) <= top.room(i) + 1e-9);
            CHECK(top.height(i) > top.params().underside);
        }
    }

    TEST_CASE("a hood counts as the front and a roof as the cabin") {
        damage::TopCrush top = sedan();
        const damage::Crumple sides;
        damage::TopWheel wheel;
        wheel.z = -1.9;
        wheel.y = 0.35 + wheel.radius - 0.1;

        const damage::TopPressed pressed = top.press(wheel, sides, 40000.0, kDt);

        CHECK(pressed.front > 0.0);
        CHECK(pressed.cabin == 0.0);
        CHECK(pressed.z < -1.0);
    }

    TEST_CASE("a wheel rolling up to the nose is pushed back, not up") {
        damage::TopCrush top = sedan();
        const damage::Crumple sides;
        damage::TopWheel wheel;
        wheel.z = -2.66 - wheel.radius + 0.1;
        wheel.y = 0.1;

        const damage::TopTouch touch = top.touch(wheel, sides);

        CHECK(touch.squash > 0.0);
        CHECK(touch.nz < -0.9);
    }

    TEST_CASE("the network's copy matches to a centimetre and never un-crushes") {
        damage::TopCrush top = sedan(), copy = sedan();
        lean_on(top, 0.2, 13000.0, 240);

        copy.unpack(top.pack());
        copy.unpack(sedan().pack());

        for (int i = 0; i < damage::kTopColumns; ++i) {
            CHECK(copy.crushed(i) == doctest::Approx(top.crushed(i)).epsilon(0.01));
        }
    }

    TEST_CASE("drawn metal comes down with the columns and the sills stay") {
        damage::TopCrush top = sedan();
        lean_on(top, 0.2, 13000.0, 240);
        damage::TopGrid none{}, room{}, now{}, original = sedan_top();
        for (int i = 0; i < damage::kTopColumns; ++i) {
            room[static_cast<std::size_t>(i)] = top.room(i);
            now[static_cast<std::size_t>(i)] = top.crushed(i);
        }
        damage::Float3 points[] = {{0.0F, 0.95F, 0.2F}, {0.9F, -0.35F, 0.2F}, {0.0F, 0.35F, -2.4F}};

        const std::size_t moved = damage::flatten(top.params(), original, room, none, now, points, 3);

        CHECK(moved == 1);
        CHECK(points[0].y == doctest::Approx(0.95 - top.deepest()).epsilon(0.1));
        CHECK(points[1].y == doctest::Approx(-0.35));
        CHECK(points[2].y == doctest::Approx(0.35));
    }

    TEST_CASE("a triangle raises the columns it passes over and no others") {
        const damage::TopParams params;
        damage::TopGrid heights;
        heights.fill(params.underside);
        const damage::Float3 corners[] = {{-1.0F, 0.5F, -2.7F}, {1.0F, 0.5F, -2.7F}, {0.0F, 0.5F, 0.0F}};

        damage::raise_to(params, corners, 3, heights);

        CHECK(heights[4] == doctest::Approx(0.5));
        CHECK(heights[damage::kTopColumns - 5] == doctest::Approx(params.underside));
    }

    TEST_CASE("garbage heights are no metal") {
        damage::TopGrid heights = sedan_top();
        heights[100] = std::numeric_limits<double>::quiet_NaN();
        damage::TopCrush top;
        top.build({}, heights, false);

        CHECK(top.height(100) == doctest::Approx(top.params().underside));
    }

    TEST_CASE("a side gives until it holds the tire and no further") {
        damage::Crumple sides;
        const int door = damage::kFaceLeft * damage::kNodesPerFace + 2;

        for (int i = 0; i < 200; ++i) sides.yield_to(door, 60000.0, 2.5, 0.025);
        const double folded = sides.dent(door);
        for (int i = 0; i < 200; ++i) sides.yield_to(door, 60000.0, 2.5, 0.025);

        CHECK(folded >= 0.0);
        CHECK(sides.dent(door) == doctest::Approx(folded));
        CHECK(sides.dent(door) <= sides.depth(door));
    }

    TEST_CASE("a flattened hood takes the radiator and engine with it") {
        damage::DamageModel car;

        car.apply_flattening(0.3, 0.0, 0.0, 0.0);

        CHECK(car.health(damage::kFront) < damage::kFullHealth);
        CHECK(car.health(damage::kRadiator) < damage::kFullHealth);
        CHECK(car.health(damage::kEngine) < damage::kFullHealth);
        CHECK(car.health(damage::kRear) == damage::kFullHealth);
    }
}
