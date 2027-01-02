// SPDX-License-Identifier: GPL-3.0-or-later
#include <doctest/doctest.h>

#include <atomic>
#include <thread>
#include <vector>

#include "dh/crew.hpp"

TEST_SUITE("Crew") {
    TEST_CASE("run with helpers does every job exactly once, every time") {
        // Arrange
        dh::Crew crew(3);
        bool each_once = true;

        // Act
        for (int round = 0; round < 2000; ++round) {
            std::vector<int> done(18, 0);  // not atomic: each job has its own
            crew.run(18, [&](int i) { ++done[static_cast<std::size_t>(i)]; });
            for (const int times : done) {
                each_once = each_once && times == 1;
            }
        }

        // Assert
        CHECK(each_once);
    }

    TEST_CASE("run without helpers does the jobs in order") {
        dh::Crew crew(0);
        std::vector<int> order;
        crew.run(4, [&](int i) { order.push_back(i); });
        CHECK(order == std::vector<int>{0, 1, 2, 3});
    }

    TEST_CASE("run with no jobs returns at once") {
        dh::Crew crew(2);
        int done = 0;
        crew.run(0, [&](int) { ++done; });
        CHECK(done == 0);
    }

    TEST_CASE("run lets a helper take a job while the caller is busy with another") {
        // Arrange
        dh::Crew crew(1);
        std::atomic<int> started{0};

        // Act: neither job ends before both have begun.
        crew.run(2, [&](int) {
            ++started;
            while (started.load() < 2) {
                std::this_thread::yield();
            }
        });

        // Assert
        CHECK(started.load() == 2);
    }
}
