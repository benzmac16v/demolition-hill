# SPDX-License-Identifier: GPL-3.0-or-later
# The rules of the race and the demo derby, without any cars.
extends "res://tests/test_base.gd"


func _alive(flags: Array) -> PackedInt32Array:
	return PackedInt32Array(flags)


func test_race_winner_is_first_to_finish_every_lap() -> void:
	var race := RaceRules.new()
	race.laps = 2

	race.update(0.1, _alive([1, 1, 1]), PackedFloat64Array([1.9, 1.99, 0.5]))
	race.update(0.1, _alive([1, 1, 1]), PackedFloat64Array([1.98, 2.01, 0.6]))
	race.update(0.1, _alive([1, 1, 1]), PackedFloat64Array([2.3, 2.1, 0.7]))

	assert_true(race.order() == ([1, 0, 2] as Array[int]), "order %s" % [race.order()])
	assert_true(not race.is_finished(), "ended with a car still racing")


func test_race_ends_when_everyone_is_home_or_wrecked() -> void:
	var race := RaceRules.new()
	race.laps = 1

	race.update(0.1, _alive([1, 0]), PackedFloat64Array([1.01, 0.4]))

	assert_true(race.is_finished() and race.has_finished(0) and not race.has_finished(1), "wreck kept the race going")


func test_race_stragglers_run_out_of_time() -> void:
	var race := RaceRules.new()
	race.laps = 1
	race.update(0.1, _alive([1, 1]), PackedFloat64Array([1.01, 0.4]))

	race.update(RaceRules.GRACE_SECONDS, _alive([1, 1]), PackedFloat64Array([1.5, 0.9]))

	assert_true(race.is_finished() and race.finishers.size() == 1, "still waiting for the straggler")


func test_race_with_everyone_wrecked_has_no_finisher() -> void:
	var race := RaceRules.new()

	race.update(0.1, _alive([0, 0]), PackedFloat64Array([0.6, 0.4]))

	assert_true(race.is_finished() and race.finishers.is_empty(), "somebody won a race nobody finished")


func test_derby_last_car_running_wins() -> void:
	var derby := DerbyRules.new()
	derby.setup(3)

	derby.update(0.1, _alive([1, 0, 1]), PackedFloat64Array([5, 0, 5]))
	assert_true(not derby.is_finished(), "ended with two cars running")
	derby.update(0.1, _alive([0, 0, 1]), PackedFloat64Array([0, 0, 5]))

	assert_true(derby.is_finished(), "one car left and still going")
	assert_true(derby.order() == ([2, 0, 1] as Array[int]), "order %s" % [derby.order()])


func test_derby_final_crash_goes_to_the_car_in_better_shape() -> void:
	var derby := DerbyRules.new()
	derby.setup(2)

	derby.update(0.1, _alive([0, 0]), PackedFloat64Array([120, 80]))

	assert_true(derby.is_finished() and derby.order()[0] == 0, "order %s" % [derby.order()])


func test_derby_puts_out_a_car_that_never_hits_anyone() -> void:
	# Arrange
	var derby := DerbyRules.new()
	derby.setup(3)
	var fine := PackedFloat64Array([9, 9, 9])

	# Act
	derby.update(RoundClock.HIT_SECONDS - 5.0, _alive([1, 1, 1]), fine)
	var warned := derby.is_warned(0)
	derby.note_hit(1)
	derby.note_hit(2)
	var timed_out := derby.update(6.0, _alive([1, 1, 1]), fine)

	# Assert
	assert_true(warned and not derby.is_warned(1), "warnings are wrong")
	assert_true(timed_out == PackedInt32Array([0]) and derby.is_out(0), "timed out: %s" % timed_out)
	assert_true(not derby.is_finished(), "two cars are still in it")


func test_derby_alone_runs_until_the_car_dies() -> void:
	var derby := DerbyRules.new()
	derby.setup(1)

	derby.update(0.1, _alive([1]), PackedFloat64Array([9]))
	assert_true(not derby.is_finished(), "over before it began")
	derby.update(0.1, _alive([0]), PackedFloat64Array([0]))

	assert_true(derby.is_finished(), "never ended")
