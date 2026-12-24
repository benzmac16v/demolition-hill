// SPDX-License-Identifier: GPL-3.0-or-later
#include "hill_rules_node.hpp"

#include <cmath>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace dh {

void DHHillRules::update(double truck_total, const PackedInt32Array& ids, const PackedInt32Array& alive,
                         const PackedFloat64Array& lap_totals, const PackedInt32Array& on_trailer) {
    const int64_t n = ids.size();
    ERR_FAIL_COND_MSG(alive.size() != n || lap_totals.size() != n || on_trailer.size() != n,
                      "DHHillRules.update: per-car arrays must have equal length.");
    std::vector<rules::CarStatus> cars;
    cars.reserve(static_cast<std::size_t>(n));
    for (int64_t i = 0; i < n; ++i) {
        cars.push_back({ids[i], alive[i] != 0, lap_totals[i], on_trailer[i] != 0});
    }
    rules_.update(truck_total, cars);
}

void DHHillRules::set_hold_laps(double laps) {
    ERR_FAIL_COND_MSG(!std::isfinite(laps) || laps <= 0.0 || laps > 10.0,
                      "DHHillRules.hold_laps must be in (0, 10].");
    hold_laps_ = laps;
    rules_ = rules::HillRules(laps);
}

void DHHillRules::shorten(double laps) {
    ERR_FAIL_COND_MSG(!std::isfinite(laps) || laps <= 0.0, "DHHillRules.shorten: laps must be above 0.");
    rules_.shorten(laps);
}

void DHHillRules::_bind_methods() {
    ClassDB::bind_method(D_METHOD("shorten", "laps"), &DHHillRules::shorten);
    ClassDB::bind_method(D_METHOD("call_time"), &DHHillRules::call_time);
    ClassDB::bind_method(D_METHOD("update", "truck_total", "ids", "alive", "lap_totals", "on_trailer"),
                         &DHHillRules::update);
    ClassDB::bind_method(D_METHOD("get_hold_progress", "id"), &DHHillRules::get_hold_progress);
    ClassDB::bind_method(D_METHOD("is_holding", "id"), &DHHillRules::is_holding);
    ClassDB::bind_method(D_METHOD("is_finished"), &DHHillRules::is_finished);
    ClassDB::bind_method(D_METHOD("get_winner"), &DHHillRules::get_winner);
    ClassDB::bind_method(D_METHOD("get_second"), &DHHillRules::get_second);
    ClassDB::bind_method(D_METHOD("reset"), &DHHillRules::reset);
    ClassDB::bind_method(D_METHOD("set_hold_laps", "laps"), &DHHillRules::set_hold_laps);
    ClassDB::bind_method(D_METHOD("get_hold_laps"), &DHHillRules::get_hold_laps);
    ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "hold_laps"), "set_hold_laps", "get_hold_laps");
}

}  // namespace dh
