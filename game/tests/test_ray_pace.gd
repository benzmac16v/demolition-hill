# SPDX-License-Identifier: GPL-3.0-or-later
# RayPace: how few rays Ultra sends, going by how long the card takes.
extends "res://tests/test_base.gd"

const FRAME := 1.0 / 80.0


## Feeds `pace` frames that take `time` ms on the card for `seconds`; returns
## every step it took on the way.
func _run(pace: RayPace, time: float, seconds: float) -> Array[int]:
	var steps: Array[int] = [pace.step]
	for i in roundi(seconds / FRAME):
		var step := pace.next(time, FRAME)
		if step != steps[-1]:
			steps.append(step)
	return steps


func test_next_short_frames_keep_full_rays() -> void:
	# Arrange
	var pace := RayPace.new()

	# Act
	var steps := _run(pace, RayPace.ROOMY - 1.0, 10.0)

	# Assert
	assert_true(steps == [RayPace.FULL], "stepped %s" % [steps])


func test_next_long_frames_step_down_one_at_a_time_and_stop_at_the_fewest() -> void:
	# Arrange
	var pace := RayPace.new()

	# Act
	var steps := _run(pace, RayPace.LONG + 2.0, 3.0)

	# Assert
	assert_true(steps == [1, 2, 3, 4], "stepped %s" % [steps])


func test_next_long_frames_reach_the_fewest_within_a_second() -> void:
	# Arrange
	var pace := RayPace.new()

	# Act
	_run(pace, RayPace.LONG + 2.0, 1.0)

	# Assert
	assert_true(pace.step == RayPace.FEWEST, "only at step %d" % pace.step)


func test_next_one_very_long_frame_changes_nothing() -> void:
	# Arrange
	var pace := RayPace.new()
	_run(pace, RayPace.ROOMY - 1.0, 1.0)

	# Act
	pace.next(200.0, FRAME)
	var steps := _run(pace, RayPace.ROOMY - 1.0, 1.0)

	# Assert
	assert_true(steps == [RayPace.FULL], "stepped %s" % [steps])


func test_next_between_the_limits_stays_where_it_is() -> void:
	# Arrange
	var pace := RayPace.new()
	_run(pace, RayPace.LONG + 2.0, 0.3)
	var before := pace.step

	# Act
	var steps := _run(pace, (RayPace.LONG + RayPace.ROOMY) * 0.5, 20.0)

	# Assert
	assert_true(before > RayPace.FULL, "never stepped down")
	assert_true(steps.size() <= 2 and steps[-1] - before <= 1, "stepped %s" % [steps])


func test_next_room_brings_rays_back_only_after_a_while() -> void:
	# Arrange
	var pace := RayPace.new()
	_run(pace, RayPace.LONG + 2.0, 2.0)

	# Act
	var soon := _run(pace, RayPace.ROOMY - 1.0, RayPace.UP_AFTER * 0.9)
	var later := _run(pace, RayPace.ROOMY - 1.0, RayPace.UP_AFTER * 5.0)

	# Assert
	assert_true(soon == [RayPace.FEWEST], "went back at once: %s" % [soon])
	assert_true(later == [4, 3, 2, 1], "stepped %s" % [later])


func test_next_load_that_each_step_lightens_settles() -> void:
	# Arrange: just too long at first, and each step saves as much as the dearest one measured.
	var pace := RayPace.new()
	var changes := 0

	# Act
	for i in roundi(30.0 / FRAME):
		var before := pace.step
		pace.next(RayPace.LONG + 0.1 - 0.6 * (before - RayPace.FULL), FRAME)
		changes += int(pace.step != before)

	# Assert
	assert_true(changes == 1, "changed step %d times in half a minute" % changes)


func test_next_unmeasured_frames_change_nothing() -> void:
	# Arrange
	var pace := RayPace.new()
	_run(pace, RayPace.LONG + 2.0, 0.3)
	var before := pace.step

	# Act
	var steps := _run(pace, 0.0, 10.0)

	# Assert
	assert_true(steps == [before], "stepped %s" % [steps])
