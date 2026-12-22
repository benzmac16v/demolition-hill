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


func test_hill_rules_binding_declares_winner_after_a_held_lap() -> void:
	# Arrange: car 0 boards the trailer when the truck is at 0.2 laps.
	var rules := DHHillRules.new()
	var ids := PackedInt32Array([0, 1])
	var alive := PackedInt32Array([1, 1])
	var on := PackedInt32Array([1, 0])

	# Act: the truck (and car 0 riding with it) advances 1.1 laps.
	var truck := 0.2
	while truck < 1.3:
		rules.update(truck, ids, alive, PackedFloat64Array([truck - 0.01, truck - 0.3]), on)
		truck += 0.01

	# Assert
	assert_true(rules.is_finished(), "round should finish after a held lap")
	assert_true(rules.get_winner() == 0, "car 0 should win, got %d" % rules.get_winner())


func test_hill_rules_binding_rejects_mismatched_arrays() -> void:
	# Arrange
	var rules := DHHillRules.new()

	# Act: three ids but only two of everything else.
	rules.update(0.5, PackedInt32Array([0, 1, 2]), PackedInt32Array([1, 1]), PackedFloat64Array([0.4, 0.3]), PackedInt32Array([0, 0]))

	# Assert
	assert_true(not rules.is_finished() and rules.get_winner() == -1, "mismatched input must be ignored")
