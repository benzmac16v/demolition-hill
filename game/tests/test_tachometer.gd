# SPDX-License-Identifier: GPL-3.0-or-later
# The rev counter on the HUD.
extends "res://tests/test_base.gd"


func test_needle_runs_from_nothing_to_full_scale() -> void:
	var dial := Tachometer.new()
	for redline: float in [4400.0, 5000.0, 6800.0]:
		dial.set_redline(redline)
		assert_almost(dial.angle_at(0.0), Tachometer.FROM, "at rest")
		assert_almost(dial.angle_at(19000.0), Tachometer.FROM + Tachometer.SWEEP, "off the scale")
		assert_true(dial.angle_at(4000.0) > dial.angle_at(2000.0), "runs backwards")
		assert_true(dial.full_scale >= redline + 500.0 and dial.full_scale <= redline + 1500.0, "%.0f on a dial to %.0f" % [redline, dial.full_scale])
	dial.free()


func test_gears_read_as_on_a_lever() -> void:
	assert_true([-1, 0, 1, 4].map(Tachometer.gear_text) == ["R", "N", "1", "4"], "gears read wrong")


func test_needle_gets_as_near_however_fast_the_frames_come() -> void:
	for rate: float in [60.0, 1000.0]:
		var dial := Tachometer.new()
		for i in int(rate):
			dial.show_engine(3000.0, 2, 30, false, 1.0 / rate)
		assert_almost(dial.rpm, 3000.0, "at %.0f fps" % rate, Tachometer.NEAR_ENOUGH)
		dial.free()


func test_needle_swings_to_the_revs() -> void:
	var dial := Tachometer.new()
	dial.show_engine(3000.0, 2, 30, false, 0.016)
	assert_true(dial.rpm > 100.0 and dial.rpm < 2900.0, "jumped to %.0f" % dial.rpm)
	for i in 60:
		dial.show_engine(3000.0, 2, 30, true, 0.016)
	assert_almost(dial.rpm, 3000.0, "settled", 20.0)
	assert_true(dial.gear == 2 and dial.speed == 30 and dial.shift_up, "gear, speed or shift light")
	dial.free()
