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


func test_photoreal_driver_hat_in_the_cast_gives_a_cap() -> void:
	for i in 40:
		var person := _person(i)
		var driver := PhotorealDriver.take_seat(SEAT, WHEEL, person)
		assert_true((driver.get_child_count() == 3) == PhotorealDriver.has_cap(person), "driver %d's cap is wrong" % i)
		if person.hat != PersonShape.Hat.NONE:
			assert_true(PhotorealDriver.has_cap(person), "driver %d lost their hat" % i)
		driver.free()
