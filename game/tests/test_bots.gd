# SPDX-License-Identifier: GPL-3.0-or-later
# How the bots drive: the racing line, feeling for the grip, and getting
# somewhere in a derby.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const TICKS_PER_SECOND := 120
const ROAD_COURSE := 2

var _round: Node
var _track: RaceTrack


func _start(contest: int, bots: int, layout := 0, paving := RaceTrack.Paving.DIRT) -> void:
	_round = HILL_ROUND.instantiate()
	_round.bot_count = bots
	_round.round_seed = 5
	Game.round_config = {"contest": contest, "layout": layout, "paving": paving}
	spawn(_round)
	Game.round_config = {}
	_track = _round.get_node("Track")


## Puts `car` down at `along`, `lateral`, turned by `heading` radians.
func _place(car: Car, along: float, lateral: float, heading := 0.0) -> void:
	var at := _track.transform_at(along, lateral).translated(Vector3.UP * 0.7)
	car.global_transform = at.rotated_local(Vector3.UP, heading)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO


func test_racing_line_stays_on_every_track_without_jumps() -> void:
	for layout in RaceTrack.CIRCUIT_NAMES.size():
		for paving: int in [RaceTrack.Paving.DIRT, RaceTrack.Paving.PAVED]:
			# Arrange
			_start(HILL.Contest.RACE, 1, layout, paving)
			await physics_frames(2)
			var bot: Node = _round.cars[1].get_node("Racer")
			var name := "%s, paving %d" % [RaceTrack.LAYOUT_NAMES[layout], paving]

			# Act
			var widest := 0.0
			var jump := 0.0
			var before: float = bot.racing_line(0.0)
			for metre in range(1, int(_track.lap_length()) + 1):
				var lane: float = bot.racing_line(float(metre))
				widest = maxf(widest, absf(lane))
				jump = maxf(jump, absf(lane - before))
				before = lane

			# Assert
			assert_true(widest < _track.track_width * 0.5 - 2.0, "%s: line runs %.1f m out" % [name, widest])
			assert_true(jump < 0.6, "%s: line jumps %.1f m sideways in a metre" % [name, jump])
			_round.free()


func test_a_racer_laps_the_road_course_quickly_and_trusts_the_car() -> void:
	# Arrange
	_start(HILL.Contest.RACE, 1, ROAD_COURSE, RaceTrack.Paving.PAVED)
	_round.countdown = 0.1
	var car: Car = _round.cars[1]
	var bot: Node = car.get_node("Racer")
	_place(_round.cars[0], 5.0, 0.0)
	_round.cars[0].process_mode = Node.PROCESS_MODE_DISABLED
	_round.cars[0].remove_from_group(Traffic.GROUP)
	_round.cars[0].global_position.y -= 50.0
	var lap := _track.lap_length()
	var gone := 0.0
	var was := _track.where(car).x
	var flying := 0.0

	# Act
	for tick in 80 * TICKS_PER_SECOND:
		await physics_frames(1)
		var now := _track.where(car).x
		gone += fposmod(now - was + lap * 0.5, lap) - lap * 0.5
		was = now
		if gone >= lap:
			flying += 1.0 / TICKS_PER_SECOND
		if gone >= lap * 2.0:
			break

	# Assert
	assert_true(gone >= lap * 2.0, "only %.1f laps in 80 s" % (gone / lap))
	assert_true(flying < 34.0, "a flying lap took %.1f s" % flying)
	assert_true(bot.trust > 1.0, "trust only %.2f after two clean laps" % bot.trust)
	_round.free()


func test_a_slide_costs_a_driver_confidence() -> void:
	# Arrange
	_start(HILL.Contest.RACE, 1)
	_round.countdown = 0.0
	var car: Car = _round.cars[1]
	var bot: Node = car.get_node("Racer")
	await physics_frames(TICKS_PER_SECOND)
	_place(car, 30.0, 0.0, 0.6)
	car.linear_velocity = -_track.transform_at(30.0).basis.z * 16.0
	bot.trust = 1.3

	# Act
	await physics_frames(TICKS_PER_SECOND / 2)

	# Assert
	assert_true(bot.trust < 1.28, "trust still %.2f after sliding sideways" % bot.trust)
	_round.free()


func test_one_long_slide_does_not_scare_a_driver_for_good() -> void:
	# Arrange
	_start(HILL.Contest.RACE, 1)
	_round.countdown = 0.0
	var car: Car = _round.cars[1]
	var bot: Node = car.get_node("Racer")
	await physics_frames(TICKS_PER_SECOND)
	bot.trust = 1.0

	# Act
	for i in 3 * TICKS_PER_SECOND:
		_place(car, 30.0, 0.0, 0.6)
		car.linear_velocity = -_track.transform_at(30.0).basis.z * 16.0
		await physics_frames(1)

	# Assert
	assert_true(bot.trust > 0.75 and bot.trust < 0.95, "trust %.2f after one slide of 3 s" % bot.trust)
	_round.free()


func test_derby_bot_gets_off_the_wall() -> void:
	# Arrange
	_start(HILL.Contest.DERBY, 2)
	_round.countdown = 0.0
	await physics_frames(TICKS_PER_SECOND)
	var car: Car = _round.cars[1]
	_place(car, 60.0, _track.track_width * 0.5 - 1.2)
	_place(_round.cars[0], 60.0, 0.0)
	_place(_round.cars[2], 140.0, 0.0)
	var from := car.global_position

	# Act
	var farthest := 0.0
	for i in 8 * TICKS_PER_SECOND:
		await physics_frames(1)
		farthest = maxf(farthest, car.global_position.distance_to(from))

	# Assert
	assert_true(farthest > 6.0, "only got %.1f m from the wall in 8 s" % farthest)
	_round.free()


func test_derby_bot_leaves_alone_whoever_it_got_nowhere_with() -> void:
	# Arrange
	_start(HILL.Contest.DERBY, 2)
	await physics_frames(2)
	var car: Car = _round.cars[1]
	var bot: Node = car.get_node("Derby")
	_place(car, 60.0, 0.0)
	_place(_round.cars[0], 70.0, 0.0)
	_place(_round.cars[2], 75.0, 1.0)

	# Act
	bot._given_up[_round.cars[0].get_instance_id()] = bot._clock + 5.0
	bot._choose_target()

	# Assert
	assert_true(bot.target == _round.cars[2], "went for the same car again")
	_round.free()


func test_derby_bots_get_going_on_snow() -> void:
	# Arrange
	_start(HILL.Contest.DERBY, 4, RaceTrack.Layout.ARENA, RaceTrack.Paving.SNOW)
	_round.countdown = 0.1
	var stuck := [0]
	var hits := [0]
	for i in range(1, 5):
		var car: Car = _round.cars[i]
		car.get_node("Derby").stuck.connect(func() -> void: stuck[0] += 1)
		car.impacted.connect(func(_point, _normal, _impulse, _damage) -> void: hits[0] += 1)

	# Act
	await physics_frames(25 * TICKS_PER_SECOND)

	# Assert
	# One bot in ten gets stuck once a minute by chance; without the drivers'
	# care on snow it was once every three seconds.
	assert_true(stuck[0] <= 3, "stuck %d times" % stuck[0])
	assert_true(hits[0] > 0, "nobody hit anybody")
