// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <unordered_map>
#include <utility>
#include <vector>

namespace dh::rules {

// One car's state for a rules tick.
struct CarStatus {
    int id = 0;
    bool alive = true;
    double lap_total = 0.0;   // continuous laps (see LapProgress)
    bool on_trailer = false;  // the game's physical "on the deck" test
};

// King-of-the-hill scoring. A car scores only by riding the trailer:
// it must be alive, on the lead lap and on the deck, and it wins by staying
// on continuously while the truck covers `hold_laps` of track. Getting
// knocked off resets that car's hold. When the winner completes its hold, a
// second car still holding takes 2nd. If every car dies, the round ends with
// no winner. The rules have no clock of their own: the round can shorten the
// ride it takes with shorten(), and end it with call_time().
class HillRules {
public:
    explicit HillRules(double hold_laps = 1.0);

    // truck_total: truck progress in laps, measured at its front bumper.
    // Ignored once the round is finished.
    void update(double truck_total, const std::vector<CarStatus>& cars);

    // Makes a win take only `hold_laps` from now on, without dropping anybody's
    // ride so far. Never makes it longer.
    void shorten(double hold_laps);

    // Time's up: whoever has ridden longest wins, or nobody if the trailer
    // is empty.
    void call_time();

    // 0..1 progress of a car's current hold; 0 when not holding.
    double hold_progress(int id) const;
    bool is_holding(int id) const;
    bool finished() const { return finished_; }
    int winner() const { return winner_; }   // -1: none
    int second() const { return second_; }   // -1: none
    void reset();

private:
    std::vector<std::pair<double, int>> holders() const;  // longest ride first
    void finish(const std::vector<std::pair<double, int>>& ranked);

    double hold_laps_;
    double needed_;  // hold_laps_, or less once shortened
    double truck_total_ = 0.0;
    std::unordered_map<int, double> boarded_at_;  // id -> truck_total when boarded
    bool finished_ = false;
    int winner_ = -1;
    int second_ = -1;
};

}  // namespace dh::rules
