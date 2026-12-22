// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>

#include "dh/lap_progress.hpp"

namespace dh {

// Script-facing wrapper for dh::LapProgress. See lap_progress.hpp.
class DHLapProgress : public godot::RefCounted {
    GDCLASS(DHLapProgress, godot::RefCounted)

public:
    void reset(double total_laps);
    void update(double lap_fraction);
    double get_total() const;
    int get_completed_laps() const;
    static bool is_lapped(double car_total_laps, double truck_total_laps);

protected:
    static void _bind_methods();

private:
    LapProgress progress_;
};

}  // namespace dh
