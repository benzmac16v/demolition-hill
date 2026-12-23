// SPDX-License-Identifier: GPL-3.0-or-later
// The rules of the race and the demolition derby. King of the hill is
// dh::rules::HillRules in native/core. Cars are numbered from 0.
#pragma once

#include <vector>

namespace dh::game {

// First over the line after `laps` laps. The rest have a while to finish once
// somebody has; a wreck keeps its place in the order but can't finish.
class RaceRules {
public:
    static constexpr int kLaps = 5;
    static constexpr double kGraceSeconds = 45.0;

    explicit RaceRules(int race_laps = kLaps) : laps_(race_laps) {}

    // `totals`: laps since the start line, per car.
    void update(double dt, const std::vector<bool>& alive, const std::vector<double>& totals);

    int laps() const { return laps_; }
    bool finished() const { return finished_; }
    bool has_finished(int id) const;
    const std::vector<int>& finishers() const { return finishers_; }
    // Seconds left to finish in; all of them until somebody has.
    double time_left() const;
    // Share of the race done, 0..1.
    double progress(int id) const;
    // Every car, first place first: finishers, then by distance covered.
    std::vector<int> order() const;

private:
    int laps_;
    std::vector<int> finishers_;
    std::vector<double> totals_;
    bool finished_ = false;
    double grace_ = kGraceSeconds;
};

// The last car running wins. Hiding isn't allowed: a car that goes too long
// without hitting anybody (or being hit) is out.
class DerbyRules {
public:
    static constexpr double kHitSeconds = 60.0;
    static constexpr double kWarningSeconds = 20.0;

    explicit DerbyRules(int cars = 0) : since_hit_(static_cast<std::size_t>(cars), 0.0) {}

    void note_hit(int id);
    // `health` says who's in better shape, for two that die in the same crash.
    // Returns the cars that ran out of time; the caller should stop them.
    std::vector<int> update(double dt, const std::vector<bool>& alive, const std::vector<double>& health);

    bool finished() const { return finished_; }
    bool is_out(int id) const;
    // Share of the time to the next hit that's left, 0..1.
    double progress(int id) const;
    bool is_warned(int id) const;
    // Every car, best first: those still running, then last out to first out.
    std::vector<int> order() const;

private:
    std::vector<double> since_hit_;
    std::vector<int> out_;
    bool finished_ = false;
};

}  // namespace dh::game
