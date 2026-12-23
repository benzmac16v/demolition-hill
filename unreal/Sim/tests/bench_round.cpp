// SPDX-License-Identifier: GPL-3.0-or-later
// How long a tick takes with a full field. Not a test: it prints, for a
// person to compare with the 8.3 ms there are at 120 a second.
#include <chrono>
#include <cstdio>
#include <vector>

#include "round_helpers.hpp"

using namespace dh::game;

int main() {
    const char* names[] = {"hill", "race", "derby"};
    for (int contest = 0; contest < 3; ++contest) {
        Round round(testing::a_round(static_cast<Contest>(contest), 15));
        testing::play(round, 4.0);
        std::vector<double> ms;
        for (int i = 0; i < 60 * 120; ++i) {
            const auto start = std::chrono::steady_clock::now();
            round.tick();
            ms.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count());
        }
        std::sort(ms.begin(), ms.end());
        double sum = 0.0;
        for (const double v : ms) {
            sum += v;
        }
        std::printf("%-6s 16 cars: mean %.3f ms, 99%% %.3f ms, worst %.3f ms\n", names[contest], sum / static_cast<double>(ms.size()),
                    ms[ms.size() * 99 / 100], ms.back());
    }
}
