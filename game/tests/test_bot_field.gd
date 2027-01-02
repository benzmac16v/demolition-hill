# SPDX-License-Identifier: GPL-3.0-or-later
# What the bots drive: the host's picks, what's left to chance, and what a
# settings file or another computer may say about it.
extends "res://tests/test_base.gd"

const SEDAN := CarBodyBuilder.Style.SEDAN
const WAGON := CarBodyBuilder.Style.WAGON
const VAN := CarBodyBuilder.Style.VAN
const HILL := preload("res://scenes/hill/hill_round.gd")
const HEARSE := "{\"name\": \"Hearse\", \"base\": \"wagon\"}"


func _styles(field: BotField, count := BotField.MOST, mine := SEDAN) -> Array:
	return field.lineup(count, mine).map(func(bot): return bot.style)


func _saved(values: Dictionary) -> BotField:
	var config := ConfigFile.new()
	for key in values:
		config.set_value(BotField.SECTION, key, values[key])
	var field := BotField.new()
	field.load_from(config)
	return field


func cleanup() -> void:
	super()
	Game.contest = HILL.Contest.HILL
	Game.trucks = 0
	Net.local_look.style = SEDAN
	Game.field = BotField.new()
	Game.bot_count = 3
	CarCatalog.unlist()


func test_lineup_all_the_same_gives_everyone_that_car_and_another_name() -> void:
	var field := BotField.new()
	field.cars = BotField.Cars.SAME
	field.same_car = CarCatalog.id_of(VAN)

	var bots := field.lineup(BotField.MOST)

	assert_true(bots.all(func(bot): return bot.style == VAN), "drives %s" % [_styles(field)])
	var names := {}
	for bot in bots:
		names[bot.name] = true
	assert_true(names.size() == BotField.MOST, "%d names for %d bots" % [names.size(), BotField.MOST])


func test_lineup_same_as_mine_follows_the_hosts_car() -> void:
	var field := BotField.new()
	field.cars = BotField.Cars.SAME

	assert_true(_styles(field, 2, WAGON) == [WAGON, WAGON], "got %s" % [_styles(field, 2, WAGON)])
	assert_true(_styles(field, 2, VAN) == [VAN, VAN], "didn't follow a change")


func test_lineup_random_varies_and_stays_until_drawn_again() -> void:
	var field := BotField.new()
	field.draw_again(5)
	var first := _styles(field)

	assert_true(_styles(field) == first, "changed by looking")
	field.draw_again(6)
	assert_true(_styles(field) != first, "another draw, the same cars")
	assert_true(first.any(func(style): return style != first[0]), "all alike")


func test_picks_for_each_bot_survive_fewer_and_more_bots() -> void:
	var field := BotField.new()
	field.cars = BotField.Cars.EACH
	field.each_car[0] = CarCatalog.id_of(WAGON)
	field.each_car[4] = CarCatalog.id_of(VAN)
	var before := _styles(field, 6)

	var fewer := _styles(field, 2)
	var again := _styles(field, 6)

	assert_true(fewer.size() == 2 and fewer[0] == WAGON, "got %s" % [fewer])
	assert_true(again == before and again[4] == VAN, "%s became %s" % [before, again])


func test_lineup_from_a_set_draws_nothing_else() -> void:
	var field := BotField.new()
	field.cars = BotField.Cars.SOME
	field.some_cars.assign([CarCatalog.id_of(WAGON), CarCatalog.id_of(VAN), "gone/hearse"])

	for round_number in range(1, 20):
		field.draw_again(round_number)
		assert_true(_styles(field).all(func(style): return style in [WAGON, VAN]), "drew %s" % [_styles(field)])


func test_lineup_from_an_empty_set_draws_from_everything() -> void:
	var field := BotField.new()
	field.cars = BotField.Cars.SOME
	field.some_cars.assign(["gone/hearse"])

	assert_true(_styles(field).size() == BotField.MOST, "no cars for them")


func test_mod_car_can_be_picked_and_falls_back_to_random_without_its_mod() -> void:
	# Arrange
	var hearse := CarCatalog.admit("rusty/hearse", HEARSE, PackedStringArray(), true)
	var field := BotField.new()
	field.cars = BotField.Cars.SAME
	field.same_car = "rusty/hearse"
	assert_true(_styles(field, 3) == [hearse, hearse, hearse], "with the mod: %s" % [_styles(field, 3)])

	# Act
	CarCatalog.unlist()
	var without := _styles(field)

	# Assert
	assert_true(not hearse in without and without.all(CarCatalog.is_ours), "without it: %s" % [without])
	assert_true(field.same_car == "rusty/hearse", "the pick is forgotten")


func test_choices_come_back_from_a_settings_file() -> void:
	# Arrange
	var field := BotField.new()
	field.cars = BotField.Cars.EACH
	field.each_car[3] = "wagon"
	field.some_cars.assign(["van"])
	var config := ConfigFile.new()

	# Act
	field.save(config)
	var text := config.encode_to_text()
	var read := ConfigFile.new()
	read.parse(text)
	var back := BotField.new()
	back.load_from(read)

	# Assert
	assert_true(back.cars == field.cars and back.same_car == field.same_car and back.each_car == field.each_car and back.some_cars == field.some_cars, "came back as %s" % text)


func test_nonsense_in_a_settings_file_leaves_a_field_that_works() -> void:
	for values: Dictionary in [
		{"cars": 99, "same_car": 7, "each_car": "all", "some_cars": {"a": 1}},
		{"cars": "x", "each_car": [1, null, "nope", "wagon"], "some_cars": [3, [], "nope"]},
		{"cars": 2, "each_car": range(500), "same_car": "x".repeat(5000)},
		{"cars": 1, "same_car": null}, {"cars": -1}, {"cars": 3, "some_cars": []}, {"cars": 2.0},
	]:
		var field := _saved(values)
		var bots := field.lineup(BotField.MOST)
		assert_true(bots.size() == BotField.MOST and bots.all(func(bot): return bot.style >= 0 and bot.style < CarCatalog.count()), "%s gave %s" % [values, bots])


func test_field_from_the_network_keeps_only_bots_and_plain_text() -> void:
	var read := BotField.read([["Rusty", "Wagon", 2], "x", ["Dent"], [1, 2, 3], ["A\n\u202E", "y".repeat(500), 99], null])

	assert_true(read.size() == 2 and read[0] == ["Rusty", "Wagon", 2], "read %s" % [read])
	assert_true(read[1][0] == "A" and read[1][1].length() <= CarCatalog.MAX_NAME and read[1][2] == -1, "read %s" % [read[1]])
	assert_true(BotField.read(range(5000)).is_empty() and BotField.read({"a": 1}).is_empty(), "nonsense became bots")


func test_round_gets_the_cars_the_lobby_showed_with_other_numbers_and_paint() -> void:
	# Arrange
	Game.field.cars = BotField.Cars.SAME
	Game.field.same_car = "wagon"

	# Act
	var cars: Array = Game._cars_for({1: Net._entry("You", Net.local_look)}, 15).slice(1)

	# Assert
	assert_true(cars.size() == 15 and cars.all(func(car): return car.style == WAGON), "not all wagons")
	var numbers := {}
	var paints := {}
	for car in cars:
		numbers[car.number] = true
		paints[car.paint] = true
	assert_true(numbers.size() == 15 and paints.size() > 3, "%d numbers, %d paints" % [numbers.size(), paints.size()])


func test_every_event_starts_with_the_cars_that_were_picked() -> void:
	for contest in 4:
		# Arrange
		Game.field.cars = BotField.Cars.EACH
		Game.field.each_car[0] = "van"
		Game.field.each_car[1] = "wagon"
		Game.round_config = {"contest": contest, "seed": 3, "cars": Game._cars_for({1: Net._entry("You", Net.local_look)}, 2)}

		# Act
		var round_node: Node = load("res://scenes/hill/hill_round.tscn").instantiate()
		spawn(round_node)
		Game.round_config = {}

		# Assert
		assert_true(round_node.cars.slice(1).map(func(car): return car.body_style) == [VAN, WAGON], "event %d" % contest)
		round_node.free()


## The cars the lobby shows, and those of the round that starts with them.
func _shown_and_driven(contest: int, trucks: int) -> Array:
	Game.contest = contest
	Game.trucks = trucks
	Game.bot_count = 15
	var shown := Game.next_bots().map(func(bot): return bot.style)
	Game.round_config = {"seed": 3, "cars": Game._cars_for({1: Net._entry("You", Net.local_look)}, 15)}.merged(Game.picks())
	var round_node: Node = load("res://scenes/hill/hill_round.tscn").instantiate()
	spawn(round_node)
	Game.round_config = {}
	var driven := []
	for i in round_node.cars.size():
		if round_node.car_specs[i].kind == "bot":
			driven.append(round_node.cars[i].body_style)
	round_node.free()
	return [shown, driven]


func test_same_as_mine_with_a_truck_shows_the_car_it_becomes_in_a_race() -> void:
	# Arrange
	Net.local_look.style = MonsterTruck.ours()[0]
	Game.field.cars = BotField.Cars.SAME

	# Act
	var race := _shown_and_driven(HILL.Contest.RACE, 1)
	var derby := _shown_and_driven(HILL.Contest.DERBY, 1)

	# Assert
	assert_true(race[0] == race[1] and race[0].all(func(style): return style == CarBodyBuilder.Style.SUV), "shows %s, drives %s" % race)
	assert_true(derby[0] == derby[1] and derby[0].all(func(style): return style == MonsterTruck.ours()[0]), "in the derby, shows %s, drives %s" % derby)


func test_freestyle_shows_the_trucks_the_bots_bring_and_nobody_in_particular() -> void:
	# Arrange
	Game.field.cars = BotField.Cars.SAME
	Game.field.same_car = "van"
	Game.field.drivers = BotField.Drivers.SAME

	# Act
	var cars := _shown_and_driven(HILL.Contest.MONSTER, 0)

	# Assert
	assert_true(cars[0] == cars[1] and cars[0].all(CarCatalog.is_monster), "shows %s, drives %s" % cars)
	assert_true(Game.next_bots().all(func(bot): return bot.driver == BotField.ANYBODY), "claims a personality")
	var told := LobbyPanel.describe_bots({"field": BotField.describe(Game.next_bots()), "level": BotPersonality.Level.HARD})
	assert_true(told.begins_with("Bots: Rusty (") and not "Clean" in told, "guests read '%s'" % told)


func test_derby_shows_who_rolled_a_truck_and_leaves_picked_cars_alone() -> void:
	# Arrange
	Game.field.draw_again(5)

	# Act
	var random := _shown_and_driven(HILL.Contest.DERBY, 1)
	var without := _shown_and_driven(HILL.Contest.DERBY, 0)
	Game.field.cars = BotField.Cars.SAME
	Game.field.same_car = "van"
	var picked := _shown_and_driven(HILL.Contest.DERBY, 1)

	# Assert
	var trucks: int = random[0].filter(CarCatalog.is_monster).size()
	assert_true(random[0] == random[1] and trucks > 0 and trucks < 15, "%d trucks; shows %s, drives %s" % [trucks, random[0], random[1]])
	assert_true(without[0] == without[1] and not without[0].any(CarCatalog.is_monster), "trucks where they aren't allowed")
	assert_true(picked[0] == picked[1] and picked[0].all(func(style): return style == VAN), "a pick was overruled: %s" % [picked[1]])


func test_every_style_of_ours_is_on_offer_and_no_truck() -> void:
	# Arrange
	Game.field.cars = BotField.Cars.SAME
	var menu := _menu()

	# Act
	menu._open("play")

	# Assert
	var list: OptionButton = menu._fields[0]._same_car
	for style in CarCatalog.OURS:
		assert_true(list.get_item_index(style) >= 0, "no %s" % CarBodyBuilder.style_name(style))
	for truck in MonsterTruck.ours():
		assert_true(list.get_item_index(truck) < 0, "offers %s" % CarBodyBuilder.style_name(truck))


func test_page_hides_the_choosers_in_freestyle_and_brings_them_back() -> void:
	# Arrange
	Game.field.cars = BotField.Cars.EACH
	var menu := _menu()
	menu._open("play")
	var options: FieldOptions = menu._fields[0]

	# Act
	Game.contest = HILL.Contest.MONSTER
	menu.refresh_round_options()
	var hidden := [options._cars, options._drivers, options._level, options._list_scroll].all(func(control): return not control.is_visible_in_tree())
	var said := options._about.visible and options._told.visible
	Game.contest = HILL.Contest.DERBY
	menu.refresh_round_options()

	# Assert
	assert_true(hidden and said, "hidden %s, says why %s" % [hidden, said])
	assert_true(options._cars.is_visible_in_tree() and options._list_scroll.visible and not options._about.visible, "still hidden for the derby")


func _menu(size := Vector2i(1280, 720)) -> Control:
	var screen := SubViewport.new()
	screen.size = size
	spawn(screen)
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	screen.add_child(menu)
	return menu


func test_page_shows_a_chooser_for_each_bot_and_keeps_what_is_picked() -> void:
	# Arrange
	Game.bot_count = 5
	var menu := _menu()
	menu._open("play")
	var options: FieldOptions = menu._fields[0]
	options._cars.item_selected.emit(BotField.Cars.EACH)

	# Act
	var list: OptionButton = options._rows[2][2]
	list.item_selected.emit(list.get_item_index(WAGON))

	# Assert
	assert_true(Game.field.each_car[2] == "wagon" and Game.next_bots()[2].style == WAGON, "picked %s" % Game.field.each_car[2])
	assert_true(options._rows.filter(func(row): return row[0].visible).size() == 5, "not a row for each bot")
	menu._bots_spin.value = 7
	assert_true(options._rows.filter(func(row): return row[0].visible).size() == 7, "no rows for the new bots")
	assert_true(list.get_selected_id() == WAGON, "the pick is gone from the list")


func test_gamepad_reaches_every_chooser_and_leaves_again() -> void:
	# Arrange
	Game.bot_count = 15
	Game.field.cars = BotField.Cars.EACH
	var menu := _menu()
	menu._open("play")
	for i in 3:
		await tree.process_frame
	var options: FieldOptions = menu._fields[0]
	options._cars.grab_focus()
	var reached := {}

	# Act
	for i in 40:
		menu._pad.step(Vector2i.DOWN)
		await tree.process_frame
		var at := menu.get_viewport().gui_get_focus_owner()
		if not options.is_ancestor_of(at):
			break
		reached[at] = true
		assert_true(menu.get_viewport().get_visible_rect().encloses(at.get_global_rect()), "%s is off the screen at %s" % [at, at.get_global_rect()])

	# Assert
	for row in options._rows:
		assert_true(reached.has(row[2]), "never got to %s" % BotField.NAMES[options._rows.find(row)])
	assert_true(not options.is_ancestor_of(menu.get_viewport().gui_get_focus_owner()), "stuck in the list")


func test_pick_whose_mod_is_gone_shows_as_gone_and_is_kept() -> void:
	# Arrange
	Game.field.cars = BotField.Cars.SAME
	Game.field.same_car = "rusty/hearse"
	var menu := _menu()

	# Act
	menu._open("play")

	# Assert
	var list: OptionButton = menu._fields[0]._same_car
	assert_true("gone" in list.get_item_text(list.selected), "shows '%s'" % list.get_item_text(list.selected))
	assert_true(Game.field.same_car == "rusty/hearse", "opening the page changed the pick")
