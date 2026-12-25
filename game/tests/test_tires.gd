# SPDX-License-Identifier: GPL-3.0-or-later
# Tires: what each set does on each track, picking and buying them, and that
# they reach the wheels.
extends "res://tests/test_base.gd"

const NET_SESSION := preload("res://scripts/net/net_session.gd")
const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const MENU := preload("res://scenes/menu/main_menu.tscn")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const ICE := 10


## Average friction where cars drive on the real track.
func _real_grip(kind: int, paving: int, weather: int) -> float:
	var track := RaceTrack.new()
	track.paving = paving
	track.weather = weather
	spawn(track)
	var ground := TrackGround.build(track)
	var sum := 0.0
	for i in 200:
		sum += ground.get_friction(track.point_at(track.lap_length() * i / 200.0, -5.0 + (i % 5) * 1.5), kind, Tires.PACE)
	track.free()
	return sum / 200.0


func test_menu_figures_match_the_real_ground() -> void:
	for condition: Array in Tires.CONDITIONS:
		var usual := _real_grip(0, condition[0], condition[1])
		for kind in range(1, Tires.NAMES.size()):
			assert_almost(Tires.gain(kind, condition[0], condition[1]), _real_grip(kind, condition[0], condition[1]) / usual,
				"%s in %s" % [Tires.NAMES[kind], condition], 0.04)


func test_every_set_but_the_all_terrains_is_best_somewhere() -> void:
	var best := Tires.CONDITIONS.map(func(condition): return Tires.best(condition[0], condition[1]))

	assert_true(best == [Tires.Kind.DIRT, Tires.Kind.MUD, Tires.Kind.SLICKS, Tires.Kind.RAIN, Tires.Kind.SNOW], "best are %s" % [best])


func test_studs_stop_a_real_car_shorter_on_ice() -> void:
	# Arrange
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", ICE)
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 2.0, 600.0)
	collider.shape = box
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)
	var cars: Array[Car] = []
	for kind in [Tires.Kind.ALL_TERRAIN, Tires.Kind.SNOW]:
		var car: Car = SEDAN.instantiate()
		car.tires = kind
		car.audio_enabled = false
		car.position = Vector3(cars.size() * 30.0, 0.75, 200.0)
		spawn(car)
		cars.append(car)
	await physics_frames(90)

	# Act
	for car in cars:
		car.linear_velocity = Vector3(0.0, 0.0, -6.0)
	for i in 720:  # on ice even this takes five seconds
		for car in cars:
			car.set_driver_input(0.0, 1.0 if car.linear_velocity.length() > 0.5 else 0.0, 0.0, false)
		await tree.physics_frame

	# Assert
	var gone := cars.map(func(car): return 200.0 - car.global_position.z)
	assert_true(gone[1] < gone[0] * 0.8, "studs took %.1f m, all-terrains %.1f m" % [gone[1], gone[0]])


func test_tires_from_the_network_are_checked() -> void:
	assert_true(NET_SESSION._entry("x", {"tires": 4}).tires == 4, "choice lost")
	for bad in [null, "Slicks", 2.0, {}]:
		assert_true(NET_SESSION._entry("x", {"tires": bad}).tires == 0, "accepted %s" % str(bad))
	for bad in [-3, 99]:
		assert_true(NET_SESSION._entry("x", {"tires": bad}).tires in range(Tires.NAMES.size()), "accepted %d" % bad)


func test_the_chosen_tires_are_on_the_car() -> void:
	var game: Node = tree.root.get_node("Game")
	var specs: Array = game._cars_for({1: NET_SESSION._entry("You", {"tires": Tires.Kind.MUD})}, 0)
	game.round_config = {"cars": specs}

	var round_node: Node = HILL_ROUND.instantiate()
	spawn(round_node)
	game.round_config = {}
	await physics_frames(2)

	assert_true(round_node.player.tires == Tires.Kind.MUD, "on set %d" % round_node.player.tires)
	round_node.free()


func test_menu_marks_the_best_set_for_the_track() -> void:
	# Arrange
	var game: Node = tree.root.get_node("Game")
	var kept: Array = [game.paving, game.weather]
	game.paving = RaceTrack.Paving.PAVED
	game.weather = Conditions.Weather.RAIN

	# Act
	var menu: Control = MENU.instantiate()
	spawn(menu)
	var list: OptionButton = menu._tire_lists[0][0]

	# Assert
	assert_true(list.item_count == Tires.NAMES.size(), "%d sets" % list.item_count)
	for kind in list.item_count:
		assert_true(list.get_item_text(kind).contains("best here") == (kind == Tires.Kind.RAIN), list.get_item_text(kind))
	game.paving = RaceTrack.Paving.SNOW
	menu.refresh_round_options()
	assert_true(list.get_item_text(Tires.Kind.SNOW).contains("best here"), "didn't follow the track")
	game.paving = kept[0]
	game.weather = kept[1]
	menu.free()


func test_career_sells_each_set_once_and_races_on_it() -> void:
	# Arrange
	var career := Career.new("", 5)
	career.money = 5000
	career.buy(0)
	career.money = Tires.PRICES[Tires.Kind.RAIN]

	# Act / Assert
	assert_true(not career.fit_tires(Tires.Kind.RAIN), "fitted a set that isn't theirs")
	assert_true(career.buy_tires(Tires.Kind.RAIN) and career.money == 0 and career.fitted == Tires.Kind.RAIN, "$%d left" % career.money)
	assert_true(not career.buy_tires(Tires.Kind.SLICKS), "bought with no money")
	career.money = 5000
	assert_true(not career.buy_tires(Tires.Kind.RAIN) and not career.buy_tires(99) and career.money == 5000, "bought twice")
	assert_true(career.round_config(career.events[0]).cars[0].tires == Tires.Kind.RAIN, "not on the car")
	assert_true(career.fit_tires(0) and career.fitted == 0, "can't go back")


func test_career_remembers_tires_and_reads_older_saves() -> void:
	var career := Career.new("", 5)
	career.money = 5000
	career.buy_tires(Tires.Kind.MUD)
	career.buy_tires(Tires.Kind.SNOW)
	career.fit_tires(Tires.Kind.MUD)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(career.to_dict()))
	var copy := Career.new("", 6)

	assert_true(copy.from_dict(saved) and copy.tires == career.tires and copy.fitted == Tires.Kind.MUD, "came back as %s on %d" % [copy.tires, copy.fitted])
	saved.tires = [1.0, "x", 77.0, 1.0]
	saved.fitted = 3.0
	assert_true(copy.from_dict(saved) and copy.tires == [0, 1] and copy.fitted == 0, "took %s on %d" % [copy.tires, copy.fitted])
	saved.erase("tires")
	saved.erase("fitted")
	assert_true(copy.from_dict(saved) and copy.tires == [0] and copy.fitted == 0, "an older save has %s" % [copy.tires])


func test_better_leagues_bring_the_right_tires() -> void:
	var career := Career.new("", 5)
	career.money = 90000
	career.buy(0)
	var share := func(league: int) -> float:
		var right := 0
		var all := 0
		for i in 30:
			var event := {"contest": 1, "league": league, "layout": 0, "paving": 2, "daytime": 0, "weather": 0}
			for rival: Dictionary in career.round_config(event).cars.slice(1):
				all += 1
				right += int(rival.tires == Tires.Kind.SNOW)
		return float(right) / all

	assert_true(share.call(0) < 0.35, "the backyard is on studs")
	assert_true(share.call(4) > 0.85, "the national final isn't")


func test_a_bot_keeps_its_nose_forward_on_snow() -> void:
	# It used to fishtail out of every turn until it spun.
	var game: Node = tree.root.get_node("Game")
	game.round_config = {"seed": 5, "contest": 1, "paving": RaceTrack.Paving.SNOW, "cars": [
		{"kind": "human", "peer": 1, "name": "A", "paint": Color.RED, "style": 0, "number": 1},
		{"kind": "bot", "peer": 0, "name": "B", "paint": Color.RED, "style": 0, "number": 2}]}
	var round_node: Node = HILL_ROUND.instantiate()
	spawn(round_node)
	game.round_config = {}
	var bot: Car = round_node.cars[1]
	var worst := 0.0
	for i in 40 * 120:
		await tree.physics_frame
		if bot.linear_velocity.length() > 5.0:
			worst = maxf(worst, rad_to_deg(bot.linear_velocity.angle_to(-bot.global_basis.z)))
	assert_true(worst < 45.0, "slid %.0f degrees sideways" % worst)
	assert_true(round_node._track.where(bot).x > 0.0 and bot.linear_velocity.length() > 5.0, "stopped")
	round_node.free()
