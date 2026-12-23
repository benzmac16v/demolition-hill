# SPDX-License-Identifier: GPL-3.0-or-later
# Round flow: countdown, starting grid, scoring, spectating, respawning.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const GAME := preload("res://scripts/autoload/game.gd")
const TICKS_PER_SECOND := 120


func _offline_round(seed_value := 11, bots := 3) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.round_seed = seed_value
	round_node.bot_count = bots
	spawn(round_node)
	return round_node


## Stand-in for a finished round: just what Game.with_result reads.
class FinishedRound:
	extends RefCounted
	var car_specs: Array
	var contest: int
	var _placed: Array

	func _init(specs: Array, placed_ids: Array, event := 0) -> void:
		car_specs = specs
		contest = event
		_placed = placed_ids

	func placed() -> Array:
		return _placed


func test_countdown_holds_everyone_still_then_releases() -> void:
	# Arrange
	var round_node := _offline_round()

	# Act: most of the 3 s countdown.
	await physics_frames(int(2.5 * TICKS_PER_SECOND))
	var truck_speed_during: float = round_node.rig.truck.linear_velocity.length()
	var fastest_car := 0.0
	for car in round_node.cars:
		fastest_car = maxf(fastest_car, car.linear_velocity.length())
	await physics_frames(3 * TICKS_PER_SECOND)

	# Assert
	assert_true(truck_speed_during < 0.5, "truck rolled during the countdown: %.2f m/s" % truck_speed_during)
	assert_true(fastest_car < 0.5, "a car moved during the countdown: %.2f m/s" % fastest_car)
	assert_true(round_node.phase == round_node.Phase.RACING, "round should be racing after the countdown")
	assert_true(round_node.rig.truck.linear_velocity.length() > 1.0, "truck should be under way after GO")


func test_starting_grid_spaces_cars_apart() -> void:
	# Arrange / Act
	var round_node := _offline_round(5, 7)
	await physics_frames(2)

	# Assert
	var closest := INF
	var cars: Array = round_node.cars
	for i in cars.size():
		for j in range(i + 1, cars.size()):
			closest = minf(closest, cars[i].global_position.distance_to(cars[j].global_position))
	assert_true(cars.size() == 8, "expected 8 cars, got %d" % cars.size())
	assert_true(closest > 2.8, "cars spawned %.2f m apart" % closest)


func test_truck_starts_behind_the_grid_most_of_a_lap_ahead() -> void:
	# Arrange / Act
	var round_node := _offline_round(5, 15)
	await physics_frames(2)
	var track: RaceTrack = round_node.get_node("Track")
	var truck_at := track.track_coords(round_node.rig.front_bumper()).x

	# Assert: every car is up the road from the truck, but not yet lapped.
	for i in round_node.cars.size():
		var ahead := track.track_coords(round_node.cars[i].global_position).x - truck_at
		assert_true(ahead > 8.0 and ahead < 45.0, "car %d starts %.1f m ahead of the truck" % [i, ahead])
		assert_true(not round_node.is_lapped(i), "car %d starts a lap down" % i)


func test_grid_order_depends_on_seed() -> void:
	# Arrange
	var orders := {}

	# Act: the player's starting position over a few seeds.
	for seed_value in [1, 2, 3, 4, 5, 6]:
		var round_node := _offline_round(seed_value)
		await physics_frames(1)
		orders[snappedf(round_node.player.global_position.x + round_node.player.global_position.z, 0.1)] = true
		round_node.free()

	# Assert
	assert_true(orders.size() > 1, "the player always starts in the same slot")


func test_scoring_awards_two_points_for_first_and_one_for_second() -> void:
	# Arrange
	var specs := [
		{"kind": "human", "peer": 1, "name": "A"},
		{"kind": "bot", "peer": 0, "name": "Bot1"},
		{"kind": "human", "peer": 7, "name": "B"},
	]
	var base := {"p:B": 3}

	# Act
	var scores := GAME.with_result(base, FinishedRound.new(specs, [2, 1]))

	# Assert
	assert_true(scores.get("p:B") == 5, "winner should go 3 -> 5, got %s" % scores.get("p:B"))
	assert_true(scores.get("bot:Bot1") == 1, "second place should score 1")
	assert_true(not scores.has("p:A"), "non-placing player should score nothing")
	assert_true(base.get("p:B") == 3, "the input scores must not be modified")


func test_no_winner_round_awards_nothing() -> void:
	# Arrange
	var specs := [{"kind": "human", "peer": 1, "name": "A"}]

	# Act
	var scores := GAME.with_result({}, FinishedRound.new(specs, []))

	# Assert
	assert_true(scores.is_empty(), "no-winner round gave points: %s" % scores)


func test_race_pays_three_places_and_no_more() -> void:
	# Arrange
	var specs := []
	for id in 4:
		specs.append({"kind": "human", "peer": id + 1, "name": "P%d" % id})

	# Act
	var scores := GAME.with_result({}, FinishedRound.new(specs, [3, 0, 1, 2], 1))

	# Assert
	assert_true(scores == {"p:P3": 3, "p:P0": 2, "p:P1": 1}, "got %s" % scores)


func test_score_validation_drops_bad_entries() -> void:
	# Arrange
	var raw := {"p2": 4, "p3": "lots", 5: 1, "p4": -20, "p5": 1 << 40}

	# Act
	var clean := GAME._validated_scores(raw)

	# Assert
	assert_true(clean.get("p2") == 4, "valid score lost")
	assert_true(not clean.has("p3") and not clean.has(5), "invalid entries kept")
	assert_true(clean.get("p4") == 0 and clean.get("p5") == 9999, "scores not clamped: %s" % clean)


func test_spectator_cycles_through_trailer_and_live_cars() -> void:
	# Arrange
	var round_node := _offline_round()
	await physics_frames(2)
	round_node._cycle_spectate(0)

	# Act
	var seen := {}
	for i in 6:
		seen[round_node.spectate_name()] = true
		round_node._cycle_spectate(1)

	# Assert
	assert_true(seen.has("the trailer"), "spectator never showed the trailer")
	assert_true(seen.size() >= 4, "spectator only showed %s" % str(seen.keys()))


func test_respawn_avoids_an_occupied_spot() -> void:
	# Arrange: wait for GO, then park car 2 exactly where car 1 would respawn.
	var round_node := _offline_round()
	await physics_frames(int(3.2 * TICKS_PER_SECOND))
	var mover: Car = round_node.cars[1]
	var blocker: Car = round_node.cars[2]
	var track: RaceTrack = round_node.get_node("Track")
	var here := track.lap_fraction(mover.global_position) * track.lap_length()
	var lateral := 4.0 if mover.get_instance_id() % 2 == 0 else -4.0
	blocker.respawn(track.transform_at(here - 40.0, lateral))
	mover.respawn(track.transform_at(here - 40.0, lateral).translated(Vector3(0, 3, 0)))
	await physics_frames(30)

	# Act
	round_node.respawn_car(mover)
	await physics_frames(2)

	# Assert
	var gap: float = mover.global_position.distance_to(blocker.global_position)
	assert_true(gap > 3.0, "respawned %.2f m from another car" % gap)


func test_first_escape_arms_leaving_instead_of_quitting() -> void:
	# Arrange
	var round_node := _offline_round()
	await physics_frames(2)
	var escape := InputEventAction.new()
	escape.action = "pause"
	escape.pressed = true

	# Act
	round_node._unhandled_input(escape)

	# Assert: still in the round, with the confirm window open.
	assert_true(round_node.is_inside_tree(), "first Esc left the round")
	assert_true(round_node.leave_armed > 0.0, "first Esc didn't arm leaving")


func test_leave_confirm_expires() -> void:
	# Arrange
	var round_node := _offline_round()
	round_node.leave_armed = 0.1

	# Act
	await physics_frames(30)

	# Assert
	assert_true(round_node.leave_armed == 0.0, "confirm window never closed")


func test_client_and_host_agree_on_the_starting_grid() -> void:
	# Arrange
	var specs := []
	for i in 8:
		specs.append({"kind": "bot", "peer": 0, "name": "B%d" % i, "paint": Color.RED, "style": 0, "number": i})
	specs[0] = {"kind": "human", "peer": 1, "name": "A", "paint": Color.RED, "style": 0, "number": 1}

	# Act
	var game: Node = tree.root.get_node("Game")
	var grids := []
	for mode in ["OFFLINE", "CLIENT"]:
		var round_node: Node = HILL_ROUND.instantiate()
		game.round_config = {"mode": round_node.Mode[mode], "seed": 11, "cars": specs}
		spawn(round_node)
		grids.append(round_node.cars.map(func(c): return c.position))
	game.round_config = {}

	# Assert
	for i in specs.size():
		assert_true((grids[0][i] as Vector3).distance_to(grids[1][i]) < 0.01, "car %d starts elsewhere on a client" % i)
