# SPDX-License-Identifier: GPL-3.0-or-later
# Career mode: what cars and repairs cost, what events pay, that nobody gets
# stuck, and that damage and money carry over.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _health(value: int) -> PackedByteArray:
	var health := PackedByteArray()
	health.resize(Career.WORTH.size())
	health.fill(value)
	return health


func _car(style: int, value: int) -> Dictionary:
	return {"style": style, "paint": Color.RED, "number": 7, "health": _health(value)}


func _event(contest: int, league := 0) -> Dictionary:
	return {"contest": contest, "league": league, "layout": 0, "paving": 0, "daytime": 0, "weather": 0}


func test_better_condition_costs_more_for_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var last := 0
		for value in [0, 25, 50, 75, 100]:
			var price := Career.price_of(style, _health(value))
			assert_true(price > last, "%s at %d%% costs $%d" % [CarBodyBuilder.STYLE_NAMES[style], value, price])
			last = price


func test_doing_up_wrecks_to_sell_never_pays() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		for value in range(0, 100, 10):
			var car := _car(style, value)
			var spent := Career.price_of(style, car.health) + Career.repair_cost(car, Career.all_zones())
			assert_true(Career.resale(_car(style, 100)) < spent, "%s at %d%% is a gold mine" % [CarBodyBuilder.STYLE_NAMES[style], value])
			assert_true(Career.resale(_car(style, 100)) - Career.resale(car) < Career.repair_cost(car, Career.all_zones()), "repairs pay for themselves")


func test_repair_mends_what_was_paid_for_and_nothing_else() -> void:
	# Arrange
	var career := Career.new("", 5)
	career.cars = [_car(0, 40)] as Array[Dictionary]
	career.money = 1000
	var cost := Career.repair_cost(career.car(), [Car.Zone.ENGINE])

	# Act
	var done := career.repair(0, [Car.Zone.ENGINE])

	# Assert
	assert_true(done and career.money == 1000 - cost and cost > 0, "paid $%d of $%d" % [1000 - career.money, cost])
	assert_true(career.car().health[Car.Zone.ENGINE] == 100 and career.car().health[Car.Zone.FRONT] == 40, "health %s" % [career.car().health])
	career.money = 0
	assert_true(not career.repair(0, [Car.Zone.FRONT]) and career.car().health[Car.Zone.FRONT] == 40, "repaired for free")


func test_winning_pays_and_losing_does_not() -> void:
	var career := Career.new("", 5)
	career.cars = [_car(0, 100)] as Array[Dictionary]
	career.money = 0

	career.settle(_event(2), 0, _health(60))
	var after_win := career.money
	career.settle(_event(2), 5, _health(50))

	assert_true(after_win == Career.LEAGUES[0].purse, "won $%d" % after_win)
	assert_true(career.money == after_win, "paid for losing")
	assert_true(career.car().health == _health(50), "the damage was forgotten")


func test_winning_enough_reaches_every_league_and_the_title() -> void:
	var career := Career.new("", 5)
	career.cars = [_car(0, 100)] as Array[Dictionary]
	var needed := 0
	for league: Dictionary in Career.LEAGUES:
		needed += league.wins

	for i in needed:
		assert_true(not career.champion, "champion after %d wins" % i)
		career.settle(_event(1, career.league), 0, _health(100))

	assert_true(career.champion and career.league == Career.LEAGUES.size() - 1, "still in league %d" % career.league)


func test_wins_below_the_league_pay_but_do_not_promote() -> void:
	var career := Career.new("", 5)
	career.cars = [_car(0, 100)] as Array[Dictionary]
	career.league = 2

	career.settle(_event(1, 0), 0, _health(100))

	assert_true(career.league_wins == 0 and career.wins == 1, "backyard win counted")
	assert_true(career.events.any(func(event): return Career.fee(event) == 0), "nothing free to enter")


func test_nobody_gets_stuck_without_a_car() -> void:
	for sd in range(1, 30):
		# Arrange: broke, with a wreck.
		var career := Career.new("", sd)
		career.league = sd % 5
		career.cars = [_car(sd % CarBodyBuilder.STYLE_NAMES.size(), 0)] as Array[Dictionary]
		career.money = 0

		# Act
		career.settle(_event(0), -1, _health(0))

		# Assert
		var found := career.lot.find_custom(func(offer): return offer.price <= career.money and Career.can_race(offer))
		assert_true(found >= 0 and career.buy(found), "seed %d: nothing to drive" % sd)
		assert_true(career.events.any(func(event): return career.hurdle(event).is_empty()), "seed %d: nothing to enter" % sd)
		career.select(career.cars.size() - 1)
		assert_true(Career.resale(career.car()) == 0, "seed %d: the present sells for $%d" % [sd, Career.resale(career.car())])


func test_new_career_starts_with_a_car_within_reach() -> void:
	for sd in range(1, 60):
		var career := Career.new("", sd)
		assert_true(career.lot.any(func(offer): return offer.price > 0 and offer.price <= career.money and Career.can_race(offer)), "seed %d: nothing for $%d" % [sd, career.money])


func test_buying_takes_the_money_and_selling_keeps_the_right_car() -> void:
	var career := Career.new("", 5)
	career.cars = [_car(0, 100), _car(1, 100)] as Array[Dictionary]
	career.current = 1
	career.money = 100000
	var price: int = career.lot[2].price
	assert_true(career.buy(2) and career.money == 100000 - price and career.current == 2, "bought for the wrong price")

	career.select(1)
	career.sell(0)

	assert_true(career.car().style == 1, "driving another car after the sale")
	career.money = 0
	assert_true(career.lot[-1].price == 0 or not career.buy(career.lot.size() - 1), "bought on credit")


func test_career_survives_saving_and_nonsense() -> void:
	# Arrange
	var path := "user://test_save.json"
	DirAccess.remove_absolute(path)
	var career := Career.new(path, 5)
	career.money = 1234567
	assert_true(career.buy(0), "couldn't buy")

	# Act
	var again := Career.new(path)

	# Assert
	assert_true(str(again.to_dict()) == str(career.to_dict()), "%s\nbecame %s" % [career.to_dict(), again.to_dict()])
	for junk in ["", "[]", "{\"version\": 1}", "{\"version\":1,\"money\":\"x\",\"cars\":[3,{\"health\":[1]}],\"lot\":[],\"events\":[{}],\"league\":99}"]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(junk)
		file.close()
		var fresh := Career.new(path)
		assert_true(not fresh.events.is_empty() and fresh.league < Career.LEAGUES.size() and fresh.cars.is_empty(), "choked on %s" % junk)
	for left in [path, path + ".broken"]:
		DirAccess.remove_absolute(left)


func test_car_arrives_as_damaged_as_it_left() -> void:
	# Arrange
	var health := _health(80)
	health[Car.Zone.LEFT] = 30
	health[Car.Zone.WHEEL_RR] = 55
	var car: Car = SEDAN.instantiate()
	car.body_style = 0
	car.freeze = true
	spawn(car)
	var body := car.get_node("Body") as MeshInstance3D
	var before: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

	# Act
	car.arrive_damaged(health)
	for i in 40:
		await tree.process_frame

	# Assert
	assert_true(car.get_damage_state() == health, "health %s" % [car.get_damage_state()])
	assert_true(body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != before, "no dents")


func test_round_uses_the_career_car_and_settles_once() -> void:
	# Arrange
	var kept: Career = Game.career
	var career := Career.new("", 5)
	Game.career = career
	career.cars = [_car(3, 70)] as Array[Dictionary]
	var event := _event(2)
	var config := career.round_config(event)
	config.mode = 0
	Game.round_config = config
	var round_node: Node = HILL_ROUND.instantiate()
	spawn(round_node)
	Game.round_config = {}
	round_node.countdown = 0.0
	await physics_frames(5)
	assert_true(round_node.player.body_style == 3 and round_node.player.get_damage_state() == _health(70), "not the car from the garage")
	assert_true(round_node.cars.size() == Career.LEAGUES[0].rivals + 1, "%d cars" % round_node.cars.size())

	# Act: the officials stop everybody but the player.
	var money := career.money
	for car in round_node.cars:
		if car != round_node.player:
			round_node._stop_engine(car)
	await physics_frames(5)
	round_node._settle_career()

	# Assert
	assert_true(round_node.is_finished() and career.money == money + Career.purse(event, 0), "won $%d" % (career.money - money))
	assert_true(career.played == 1, "settled %d times" % career.played)
	round_node.free()
	Game.career = kept
	Game.scores.clear()


func test_car_the_officials_stopped_still_has_its_engine() -> void:
	# Arrange
	var kept: Career = Game.career
	Game.career = Career.new("", 5)
	Game.career.cars = [_car(0, 90)] as Array[Dictionary]
	Game.round_config = Game.career.round_config(_event(2))
	var round_node: Node = HILL_ROUND.instantiate()
	spawn(round_node)
	Game.round_config = {}

	# Act
	round_node._stop_engine(round_node.player)
	round_node._settle_career()

	# Assert
	assert_true(Career.can_race(Game.career.car()), "engine written off")
	round_node.free()
	Game.career = kept


func test_career_page_buys_repairs_and_offers_events() -> void:
	# Arrange
	var kept: Career = Game.career
	Game.career = Career.new("", 5)
	Game.career.money = 5000
	var page := CareerPage.new()
	spawn(page)

	# Act / Assert
	page.enter()
	assert_true(page._tab == CareerPage.LOT and not page.shown.is_empty(), "doesn't start at the lot")
	page._choices()[1].pressed.emit()
	assert_true(Game.career.cars.size() == 1 and page._tab == 1, "nothing bought")
	assert_true(page.shown.health == Game.career.car().health, "wrong car on show")
	var shows := [0]
	page.shown_changed.connect(func(): shows[0] += 1)
	var before: int = shows[0]
	var mend: Button = page._choices().filter(func(button): return button.text.begins_with("Repair everything"))[0]
	mend.grab_focus()
	mend.pressed.emit()
	assert_almost(Career.condition(Game.career.car().health), 1.0, "condition", 1e-6)
	assert_true(shows[0] > before and page.shown.health == _health(100), "the car on show is still wrecked")
	var focused := page.get_viewport().gui_get_focus_owner() as Button
	assert_true(focused != null and focused.text == "Events", "%s is selected" % (focused.text if focused != null else "nothing"))
	page.open_tab(0)
	assert_true(page._choices().size() == Game.career.events.size(), "%d events to press" % page._choices().size())
	Game.career = kept


func test_accessories_are_bought_once_and_worn_one_to_a_mount() -> void:
	# Arrange
	var career := Career.new("", 5)
	career.cars = [_car(0, 100), _car(3, 100)] as Array[Dictionary]
	var blower := AccessoryCatalog.find("blower")
	var horns := AccessoryCatalog.find("bull_horns")
	var wing := AccessoryCatalog.find("wing")
	var price: int = AccessoryCatalog.recipe(blower).price
	career.money = price - 1

	# Act / Assert
	assert_true(not career.buy_accessory(blower) and career.worn.is_empty(), "bought without the money")
	assert_true(not career.wear(blower, true), "wears what isn't theirs")
	career.money = price + 1000
	assert_true(career.buy_accessory(blower) and career.money == 1000 and career.worn == [blower], "$%d, wears %s" % [career.money, career.worn])
	assert_true(not career.buy_accessory(blower) and career.money == 1000, "paid twice")
	assert_true(career.buy_accessory(horns) and career.buy_accessory(wing), "couldn't buy more")
	assert_true(career.worn == [horns, wing], "both on the hood: %s" % [career.worn])
	career.select(1)
	assert_true(career.round_config(_event(1)).cars[0].accessories == [horns, wing], "left at home")
	assert_true(career.wear(blower, true) and career.worn == [blower, wing], "didn't swap: %s" % [career.worn])
	assert_true(career.wear(wing, false) and career.worn == [blower] and career.accessories.size() == 3, "didn't come off")


func test_accessories_are_saved_and_outlive_their_mod() -> void:
	# Arrange
	var path := "user://test_career_accessories.json"
	var text := "{\"name\": \"Crate\", \"mount\": \"roof\", \"price\": 30, \"parts\": [{\"is\": \"box\", \"size\": [0.4, 0.3, %s]}]}"
	var old := AccessoryCatalog.admit("test/crate", text % "0.4", PackedStringArray(), true)
	var sign := AccessoryCatalog.find("number_sign")
	var career := Career.new(path, 5)
	career.money = 1000
	assert_true(career.buy_accessory(sign) and career.buy_accessory(old) and career.worn == [old], "couldn't buy")

	# Act: gone, and then back with a change.
	AccessoryCatalog.recipe(old).listed = false
	var without := Career.new(path)
	var shelf := without.accessory_shelf()
	var changed := AccessoryCatalog.admit("test/crate", text % "0.5", PackedStringArray(), true)
	without.accessory_shelf()
	var again := Career.new(path)

	# Assert
	assert_true(without.accessories.size() == 2 and shelf.has(old), "lost with the mod: %s" % [shelf])
	assert_true(changed != old and without.worn == [changed] and again.worn == [changed], "has to buy it again: %s, %s" % [without.worn, again.worn])
	var raw := career.to_dict()
	raw.accessories = [3, "nonsense", {"id": "x", "recipe": "{"}, "flag"]
	raw.worn = ["blower", "flag"]
	assert_true(again.from_dict(raw), "choked")
	assert_true(again.accessories == [AccessoryCatalog.find("flag")] and again.worn == again.accessories, "kept %s" % [again.accessories])
	raw.erase("accessories")
	assert_true(again.from_dict(raw) and again.accessories.is_empty() and again.worn.is_empty(), "a career from before them")
	AccessoryCatalog.recipe(changed).listed = false
	DirAccess.remove_absolute(path)


func test_career_page_sells_accessories() -> void:
	# Arrange
	var kept: Career = Game.career
	Game.career = Career.new("", 5)
	Game.career.cars = [_car(0, 100)] as Array[Dictionary]
	Game.career.money = 100
	var page := CareerPage.new()
	spawn(page)
	page.enter()

	# Act / Assert
	page.open_tab(3)
	var sign := AccessoryCatalog.find("number_sign")
	assert_true(page._choices().size() == Game.career.accessory_shelf().size(), "%d on sale" % page._choices().size())
	assert_true(page.shown.accessories == [sign] and Game.career.worn.is_empty(), "not tried on")
	page._choices()[0].pressed.emit()
	assert_true(Game.career.worn == [sign] and page.shown.accessories == [sign], "not bought")
	page._choices()[0].pressed.emit()
	assert_true(Game.career.worn.is_empty() and page.shown.accessories.is_empty(), "still on")
	page.open_tab(CareerPage.LOT)
	assert_true(page.shown.accessories.is_empty(), "the lot's cars wear them")
	Game.career = kept
