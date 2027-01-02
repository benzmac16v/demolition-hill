# SPDX-License-Identifier: GPL-3.0-or-later
# The command line hooks the two-process network test drives the round with.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.gd")


func test_truck_start_without_the_flag_keeps_the_usual_place() -> void:
	# Arrange
	var args := PackedStringArray(["--head-start=0.1"])

	# Act
	var start: float = HILL_ROUND.truck_start_from(args, 22.0)

	# Assert
	assert_almost(start, 22.0, "usual place")


func test_truck_start_with_the_flag_moves_the_rig_there() -> void:
	assert_almost(HILL_ROUND.truck_start_from(PackedStringArray(["--truck-start=10"]), 22.0), 10.0, "start")


func test_truck_start_that_is_no_number_keeps_the_usual_place() -> void:
	assert_almost(HILL_ROUND.truck_start_from(PackedStringArray(["--truck-start=far"]), 22.0), 22.0, "start")


func test_truck_start_far_out_of_range_is_held_within_it() -> void:
	assert_almost(HILL_ROUND.truck_start_from(PackedStringArray(["--truck-start=-50"]), 22.0), 0.0, "start")
