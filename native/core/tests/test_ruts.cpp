// SPDX-License-Identifier: GPL-3.0-or-later
// The ground under the cars: how it gives way, what a wheel makes of it, and
// that guests end up with the host's.
#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>

#include "dh/vehicle/ruts.hpp"

using namespace dh::vehicle;
using dh::track::PathSegment;
using dh::track::Spot;

namespace {

constexpr double kQuarter = 4600.0;
constexpr double kPi = 3.14159265358979323846;

GroundMap ground_of(const GroundKind& kind, float damp = 0.0f) {
    GroundMap map;
    map.kind = kind;
    map.damp.assign(4, damp);
    map.damp_columns = map.damp_rows = 2;
    return map;
}

GroundMap arena_of(const GroundKind& kind) {
    GroundMap map = ground_of(kind);
    const double bend = 1.0 / 13.0;
    REQUIRE(map.path.set({13.0, 13.0}, 0.0, {{26.0, 0.0}, {13.0 * kPi, bend}, {26.0, 0.0}, {13.0 * kPi, bend}}, 26.0, 0.0));
    return map;
}

void roll(Ruts& ruts, double lateral, double from, double to, int passes, double load = kQuarter, double slide = 0.0,
          double each = 0.1) {
    for (int pass = 0; pass < passes; ++pass) {
        for (double along = from; along < to; along += each) {
            ruts.press({along, lateral}, 0.0, 1.0, each, load, slide);
        }
    }
}

double mean_depth(const Ruts& ruts, double lateral, double from, double to) {
    double sum = 0.0;
    int count = 0;
    for (double along = from; along < to; along += 0.25, ++count) {
        sum += ruts.under({along, lateral}).depth;
    }
    return sum / count;
}

double total(const Ruts& ruts) {
    double sum = 0.0;
    for (const float each : ruts.depths()) {
        sum += each;
    }
    return sum;
}

constexpr double kLoose = 7.0;    // m from the middle, out on the cushion
constexpr double kGroove = -2.2;  // m, in the packed line

RutWheel standing(double speed = 10.0) { return {Tires::AllTerrain, kQuarter, kQuarter, speed}; }

}  // namespace

TEST_SUITE("ruts") {
    TEST_CASE("pavement never gives way") {
        Ruts ruts(ground_of(paved_ground()), true);

        roll(ruts, 0.0, 10.0, 20.0, 20, 3.0 * kQuarter, 1.0);

        CHECK_FALSE(ruts.any());
        CHECK(ruts.under({15.0, 0.0}).depth == 0.0);
        CHECK(ruts.tell().empty());
    }

    TEST_CASE("every pass goes deeper, but ever less, and not past what the ground gives") {
        Ruts ruts(ground_of(clay_ground()), false);
        double before = mean_depth(ruts, kLoose, 20.0, 30.0), gained = 1.0;

        for (int pass = 0; pass < 400; ++pass) {
            roll(ruts, kLoose, 18.0, 32.0, 1);
            const double now = mean_depth(ruts, kLoose, 20.0, 30.0);
            CHECK(now >= before - 1e-9);
            gained = now - before;
            before = now;
        }

        CHECK(before > 0.06);
        CHECK(before <= give_of(Surface::LooseDirt).most);
        CHECK(gained < 0.0002);
    }

    TEST_CASE("heavier and sliding tires dig deeper") {
        const auto left = [](double load, double slide) {
            Ruts ruts(ground_of(snow_ground()), false);
            roll(ruts, kLoose, 18.0, 32.0, 2, load, slide);
            return mean_depth(ruts, kLoose, 20.0, 30.0);
        };

        CHECK(left(0.5 * kQuarter, 0.0) < left(kQuarter, 0.0));
        CHECK(left(kQuarter, 0.0) < left(2.0 * kQuarter, 0.0));
        CHECK(left(kQuarter, 0.0) < left(kQuarter, 1.0));
    }

    TEST_CASE("less is heaped up beside a rut than was dug out of it") {
        Ruts ruts(ground_of(snow_ground()), false);
        const Ruts before = ruts;

        roll(ruts, kLoose, 18.0, 32.0, 3);

        double hole = 0.0, heap = 0.0;
        for (std::size_t i = 0; i < ruts.depths().size(); ++i) {
            const double by = ruts.depths()[i] - before.depths()[i];
            (by > 0.0 ? hole : heap) += std::fabs(by);
        }
        CHECK(heap > 0.05 * hole);
        CHECK(heap < hole);
    }

    TEST_CASE("the same drive leaves the same rut at any speed") {
        std::array<double, 2> depth{};
        for (const int fast : {0, 1}) {
            Ruts ruts(ground_of(clay_ground()), false);
            roll(ruts, kLoose, 15.0, 35.0, 4, kQuarter, 0.0, fast ? 0.25 : 0.05);
            depth[static_cast<std::size_t>(fast)] = mean_depth(ruts, kLoose, 20.0, 30.0);
        }

        CHECK(std::fabs(depth[0] - depth[1]) < 0.002);
    }

    TEST_CASE("the sides of a groove rise away from it") {
        Ruts ruts(ground_of(clay_ground()), false);

        roll(ruts, kLoose, 10.0, 40.0, 60);

        CHECK(ruts.under({25.0, kLoose + 0.15}).outward > 0.1);
        CHECK(ruts.under({25.0, kLoose - 0.15}).outward < -0.1);
        CHECK(std::fabs(ruts.under({25.0, kLoose}).outward) < 0.1);
    }

    TEST_CASE("an arena is mapped from above, with ground at its very middle") {
        const GroundMap map = arena_of(clay_ground());
        Ruts ruts(map, false);
        const double before = ruts.under(ruts.place(0.0, 0.0).at).depth;

        for (double x = -3.0; x < 3.0; x += 0.1) {
            const Ruts::Place here = ruts.place(x, 0.0);
            ruts.press(here.at, here.out.x, here.on.x, 0.1, 2.0 * kQuarter, 1.0);
        }

        CHECK(ruts.from_above());
        CHECK_FALSE(Ruts(ground_of(clay_ground()), false).from_above());
        CHECK(ruts.under(ruts.place(0.0, 0.0).at).depth > before + 0.003);
        CHECK(ruts.under(ruts.place(26.0, 39.0).at).depth == 0.0);  // a corner, outside the wall
    }

    TEST_CASE("the map's axes point along and across the lap") {
        const Ruts ruts(ground_of(clay_ground()), false);
        const dh::track::TrackPath path;
        for (const double along : {10.0, 120.0, 200.0, 330.0}) {
            const dh::track::Point p = path.point(along, 3.0), further = path.point(along, 4.0);

            const Ruts::Place place = ruts.place(p.x, p.z);

            CHECK(place.at.along == doctest::Approx(along).epsilon(0.001));
            CHECK(place.at.lateral == doctest::Approx(3.0));
            CHECK(place.out.x == doctest::Approx(further.x - p.x));
            CHECK(place.out.z == doctest::Approx(further.z - p.z));
        }
    }

    TEST_CASE("where a track crosses itself the ground stays flat") {
        GroundMap map = ground_of(clay_ground());
        const double lean = 35.0 * kPi / 180.0, radius = 30.0;
        const double reach = radius / std::tan(lean), loop = radius * (kPi + 2.0 * lean);
        REQUIRE(map.path.set({-std::sin(lean) * reach, std::cos(lean) * reach}, -lean,
                             {{2.0 * reach, 0.0}, {loop, 1.0 / radius}, {2.0 * reach, 0.0}, {loop, -1.0 / radius}}, 16.0, 0.0));
        Ruts ruts(map, false);

        roll(ruts, 0.0, 0.0, 2.0 * reach, 100);

        CHECK(std::fabs(ruts.under({reach, 0.0}).depth) < 1e-6);
        CHECK(ruts.under({5.0, 0.0}).depth > 0.01);
    }

    TEST_CASE("a driven line is firmer in loose clay, slicker in snow, and heaps are loose") {
        const auto grip = [](const GroundKind& kind, double lateral, int passes, double aside) {
            const GroundMap map = ground_of(kind);
            Ruts ruts(map, false);
            roll(ruts, lateral, 10.0, 40.0, passes);
            const dh::track::Point p = map.path.point(25.0, lateral + aside);
            return grip_in(map.sample(p.x, p.z), ruts.under({25.0, lateral + aside}), ruts.snowy(), {}, standing()).mu;
        };

        CHECK(grip(clay_ground(), kLoose, 60, 0.0) > 1.05 * grip(clay_ground(), kLoose, 0, 0.0));
        CHECK(grip(snow_ground(), kGroove, 60, 0.0) < 0.95 * grip(snow_ground(), kGroove, 0, 0.0));
        CHECK(grip(clay_ground(), kGroove, 60, 0.3) < 0.997 * grip(clay_ground(), kGroove, 0, 0.3));
    }

    TEST_CASE("fresh ground holds a wheel back more than a driven line, but churned mud always does") {
        const auto drag = [](const GroundKind& kind, float damp, int passes) {
            const GroundMap map = ground_of(kind, damp);
            Ruts ruts(map, false);
            roll(ruts, kLoose, 10.0, 40.0, passes);
            const dh::track::Point p = map.path.point(25.0, kLoose);
            return grip_in(map.sample(p.x, p.z), ruts.under({25.0, kLoose}), ruts.snowy(), {}, standing()).rolling_resistance;
        };

        CHECK(drag(snow_ground(), 0.0f, 100) < 0.7 * drag(snow_ground(), 0.0f, 0));
        CHECK(drag(clay_ground(), 1.0f, 200) > 0.05);
        CHECK(drag(clay_ground(), 1.0f, 200) > 2.0 * drag(clay_ground(), 0.0f, 200));
    }

    TEST_CASE("churned mud is slicker, and rain in its ruts holds back by the square of speed") {
        const GroundMap map = ground_of(clay_ground(), 1.0f);
        Ruts ruts(map, true);
        const dh::track::Point p = map.path.point(25.0, kGroove);
        const GroundSample ground = map.sample(p.x, p.z);
        const auto grip = [&](double speed) {
            return grip_in(ground, ruts.under({25.0, kGroove}), false, {}, standing(speed));
        };
        const double fresh = grip(0.0).mu;

        roll(ruts, kGroove, 10.0, 40.0, 200);

        const RutSample under = ruts.under({25.0, kGroove});
        CHECK(under.churned > 0.5);
        CHECK(under.packs < 0.05);
        CHECK(under.water > 0.01);
        CHECK(under.water < under.depth);
        CHECK(grip(0.0).mu < 0.95 * fresh);
        const double still = grip(0.0).rolling_resistance;
        CHECK(grip(10.0).rolling_resistance - still == doctest::Approx(4.0 * (grip(5.0).rolling_resistance - still)));
        CHECK(grip(20.0).rolling_resistance < 0.6);
    }

    TEST_CASE("mud slides back into its ruts and dry clay stands") {
        Ruts mud(ground_of(clay_ground(), 1.0f), false), clay(ground_of(clay_ground()), false);
        roll(mud, kGroove, 10.0, 40.0, 100);
        roll(clay, kGroove, 10.0, 40.0, 100);
        const double deep = mean_depth(mud, kGroove, 20.0, 30.0), firm = mean_depth(clay, kGroove, 20.0, 30.0);
        const double soil = total(mud);

        for (int tick = 0; tick < 180 * 120; ++tick) {
            mud.settle(1.0 / 120.0);
            clay.settle(1.0 / 120.0);
        }

        const double left = mean_depth(mud, kGroove, 20.0, 30.0);
        CHECK(left < 0.92 * deep);
        CHECK(left > 0.3 * deep);
        CHECK(mean_depth(clay, kGroove, 20.0, 30.0) == doctest::Approx(firm));
        CHECK(total(mud) == doctest::Approx(soil).epsilon(0.01));  // it doesn't vanish
    }
}

TEST_SUITE("rut wheel") {
    constexpr double kDt = 1.0 / 120.0;

    TEST_CASE("a wheel follows slow bumps, is thrown by fast ones and goes light behind them") {
        RutFeel slow, fast;
        double lightest = 1.0, heaviest = 1.0, off = 0.0;
        for (int tick = 0; tick < 600; ++tick) {
            const double t = tick * kDt;
            const double gentle = 0.05 * std::sin(2.0 * kPi * 0.5 * t);

            slow.follow(gentle, kQuarter, kDt);
            fast.follow(0.02 * std::sin(2.0 * kPi * 8.0 * t), kQuarter, kDt);

            off = std::max(off, tick > 60 ? std::fabs(slow.height - gentle) : 0.0);
            lightest = std::min(lightest, fast.load);
            heaviest = std::max(heaviest, fast.load);
        }

        CHECK(off < 0.004);
        CHECK(lightest < 0.6);
        CHECK(heaviest > 1.3);
        CHECK(std::isfinite(fast.height));
    }

    TEST_CASE("a wheel that comes down lands on the ground as it is there") {
        RutFeel feel;

        feel.follow(-0.08, kQuarter, kDt);

        CHECK(feel.height == -0.08);
        CHECK(feel.load == 1.0);
    }

    TEST_CASE("grip lost going light isn't won back by pressing harder") {
        GroundSample ground;
        ground.grip = surface_grip(static_cast<int>(Surface::LooseDirt));
        RutFeel light, heavy;
        light.load = 0.5;
        heavy.load = 1.5;

        const double lost = ground.grip.mu - grip_in(ground, {}, false, light, standing()).mu;
        const double won = grip_in(ground, {}, false, heavy, standing()).mu - ground.grip.mu;

        CHECK(lost > won);
        CHECK(won > 0.0);
    }

    TEST_CASE("spinning and sliding dig, rolling doesn't") {
        CHECK(dig_share(0.05, 0.05, 10.0) == 0.0);
        CHECK(dig_share(1.0, 0.0, 0.0) == 1.0);
        CHECK(dig_share(0.0, 1.2, 10.0) == 1.0);
        CHECK(worked_distance(10.0, 10.0, 0.1) == doctest::Approx(1.0));
        CHECK(worked_distance(0.0, 40.0, 0.1) == doctest::Approx(0.1));  // on the spot
    }
}

TEST_SUITE("rut news") {
    void drive_about(Ruts& ruts) {
        roll(ruts, kLoose, 0.0, ruts.length(), 2, kQuarter, 0.3);
        roll(ruts, kGroove, 40.0, 90.0, 20);
    }

    double worst_apart(const Ruts& a, const Ruts& b) {
        double worst = 0.0;
        for (std::size_t i = 0; i < a.depths().size(); ++i) {
            worst = std::max(worst, std::fabs(static_cast<double>(a.depths()[i]) - b.depths()[i]));
        }
        return worst;
    }

    TEST_CASE("a guest ends up with the host's ground, on every kind of track") {
        for (const GroundMap& map : {ground_of(clay_ground()), ground_of(snow_ground()), arena_of(snow_ground())}) {
            Ruts host(map, false), guest(map, false);
            drive_about(host);

            int told = 0;
            for (std::vector<std::uint8_t> news = host.tell(); !news.empty() && told < 5000; news = host.tell(), ++told) {
                CHECK(news.size() <= Ruts::kMostNews);
                REQUIRE(guest.hear(news.data(), news.size()));
            }

            CHECK(told > 0);
            CHECK(told < 5000);
            CHECK(worst_apart(host, guest) < 0.0026);
        }
    }

    TEST_CASE("a guest who comes late is told everything again") {
        const GroundMap map = ground_of(clay_ground());
        Ruts host(map, false), late(map, false);
        drive_about(host);
        while (!host.tell().empty()) {
        }

        host.tell_anew();
        for (std::vector<std::uint8_t> news = host.tell(); !news.empty(); news = host.tell()) {
            REQUIRE(late.hear(news.data(), news.size()));
        }

        CHECK(worst_apart(host, late) < 0.0026);
    }

    TEST_CASE("broken news is refused and changes nothing, and noise digs no holes") {
        const GroundMap map = ground_of(clay_ground());
        Ruts host(map, false), guest(map, false);
        const Ruts before = guest;
        drive_about(host);
        const std::vector<std::uint8_t> good = host.tell();
        std::vector<std::uint8_t> far = good, cut(good.begin(), good.end() - 1);
        far[1] = 0xff;

        CHECK_FALSE(guest.hear(cut.data(), cut.size()));
        CHECK_FALSE(guest.hear(far.data(), far.size()));
        CHECK_FALSE(guest.hear(good.data(), 1));
        CHECK_FALSE(guest.hear(nullptr, 0));
        CHECK(worst_apart(before, guest) == 0.0);

        std::srand(1);
        for (int i = 0; i < 20000; ++i) {
            std::vector<std::uint8_t> noise(2 + static_cast<std::size_t>(std::rand() % 60));
            for (std::uint8_t& each : noise) {
                each = static_cast<std::uint8_t>(std::rand());
            }
            noise[1] = 0;
            guest.hear(noise.data(), noise.size());
        }
        CHECK(*std::max_element(guest.depths().begin(), guest.depths().end()) <= 0.1201f);
        CHECK(*std::min_element(guest.depths().begin(), guest.depths().end()) >= -0.0481f);
    }
}
