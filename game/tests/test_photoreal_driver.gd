# SPDX-License-Identifier: GPL-3.0-or-later
# The people in the photoreal trial's car.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const SEAT := {"hip": Vector3(-0.35, 0.1, 0.2), "floor": -0.2, "harness": 0.55, "hoop": 0.6}
const WHEEL := Vector3(-0.35, 0.46, -0.25)


func _person(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return Driver.cast(rng)


func _driver_of(photoreal: bool) -> Driver:
	PhotorealCar.forced = photoreal
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	spawn(car)
	PhotorealCar.forced = false
	return (car.get_node("Details/Cab") as CabInterior).driver


func test_photoreal_driver_switch_picks_who_sits_in_the_sedan() -> void:
	assert_true(not (_driver_of(false) is PhotorealDriver), "photographed people without being asked for")
	assert_true(_driver_of(true) is PhotorealDriver, "the switch leaves the drawn driver in")


func test_photoreal_driver_cast_uses_all_four_and_repeats() -> void:
	var seen := {}
	for i in 100:
		var player := PhotorealDriver.played_by(_person(i))
		assert_true(player == PhotorealDriver.played_by(_person(i)), "seed %d gives two people" % i)
		seen[player] = true
	assert_true(seen.size() == PhotorealDriver.PEOPLE.size(), "only %s ever drive" % [seen.keys()])


func test_photoreal_driver_seated_has_hands_on_the_wheel_and_head_under_the_roof() -> void:
	for player: String in PhotorealDriver.PEOPLE:
		var mesh := PhotorealDriver.mesh_of(player)
		var arrays := mesh.surface_get_arrays(0)
		var rim := WHEEL - Vector3(SEAT.hip)
		for side: float in [-1.0, 1.0]:
			var nearest := INF
			for i in arrays[Mesh.ARRAY_VERTEX].size():
				if arrays[Mesh.ARRAY_COLOR][i].g > 0.95 and arrays[Mesh.ARRAY_COLOR][i].a > 0.92:
					nearest = minf(nearest, arrays[Mesh.ARRAY_VERTEX][i].distance_to(rim + Vector3(side * 0.172, 0.02, 0.0)))
			assert_true(nearest < 0.03, "%s's hand is %.0f mm off the rim" % [player, nearest * 1000.0])
		assert_true(mesh.get_aabb().end.y < 0.94, "%s is %.2f m tall in the seat" % [player, mesh.get_aabb().end.y])


func test_photoreal_driver_wears_and_smokes_what_the_cast_says() -> void:
	for i in 60:
		var person := _person(i)
		var driver := PhotorealDriver.take_seat(SEAT, WHEEL, person)
		var worn := driver.figures.map(func(figure): return str(figure.name).trim_prefix(PhotorealDriver.played_by(person)))
		var hats := worn.filter(func(what): return what in PhotorealDriver.HATS.values())
		assert_true(hats.size() == (0 if PhotorealDriver.hat_of(person) == "" else 1), "driver %d wears %s" % [i, hats])
		if person.hat != PersonShape.Hat.NONE:
			assert_true(hats == [PhotorealDriver.HATS[person.hat]], "driver %d lost their hat" % i)
		var beards := worn.filter(func(what): return what in PhotorealDriver.BEARDS.values())
		assert_true(beards == ([] if person.beard == PersonShape.Beard.NONE else [PhotorealDriver.BEARDS[person.beard]]), "driver %d has %s" % [i, beards])
		assert_true(("Shades" in worn) == person.shades, "driver %d's sunglasses are wrong" % i)
		assert_true(("Cigarette" in worn) == (person.smoke != Driver.Smoke.NONE), "driver %d's cigarette is wrong" % i)
		assert_true((driver.get_node_or_null("Smoke") != null) == ("Cigarette" in worn), "driver %d smokes nothing" % i)
		driver.free()


func test_photoreal_driver_cigarette_smoke_rises_from_its_lit_end() -> void:
	for player: String in PhotorealDriver.PEOPLE:
		var arrays := PhotorealDriver.mesh_of(player + "Cigarette").surface_get_arrays(0)
		var lit := Vector3.ZERO
		var many := 0
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			if absf(arrays[Mesh.ARRAY_COLOR][i].g - 0.81) < 0.01:
				lit += arrays[Mesh.ARRAY_VERTEX][i]
				many += 1
		var room := PhotorealDriver.mesh_of(player + "Cigarette").get_aabb()
		assert_true(many > 0 and (lit / many).distance_to(Vector3(room.end.x, room.position.y, room.position.z)) < 0.015, "%s's smoke comes from elsewhere" % player)
