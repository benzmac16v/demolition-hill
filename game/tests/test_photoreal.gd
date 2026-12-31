# SPDX-License-Identifier: GPL-3.0-or-later
# The switch for the photorealistic assets trial.
extends "res://tests/test_base.gd"


func test_photoreal_wanted_only_for_the_parts_asked_for() -> void:
	assert_true(not Photoreal.wanted("car", []), "on without being asked for")
	assert_true(Photoreal.wanted("car", ["--photoreal=car,fair"]), "asked for and off")
	assert_true(not Photoreal.wanted("ground", ["--photoreal=car,fair"]), "on, though only others were asked for")
	assert_true(Photoreal.wanted("ground", ["--photoreal=all"]), "all left one out")
	assert_true(not Photoreal.wanted("moon", ["--photoreal=all"]), "a part that doesn't exist")
