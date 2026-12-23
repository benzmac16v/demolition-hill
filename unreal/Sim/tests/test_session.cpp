// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <limits>
#include <set>

#include "dhsim/round/session.hpp"

using namespace dh::game;
using namespace std::string_literals;

namespace {

std::vector<CarSpec> three_cars() {
    return {{true, 1, "A", {}}, {false, 0, "Bot1", {}}, {true, 7, "B", {}}};
}

}  // namespace

TEST_CASE("names lose control characters and extra length") {
    CHECK(clean_name("  Bad\0Name\nWith\tControls and a very long tail  "s) == "BadNameWithControls");
    CHECK(clean_name("Joe\a") == "Joe");
    CHECK(clean_name("   ") == "Driver");
    CHECK(clean_name("") == "Driver");
}

TEST_CASE("names keep letters of any language and count them as one each") {
    std::string longest;
    for (int i = 0; i < 25; ++i) {
        longest += "\xC3\xA9";  // e acute
    }

    CHECK(clean_name("J\xC3\xB6rg \xF0\x9F\x9A\x97") == "J\xC3\xB6rg \xF0\x9F\x9A\x97");
    CHECK(clean_name(longest).size() == 40);
}

TEST_CASE("broken UTF-8 and text-turning marks are dropped from names") {
    CHECK(clean_name("A\xFF\xC3" "B") == "AB");
    CHECK(clean_name("\xC0\x80X") == "X");                 // overlong
    CHECK(clean_name("\xED\xA0\x80Y") == "Y");             // half a surrogate pair
    CHECK(clean_name("ab\xE2\x80\xAE" "cd") == "abcd");    // right-to-left override
    CHECK(clean_name("end\xF0\x9F") == "end");             // cut short
}

TEST_CASE("a look is limited to what exists") {
    const Look look = clean_look({{2.0, -1.0, std::numeric_limits<double>::quiet_NaN()}, 99, -5});

    CHECK(look.paint.r == 1.0);
    CHECK(look.paint.g == 0.0);
    CHECK(look.paint.b == 1.0);
    CHECK(look.style == kStyleCount - 1);
    CHECK(look.number == 0);
}

TEST_CASE("a choice that doesn't exist becomes the first one") {
    CHECK(clean_choice<Paving>(1) == Paving::Paved);
    CHECK(clean_choice<Paving>(-1) == Paving::Dirt);
    CHECK(clean_choice<Paving>(99) == Paving::Dirt);
    CHECK(clean_choice<Layout>(3, kCircuitCount) == Layout::Oval);  // the arena is only for derbies
}

TEST_CASE("the hill pays two points for first and one for second") {
    const Scores before{{"p:B", 3}};

    const Scores after = with_result(before, Contest::Hill, three_cars(), {2, 1, 0});

    CHECK(after == Scores{{"p:B", 5}, {"bot:Bot1", 1}});
    CHECK(before.at("p:B") == 3);
}

TEST_CASE("a race pays three places and no more") {
    std::vector<CarSpec> cars;
    for (int i = 0; i < 4; ++i) {
        cars.push_back({true, i + 1, "P" + std::to_string(i), {}});
    }

    CHECK(with_result({}, Contest::Race, cars, {3, 0, 1, 2}) == Scores{{"p:P3", 3}, {"p:P0", 2}, {"p:P1", 1}});
}

TEST_CASE("a round nobody won pays nothing") {
    CHECK(with_result({}, Contest::Hill, three_cars(), {}).empty());
    CHECK(with_result({}, Contest::Hill, three_cars(), {-1, 99}).empty());
}

TEST_CASE("players with the same name are numbered") {
    Roster roster("1.0");
    roster.join(1, "Driver", {}, "1.0");
    roster.join(2, "Driver", {}, "1.0");
    roster.join(3, "Driver", {}, "1.0");

    CHECK(roster.players().at(2).name == "Driver 2");
    CHECK(roster.players().at(3).name == "Driver 3");
}

TEST_CASE("a numbered name still fits") {
    Roster roster("1.0");
    roster.join(1, std::string(40, 'X'), {}, "1.0");
    roster.join(2, std::string(40, 'X'), {}, "1.0");

    CHECK(roster.players().at(2).name == std::string(17, 'X') + " 2");
}

TEST_CASE("a player who changes cars keeps the name") {
    Roster roster("1.0");
    roster.join(1, "Ann", {}, "1.0");

    CHECK(roster.join(1, "Ann", {{}, 3, 12}, "1.0") == Roster::Refusal::None);

    CHECK(roster.players().at(1).name == "Ann");
    CHECK(roster.players().at(1).look.number == 12);
}

TEST_CASE("another version is refused, and so is the seventeenth player") {
    Roster roster("1.0");
    for (int peer = 1; peer <= kMaxPlayers; ++peer) {
        REQUIRE(roster.join(peer, "P", {}, "1.0") == Roster::Refusal::None);
    }

    CHECK(roster.join(50, "Old", {}, "0.9") == Roster::Refusal::WrongVersion);
    CHECK(roster.join(50, "Late", {}, "1.0") == Roster::Refusal::Full);
    CHECK_FALSE(roster.has(50));
    CHECK(roster.leave(3));
    CHECK_FALSE(roster.leave(3));
    CHECK(roster.join(50, "Late", {}, "1.0") == Roster::Refusal::None);
}

TEST_CASE("bots fill the entry list with numbers nobody else has") {
    Roster roster("1.0");
    roster.join(1, "A", {{}, 0, 7}, "1.0");
    roster.join(9, "B", {{}, 0, 8}, "1.0");
    Random random(4);

    const std::vector<CarSpec> cars = entry_list(roster, 40, random);

    CHECK(cars.size() == kMaxCars);
    CHECK(cars[1].peer == 9);
    std::set<int> numbers;
    for (const CarSpec& car : cars) {
        CHECK(numbers.insert(car.look.number).second);
        CHECK(car.look.paint.r >= 0.0);
        CHECK(car.look.paint.r <= 1.0);
    }
    CHECK(entry_list(roster, -3, random).size() == 2);
}
