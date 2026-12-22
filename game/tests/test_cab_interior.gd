# SPDX-License-Identifier: GPL-3.0-or-later
# The cab: a driver who fits, and who is thrown about but not out.
extends "res://tests/test_base.gd"

const ARCH := Vector4(-1.5, 1.5, -0.37, 0.45)


func test_driver_fits_under_the_roof_in_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var at := CabInterior.plan(CarBodyBuilder.profile(style), ARCH)
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(at.hip.y + 0.94 <= at.roof + 0.02, "%s: helmet is through the roof" % name)
		assert_true(at.hip.y > at.floor + 0.1, "%s: driver sits in the floor" % name)
		assert_true(at.hip.z > at.front and at.hip.z < at.rear, "%s: seat is outside the cab" % name)


func test_head_sways_away_from_the_push() -> void:
	var braking := CabInterior.sway_for(Vector3(0, 0, 1))
	var pushed_right := CabInterior.sway_for(Vector3(1, 0, 0))
	assert_true(braking.y < 0.0, "head should go forward under braking")
	assert_true(pushed_right.x < 0.0, "head should go left when pushed right")


func test_belts_limit_sway_in_a_crash() -> void:
	var crash := CabInterior.sway_for(Vector3(40, 0, 40))
	assert_true(absf(crash.x) <= 0.1001 and absf(crash.y) <= 0.1201, "driver left the seat: %s" % crash)
