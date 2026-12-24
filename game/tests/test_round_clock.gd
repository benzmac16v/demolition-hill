# SPDX-License-Identifier: GPL-3.0-or-later
# Every event ends: closing time makes it easier to win, and at the limit
# whoever leads has won.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const OVERLAY := preload("res://scripts/ui/hill_overlay.gd")


func _round(contest: int) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = 2
	Game.round_config = {"contest": contest}
	spawn(round_node)
	Game.round_config = {}
	round_node.countdown = 0.0
	return round_node


func test_nothing_changes_before_closing_time() -> void:
	assert_true(not RoundClock.is_closing(RoundClock.CLOSING - 1.0), "closing too early")
	assert_almost(RoundClock.ride_needed(100.0), 1.0, "ride needed", 1e-6)
	assert_almost(RoundClock.hit_seconds(100.0), RoundClock.HIT_SECONDS, "hit clock", 1e-6)


func test_closing_time_only_gets_stricter() -> void:
	var ride := 1.0
	var hits := RoundClock.HIT_SECONDS
	for second in range(int(RoundClock.CLOSING), int(RoundClock.LIMIT) + 1):
		assert_true(RoundClock.ride_needed(second) <= ride and RoundClock.hit_seconds(second) <= hits, "eased off at %d s" % second)
		ride = RoundClock.ride_needed(second)
		hits = RoundClock.hit_seconds(second)
	assert_almost(ride, RoundClock.SHORTEST_RIDE, "shortest ride", 1e-6)
	assert_almost(hits, RoundClock.SHORTEST_HIT_SECONDS, "shortest hit clock", 1e-6)


func test_derby_that_runs_out_of_time_goes_to_the_healthiest_car() -> void:
	# Arrange
	var derby := DerbyRules.new()
	derby.setup(4)
	derby.update(0.1, PackedInt32Array([1, 1, 0, 1]), PackedFloat64Array([30, 80, 0, 50]))

	# Act
	derby.call_time(PackedFloat64Array([30, 80, 0, 50]))

	# Assert
	assert_true(derby.is_finished(), "still going")
	assert_true(derby.order() == ([1, 3, 0, 2] as Array[int]), "order %s" % [derby.order()])


func test_race_that_runs_out_of_time_places_by_distance() -> void:
	var race := RaceRules.new()
	race.update(0.1, PackedInt32Array([1, 1, 1]), PackedFloat64Array([1.2, 3.4, 2.0]))

	race.call_time()

	assert_true(race.is_finished() and race.order() == ([1, 2, 0] as Array[int]), "order %s" % [race.order()])


func test_every_event_is_over_at_the_limit() -> void:
	for contest in 3:
		# Arrange
		var round_node := _round(contest)
		await physics_frames(5)
		assert_true(not round_node.is_finished(), "event %d over at once" % contest)

		# Act
		round_node.elapsed = RoundClock.LIMIT
		await physics_frames(3)

		# Assert
		assert_true(round_node.is_finished(), "event %d goes on for ever" % contest)
		round_node.free()


func test_shortened_ride_counts_what_was_already_ridden() -> void:
	# Arrange: 0.3 laps aboard.
	var rules := DHHillRules.new()
	for total in [0.0, 0.1, 0.2, 0.3]:
		rules.update(total, PackedInt32Array([0]), PackedInt32Array([1]), PackedFloat64Array([total]), PackedInt32Array([1]))

	# Act
	rules.shorten(0.25)
	rules.update(0.31, PackedInt32Array([0]), PackedInt32Array([1]), PackedFloat64Array([0.31]), PackedInt32Array([1]))

	# Assert
	assert_true(rules.is_finished() and rules.get_winner() == 0, "ride was forgotten")


func test_overlay_says_how_long_is_left() -> void:
	var text: String = OVERLAY.closing_text(0, RoundClock.LIMIT - 65.0)

	assert_true("1:05" in text and "%" in text, text)
