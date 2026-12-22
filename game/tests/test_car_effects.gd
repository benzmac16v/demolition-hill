# SPDX-License-Identifier: GPL-3.0-or-later
# What the tyres throw up, and when.
extends "res://tests/test_base.gd"

const LOOSE := 0
const PACKED := 1
const DAMP := 2
const GRASS := 3
const ASPHALT := 7
const RACING := 15.0
const ROLLING := Vector2(0.02, 0.02)
const SLIDING := Vector2(0.3, 0.5)


func test_wet_clay_throws_mud_and_no_dust() -> void:
	for surface in [PACKED, DAMP]:
		var thrown := CarEffects.thrown_up(surface, RACING, ROLLING)
		assert_true(thrown.x > 0.3 and thrown.y == 0.0 and thrown.z == 0.0, "surface %d threw %s" % [surface, thrown])


func test_the_wettest_clay_throws_the_most_mud() -> void:
	var damp := CarEffects.thrown_up(DAMP, RACING, ROLLING).x
	assert_true(damp > CarEffects.thrown_up(PACKED, RACING, ROLLING).x, "packed clay out-muds the damp patches")
	assert_true(damp > CarEffects.thrown_up(LOOSE, RACING, ROLLING).x, "the dry cushion out-muds the damp patches")


func test_sliding_throws_more_mud_than_rolling() -> void:
	assert_true(CarEffects.thrown_up(PACKED, RACING, SLIDING).x > CarEffects.thrown_up(PACKED, RACING, ROLLING).x, "no extra mud in a slide")


func test_only_the_dry_cushion_raises_dust() -> void:
	assert_true(CarEffects.thrown_up(LOOSE, RACING, ROLLING).y > 0.2, "the loose cushion is dustless")


func test_asphalt_smokes_only_in_a_slide_and_never_throws_mud() -> void:
	assert_true(CarEffects.thrown_up(ASPHALT, RACING, ROLLING) == Vector3.ZERO, "rolling tyres smoke")
	var slide := CarEffects.thrown_up(ASPHALT, RACING, Vector2(1.0, 1.0))
	assert_true(slide.z > 0.5 and slide.x == 0.0, "sliding on asphalt threw %s" % slide)


func test_a_parked_car_and_grass_throw_nothing() -> void:
	assert_true(CarEffects.thrown_up(DAMP, 0.0, Vector2.ZERO) == Vector3.ZERO, "a parked car throws mud")
	assert_true(CarEffects.thrown_up(GRASS, RACING, SLIDING) == Vector3.ZERO, "grass throws mud")
