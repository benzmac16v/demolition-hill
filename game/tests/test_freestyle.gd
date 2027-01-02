# SPDX-License-Identifier: GPL-3.0-or-later
# Monster truck freestyle: the points, the course, and the bots on it.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const TICKS_PER_SECOND := 120
const ALL_WHEELS := 15


func _round(contest: int, bots: int, config := {}) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = bots
	round_node.round_seed = 5
	Game.round_config = TrackCatalog.pack({"contest": contest, "layout": 0}.merged(config))
	spawn(round_node)
	Game.round_config = {}
	return round_node


func _rules() -> FreestyleRules:
	var rules := FreestyleRules.new()
	rules.setup([0, 1])
	return rules


## `seconds` with driver 0 as told and driver 1 parked.
func _run(rules: FreestyleRules, seconds: float, wheels: int, up: float) -> void:
	for i in roundi(seconds * 60.0):
		rules.update(1.0 / 60.0, {0: wheels, 1: ALL_WHEELS}, {0: up, 1: 1.0}, {0: true, 1: true})


func test_flight_counts_when_it_lands_on_its_wheels() -> void:
	var rules := _rules()

	_run(rules, 1.35, 0, 1.0)
	var before: float = rules.points[0]
	_run(rules, 0.1, ALL_WHEELS, 1.0)

	assert_almost(before, 0.0, "points in the air")
	assert_almost(rules.points[0], FreestyleRules.AIR_POINTS, "points for a second", 3.0)


func test_bump_is_no_flight() -> void:
	var rules := _rules()

	_run(rules, 0.2, 0, 1.0)
	_run(rules, 0.1, ALL_WHEELS, 1.0)

	assert_almost(rules.points[0], 0.0, "points")


func test_truck_caught_on_two_wheels_is_a_save() -> void:
	var rules := _rules()

	_run(rules, 0.5, 5, 0.5)
	_run(rules, 0.1, ALL_WHEELS, 1.0)

	assert_almost(rules.points[0], FreestyleRules.SAVE_POINTS, "points")
	assert_true(rules.call_for(0) == "SAVE!", "called %s" % rules.call_for(0))


func test_truck_put_back_by_the_officials_is_no_save() -> void:
	var rules := _rules()

	_run(rules, 0.5, 5, 0.5)
	rules.righted(0)
	_run(rules, 0.1, ALL_WHEELS, 1.0)

	assert_almost(rules.points[0], 0.0, "points")


func test_most_points_wins_when_time_is_up() -> void:
	var rules := _rules()

	rules.crushed(1, 0.5)
	_run(rules, FreestyleRules.LIMIT + 0.1, ALL_WHEELS, 1.0)
	rules.crushed(0, 5.0)

	assert_true(rules.is_finished(), "still going")
	assert_true(rules.order() == [1, 0], "order %s" % [rules.order()])


func test_freestyle_round_has_trucks_round_the_edge_and_junk_in_the_middle() -> void:
	var round_node := _round(HILL.Contest.MONSTER, 3)

	assert_true(round_node.cars.size() == 4 + StuntCourse.MOST_JUNK, "%d cars" % round_node.cars.size())
	for i in round_node.cars.size():
		var car: Car = round_node.cars[i]
		assert_true(CarCatalog.is_monster(car.body_style) == (i < 4), "car %d is a %s" % [i, CarCatalog.id_of(car.body_style)])
		assert_true((car.get_node(^"Details/Cab") as CabInterior).driver.visible == (i < 4), "car %d has somebody in it: %s" % [i, i >= 4])
		assert_true(car.is_alive() == (i < 4), "car %d runs: %s" % [i, car.is_alive()])
	round_node.free()


func test_freestyle_junk_settles_clear_of_the_ramps() -> void:
	var round_node := _round(HILL.Contest.MONSTER, 1)

	await physics_frames(3 * TICKS_PER_SECOND)

	for i in range(2, round_node.cars.size()):
		var car: Car = round_node.cars[i]
		assert_true(car.linear_velocity.length() < 0.1 and car.global_basis.y.y > 0.97, "junk %d is moving or tilted" % i)
	round_node.free()


func test_freestyle_bots_fly_crush_and_stay_in_the_arena() -> void:
	var round_node := _round(HILL.Contest.MONSTER, 3)

	await physics_frames(50 * TICKS_PER_SECOND)

	var scored := 0
	for id in range(1, 4):
		scored += 1 if round_node.points(id) > 100 else 0
		var at: Vector3 = round_node.cars[id].global_position
		assert_true(at.is_finite() and absf(at.x) < 28.0 and absf(at.z) < 41.0 and at.y < 8.0, "bot %d is at %s" % [id, at])
	assert_true(scored >= 2, "only %d of 3 bots scored: %s" % [scored, round_node.freestyle.points])
	var flat: int = round_node.cars.slice(4).filter(func(car): return Array(car.get_top_crush()).max() > 0.2).size()
	assert_true(flat >= 2, "only %d cars driven over" % flat)
	round_node.free()


func test_race_has_no_trucks_even_for_who_picked_one() -> void:
	var truck := MonsterTruck.ours()[0]
	var cars := [{"kind": "human", "peer": 1, "name": "You", "paint": Color.RED, "style": truck, "number": 1}]
	var race := _round(HILL.Contest.RACE, 0, {"cars": cars, "trucks": 1})
	assert_true(race.cars[0].body_style == CarBodyBuilder.Style.SUV, "drives a %s" % CarCatalog.id_of(race.cars[0].body_style))
	race.free()


func test_derby_takes_trucks_only_when_the_host_says_so() -> void:
	var truck := MonsterTruck.ours()[0]
	var cars := [{"kind": "human", "peer": 1, "name": "You", "paint": Color.RED, "style": truck, "number": 1},
		{"kind": "bot", "peer": 0, "name": "B", "paint": Color.RED, "style": 0, "number": 2}]
	for rule in HILL.TRUCK_RULES.size():
		var derby := _round(HILL.Contest.DERBY, 0, {"cars": cars, "trucks": rule})
		assert_true(CarCatalog.is_monster(derby.cars[0].body_style) == (rule == 1), "rule %d: a %s" % [rule, CarCatalog.id_of(derby.cars[0].body_style)])
		assert_true((FlatMetal.of(derby.cars[1]) != null) == (rule == 1), "rule %d: the other car's roof" % rule)
		derby.free()
