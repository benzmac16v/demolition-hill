# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke tests: the C++ extension loads and its bindings behave.
extends "res://tests/test_base.gd"


func test_extension_registers_lap_progress_class() -> void:
	assert_true(ClassDB.class_exists("DHLapProgress"), "DHLapProgress should be registered")


func test_lap_progress_crossing_start_line_completes_lap() -> void:
	# Arrange
	var progress: RefCounted = ClassDB.instantiate("DHLapProgress")
	progress.reset(0.95)

	# Act
	progress.update(0.05)

	# Assert
	assert_almost(progress.get_total(), 1.05, "total laps after crossing line")
	assert_true(progress.get_completed_laps() == 1, "one lap should be complete")


func test_is_lapped_full_lap_behind_returns_true() -> void:
	var lapped: bool = ClassDB.class_call_static("DHLapProgress", "is_lapped", 2.25, 3.25)

	assert_true(lapped, "car a full lap behind the truck is lapped")
