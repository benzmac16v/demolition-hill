# SPDX-License-Identifier: GPL-3.0-or-later
# The bots' personalities: that they can be told apart by how they drive, and
# that wherever one is named by a file or another computer it's checked.
# The rounds are as short as shows it on every seed tried; compare_bots.gd has
# the long ones.
extends "res://tests/test_base.gd"

const FieldLog := preload("res://tests/field_log.gd")
const Kind := BotPersonality.Kind
const HILL := 0
const RACE := 1
const DERBY := 2


func cleanup() -> void:
	super()
	Game.field = BotField.new()
	Game.round_config = {}


## What `measure` makes of a round of `seconds`, per car, by who drives it.
func _round(contest: int, drivers: Array, seed_value: int, seconds: float, measure: Callable, prepare := Callable()) -> Dictionary:
	var log := FieldLog.new()
	log.start(tree, contest, drivers, seed_value)
	if prepare.is_valid():
		for i in drivers.size():
			prepare.call(log.car(i))
	await log.run(tree, seconds)
	var means := {}
	for i in drivers.size():
		means[drivers[i]] = means.get(drivers[i], 0.0) + float(measure.call(log, i)) / drivers.count(drivers[i])
	log.stop()
	return means


func test_clean_racer_gets_farther_than_a_rookie() -> void:
	var metres := await _round(RACE, [Kind.CLEAN, Kind.ROOKIE], 1, 25.0, func(log, i): return log.metres[i])

	assert_true(metres[Kind.CLEAN] > metres[Kind.ROOKIE] * 1.03, "went %s m" % metres)


func test_bullies_run_into_each_other_far_more_than_clean_racers() -> void:
	var hits := {}
	for kind in [Kind.BULLY, Kind.CLEAN]:
		hits.merge(await _round(RACE, [kind, kind, kind, kind], 1, 30.0, func(log, i): return log.made[i]))

	assert_true(hits[Kind.BULLY] >= 0.5 and hits[Kind.BULLY] > hits[Kind.CLEAN] * 2.0, "hit %s cars each" % hits)


func test_survivor_outlasts_a_bully_with_a_boiling_engine() -> void:
	# Arrange: no radiator and not much engine, so that who looks after it shows
	# before the officials want to see a hit.
	var boil := func(car: Car) -> void:
		var health := car.get_damage_state()
		health[Car.Zone.RADIATOR] = 0
		health[Car.Zone.ENGINE] = 18
		car.set_damage_state(health)

	# Act
	var lead := 0.0
	for seed_value in [1, 2, 3]:
		var drivers := [Kind.SURVIVOR, Kind.BULLY, Kind.SURVIVOR, Kind.BULLY]
		if seed_value == 2:
			drivers.reverse()
		var lasted := await _round(DERBY, drivers, seed_value, 40.0, func(log, i): return log.lasted[i], boil)
		lead += (lasted[Kind.SURVIVOR] - lasted[Kind.BULLY]) / 3.0

	# Assert
	assert_true(lead > 3.0, "survivors lasted %.1f s longer" % lead)


## How often `kind` does `act` in ten minutes of nothing but turns, without a race.
func _slips(kind: int, act: int) -> int:
	var car: Car = spawn(preload("res://scenes/vehicles/sedan.tscn").instantiate())
	car.linear_velocity = -car.global_basis.z * 15.0
	await physics_frames(2)  # for the car to know how fast it goes
	car.angular_velocity = Vector3.UP * 0.5
	var mood := BotMood.new(car, BotPersonality.of(kind), 1)
	var count := 0
	for i in 600 * 60:
		var was := mood._act_left
		mood.update(1.0 / 60.0)
		count += int(mood._act == act and mood._act_left > was)
	return count


func test_hothead_slips_up_far_more_than_an_old_hand() -> void:
	var hothead := await _slips(Kind.HOTHEAD, BotMood.Act.SPIN)
	var old_hand := await _slips(Kind.OLD_HAND, BotMood.Act.SPIN)

	assert_true(hothead >= 10 and old_hand == 0, "the hothead %d times, the old hand %d" % [hothead, old_hand])


func test_showman_shows_off_and_an_old_hand_does_not() -> void:
	var showman := await _slips(Kind.SHOWMAN, BotMood.Act.FLICK)
	var old_hand := await _slips(Kind.OLD_HAND, BotMood.Act.FLICK)

	assert_true(showman >= 20 and old_hand == 0, "the showman %d times, the old hand %d" % [showman, old_hand])


func test_hothead_that_slips_up_goes_round() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, RACE, [Kind.HOTHEAD], 1)
	log.driver(0).mood.who.spins = 60.0  # at the first turn

	# Act
	await log.run(tree, 20.0)

	# Assert
	assert_true(log.spins[0] > 0, "kept it straight")
	log.stop()


func test_showman_that_shows_off_goes_sideways_and_not_round() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, RACE, [Kind.SHOWMAN], 1)
	log.driver(0).mood.who.flicks = 60.0  # at every turn

	# Act
	await log.run(tree, 25.0)

	# Assert
	assert_true(log.sideways[0] > 0.5, "sideways for %.1f s" % log.sideways[0])
	assert_true(log.spins[0] == 0, "spun")
	log.stop()


func test_driver_in_the_mood_honks_with_nobody_in_the_way() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, RACE, [Kind.SHOWMAN, Kind.CLEAN], 1)
	var car := log.car(0)

	# Act
	var before := BotHorns.wants_to(car, [car])
	log.driver(0).mood._toot_left = 1.0

	# Assert
	assert_true(not before, "honks at nothing")
	assert_true(BotHorns.wants_to(car, [car]), "keeps quiet")
	assert_true(not BotHorns.wants_to(log.car(1), [log.car(1)]), "the other one honks for it")
	log.stop()


func test_old_hand_saves_the_radiator_by_backing_into_people() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, DERBY, [Kind.OLD_HAND, Kind.CLEAN], 4)
	await physics_frames(4)
	var old_hand: Node = log.driver(0)
	var other: Node = log.driver(1)

	# Act: the same thing for both, somebody off to the side and a bit behind.
	for bot in [[old_hand, 1], [other, 0]]:
		var victim: Car = log.car(bot[1])
		victim.global_position = bot[0]._car.to_global(Vector3(6.0, 0.0, 3.0))
		bot[0]._given_up.clear()
		bot[0]._choose_target()

	# Assert
	assert_true(old_hand._backwards, "the old hand goes at them nose first")
	assert_true(not other._backwards, "so does everybody else")
	log.stop()


func test_survivor_stays_away_until_the_officials_want_a_hit() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, DERBY, [Kind.SURVIVOR, Kind.BULLY, Kind.BULLY, Kind.BULLY], 4)
	await physics_frames(4)
	var survivor: Node = log.driver(0)

	# Act
	var early: bool = survivor._stays_away()
	var bully: bool = log.driver(1)._stays_away()
	log.round_node.derby._since_hit[1] = log.round_node.derby.hit_seconds - 10.0
	var late: bool = survivor._stays_away()

	# Assert
	assert_true(early and not bully, "survivor away %s, bully away %s" % [early, bully])
	assert_true(not late, "would be thrown out for hiding")
	log.stop()


func test_hothead_goes_after_whoever_hit_it_and_lets_it_go_again() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, RACE, [Kind.HOTHEAD, Kind.CLEAN], 4)
	await physics_frames(4)
	var mood: BotMood = log.driver(0).mood
	log.car(1).global_position = log.car(0).global_position + log.car(0).global_basis.x * 2.5

	# Act
	mood._on_impacted(Vector3.ZERO, Vector3.ZERO, 5000.0, 1.0)
	var held := mood.enemy
	mood.update(mood.who.grudge + 1.0)

	# Assert
	assert_true(held == log.car(1), "no grudge")
	assert_true(mood.enemy == null, "still holding it")
	log.stop()


func test_a_nudge_or_its_own_doing_makes_no_enemy() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, RACE, [Kind.HOTHEAD, Kind.CLEAN], 4)
	await physics_frames(4)
	var mood: BotMood = log.driver(0).mood
	log.car(1).global_position = log.car(0).global_position + log.car(0).global_basis.x * 2.5

	# Act, Assert
	mood._on_impacted(Vector3.ZERO, Vector3.ZERO, 100.0, 0.0)
	assert_true(mood.enemy == null, "upset about a nudge")
	mood._velocity = log.car(0).global_basis.x * 10.0
	mood._on_impacted(Vector3.ZERO, Vector3.ZERO, 5000.0, 1.0)
	assert_true(mood.enemy == null, "blames the car it ran into")
	log.stop()


func test_bot_without_a_personality_drives_as_bots_always_did() -> void:
	var log := FieldLog.new()
	log.start(tree, RACE, [-1, Kind.CLEAN], 4)

	assert_true(log.driver(0).mood == null and log.driver(0).pace == 1.0, "somebody is at the wheel")
	assert_true(log.driver(1).mood.who.kind == Kind.CLEAN, "nobody is at the other one's")
	log.stop()


func test_harder_fields_are_faster_fiercer_and_make_fewer_mistakes() -> void:
	for kind in BotPersonality.NAMES.size():
		var easy := BotPersonality.of(kind, BotPersonality.Level.EASY)
		var hard := BotPersonality.of(kind, BotPersonality.Level.HARD)
		assert_true(easy.pace < hard.pace and easy.aggression < hard.aggression, "%s is no better on hard" % BotPersonality.NAMES[kind])
		assert_true(easy.spins >= hard.spins and easy.lifts >= hard.lifts, "%s slips up more on hard" % BotPersonality.NAMES[kind])


func test_mixed_field_has_every_kind_and_follows_its_seed() -> void:
	for seed_value in range(1, 20):
		var seats := BotField.mixed(seed_value)
		for kind in BotPersonality.NAMES.size():
			assert_true(seats.slice(0, 7).has(kind), "seed %d: no %s in the first seven" % [seed_value, BotPersonality.NAMES[kind]])
		assert_true(seats.size() == BotField.MOST and seats == BotField.mixed(seed_value), "seed %d isn't the same twice" % seed_value)


func test_typical_pace_and_aggression_are_those_of_a_mixed_field() -> void:
	var pace := 0.0
	var aggression := 0.0
	for kind in BotPersonality.NAMES.size():
		pace += BotPersonality.of(kind).pace / BotPersonality.NAMES.size()
		aggression += BotPersonality.of(kind).aggression / BotPersonality.NAMES.size()

	assert_almost(pace, BotPersonality.TYPICAL_PACE, "pace", 0.01)
	assert_almost(aggression, BotPersonality.TYPICAL_AGGRESSION, "aggression", 0.02)


func test_picked_drivers_reach_the_round_by_every_way_of_choosing() -> void:
	var field := BotField.new()
	field.drivers = BotField.Drivers.SAME
	field.same_driver = Kind.BULLY
	assert_true(field.lineup(15).all(func(bot): return bot.driver == Kind.BULLY), "not all bullies")

	field.drivers = BotField.Drivers.EACH
	field.each_driver[1] = Kind.ROOKIE
	var bots := field.lineup(3)
	assert_true(bots[1].driver == Kind.ROOKIE and bots[0].driver >= 0 and bots[2].driver >= 0, "got %s" % [bots])


func test_drivers_and_skill_come_back_from_a_settings_file_and_nonsense_does_not() -> void:
	# Arrange
	var field := BotField.new()
	field.drivers = BotField.Drivers.EACH
	field.same_driver = Kind.OLD_HAND
	field.each_driver[2] = Kind.SHOWMAN
	field.level = BotPersonality.Level.HARD
	var config := ConfigFile.new()

	# Act
	field.save(config)
	var back := BotField.new()
	back.load_from(config)
	var odd := ConfigFile.new()
	for key in ["drivers", "same_driver", "each_driver", "level"]:
		odd.set_value(BotField.SECTION, key, [{"x": 1}, "pope", 77])
	var worse := BotField.new()
	worse.load_from(odd)

	# Assert
	assert_true(back.drivers == field.drivers and back.same_driver == field.same_driver and back.each_driver == field.each_driver and back.level == field.level, "came back different")
	assert_true(worse.drivers == BotField.Drivers.MIXED and worse.level == BotPersonality.Level.NORMAL and worse.each_driver.all(func(who): return who == -1), "took nonsense")
	assert_true(worse.lineup(15).all(func(bot): return bot.driver >= 0), "a field with nobody at the wheel")


func test_drivers_from_the_network_are_checked() -> void:
	var bot := {"kind": "bot", "name": "Rusty"}
	for raw in [99, -5, "bully", null, 2.0]:
		var cars: Array = Game._validated_cars([bot.merged({"driver": raw})])
		assert_true(cars[0].driver == -1, "took %s for a driver" % [raw])
	assert_true(Game._validated_cars([bot.merged({"driver": Kind.BULLY})])[0].driver == Kind.BULLY, "lost a real one")


func test_results_say_who_drove_what() -> void:
	# Arrange
	var log := FieldLog.new()
	log.start(tree, DERBY, [Kind.OLD_HAND, -1], 4)

	# Assert
	assert_true(log.round_node.car_title(1) == "B0 (old hand, Sedan)", "shown as %s" % log.round_node.car_title(1))
	assert_true(log.round_node.car_title(2) == "B1", "shown as %s" % log.round_node.car_title(2))
	assert_true(log.round_node.car_title(0) == "You", "the player is %s" % log.round_node.car_title(0))
	log.stop()


func test_guests_read_the_bots_in_the_lobby() -> void:
	var text := LobbyPanel.describe_bots({"field": [["Rusty", "Wagon", Kind.BULLY], ["Dent", "Van", 99]]})

	assert_true("Rusty (Bully, Wagon)" in text and "Dent (Van)" in text, "got '%s'" % text)
	assert_true(LobbyPanel.describe_bots({"field": "x"}) == "", "made something of nonsense")


func test_career_rivals_are_a_mixed_bunch() -> void:
	# Arrange
	var career := Career.new("", 7)
	career.cars.append({"style": 0, "paint": Color.RED, "number": 5, "health": PackedByteArray([100, 100, 100, 100, 100, 100, 100, 100, 100, 100]), "job": -1})

	# Act
	var config := career.round_config({"contest": 1, "league": 2, "layout": 0, "paving": 0, "daytime": 0, "weather": 0})

	# Assert
	var kinds := {}
	for spec in config.cars.slice(1):
		kinds[spec.get("driver", -1)] = true
	assert_true(kinds.size() == BotPersonality.NAMES.size() and not kinds.has(-1), "only %s" % [kinds.keys()])
