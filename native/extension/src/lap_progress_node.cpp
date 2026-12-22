// SPDX-License-Identifier: GPL-3.0-or-later
#include "lap_progress_node.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace dh {

void DHLapProgress::reset(double total_laps) {
    ERR_FAIL_COND_MSG(!progress_.reset(total_laps), "DHLapProgress.reset: total_laps must be finite.");
}

void DHLapProgress::update(double lap_fraction) {
    ERR_FAIL_COND_MSG(!progress_.update(lap_fraction), "DHLapProgress.update: lap_fraction must be finite.");
}

double DHLapProgress::get_total() const {
    return progress_.total();
}

int DHLapProgress::get_completed_laps() const {
    return progress_.completed_laps();
}

bool DHLapProgress::is_lapped(double car_total_laps, double truck_total_laps) {
    return dh::is_lapped(car_total_laps, truck_total_laps);
}

void DHLapProgress::_bind_methods() {
    ClassDB::bind_method(D_METHOD("reset", "total_laps"), &DHLapProgress::reset);
    ClassDB::bind_method(D_METHOD("update", "lap_fraction"), &DHLapProgress::update);
    ClassDB::bind_method(D_METHOD("get_total"), &DHLapProgress::get_total);
    ClassDB::bind_method(D_METHOD("get_completed_laps"), &DHLapProgress::get_completed_laps);
    ClassDB::bind_static_method("DHLapProgress", D_METHOD("is_lapped", "car_total_laps", "truck_total_laps"),
                                &DHLapProgress::is_lapped);
}

}  // namespace dh
