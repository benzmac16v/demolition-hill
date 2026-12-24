// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include "dh/rules/hill_rules.hpp"

namespace dh {

// Script-facing wrapper for dh::rules::HillRules (see hill_rules.hpp).
class DHHillRules : public godot::RefCounted {
    GDCLASS(DHHillRules, godot::RefCounted)

public:
    // All arrays are per car and must have equal length. alive/on_trailer: 0 or 1.
    void update(double truck_total, const godot::PackedInt32Array& ids, const godot::PackedInt32Array& alive,
                const godot::PackedFloat64Array& lap_totals, const godot::PackedInt32Array& on_trailer);
    double get_hold_progress(int id) const { return rules_.hold_progress(id); }
    bool is_holding(int id) const { return rules_.is_holding(id); }
    bool is_finished() const { return rules_.finished(); }
    int get_winner() const { return rules_.winner(); }
    int get_second() const { return rules_.second(); }
    void shorten(double laps);
    void call_time() { rules_.call_time(); }
    void reset() { rules_.reset(); }
    void set_hold_laps(double laps);
    double get_hold_laps() const { return hold_laps_; }

protected:
    static void _bind_methods();

private:
    double hold_laps_ = 1.0;
    rules::HillRules rules_{1.0};
};

}  // namespace dh
