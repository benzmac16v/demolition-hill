# SPDX-License-Identifier: GPL-3.0-or-later
# The rev counter on the HUD.
extends "res://tests/test_base.gd"


func test_needle_runs_from_nothing_to_full_scale() -> void:
	assert_almost(Tachometer.angle_at(0.0), Tachometer.FROM, "at rest")
	assert_almost(Tachometer.angle_at(9000.0), Tachometer.FROM + Tachometer.SWEEP, "off the scale")
	assert_true(Tachometer.angle_at(4000.0) > Tachometer.angle_at(2000.0), "runs backwards")


func test_gears_read_as_on_a_lever() -> void:
	assert_true([-1, 0, 1, 4].map(Tachometer.gear_text) == ["R", "N", "1", "4"], "gears read wrong")


func test_needle_swings_to_the_revs() -> void:
	var dial := Tachometer.new()
	dial.show_engine(3000.0, 2, 30, false, 0.016)
	assert_true(dial.rpm > 100.0 and dial.rpm < 2900.0, "jumped to %.0f" % dial.rpm)
	for i in 60:
		dial.show_engine(3000.0, 2, 30, true, 0.016)
	assert_almost(dial.rpm, 3000.0, "settled", 20.0)
	assert_true(dial.gear == 2 and dial.speed == 30 and dial.shift_up, "gear, speed or shift light")
	dial.free()
