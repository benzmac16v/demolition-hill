// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace dh {

// Turns a wrapped position along a closed track (a fraction of one lap in
// [0, 1)) into continuous progress in laps, e.g. 2.35 = two laps and 35% of
// the third. Used for lap counting, lead-lap rules and the trailer hold lap.
//
// Progress only comes from driving. A jump of more than kMaxStep between
// samples (cutting across to another part of the track, being put back
// somewhere else) counts for nothing: progress waits where it was until the
// car has driven back round to that point.
class LapProgress {
public:
    static constexpr double kMaxStep = 0.15;  // laps

    // Sets the continuous progress directly, e.g. -0.05 for a car starting
    // just behind the start/finish line. Returns false for non-finite input.
    bool reset(double total_laps);

    // Feeds a new wrapped track position. Any finite value is accepted and
    // wrapped onto the loop (1.0 is the same point as 0.0). Returns false and
    // leaves state unchanged for non-finite input.
    bool update(double lap_fraction);

    double total() const { return total_; }

    // Whole laps completed; negative while behind the start line.
    int completed_laps() const;

private:
    double total_ = 0.0;
};

// A car is a lap down once the truck has covered a full lap more than it.
// Passing the truck again brings the difference back under one lap. Progress
// for the truck should be measured at its front bumper, so a lapped car riding
// the trailer stays lapped until it actually gets ahead of the truck.
bool is_lapped(double car_total_laps, double truck_total_laps);

}  // namespace dh
