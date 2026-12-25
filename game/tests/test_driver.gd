# SPDX-License-Identifier: GPL-3.0-or-later
# Whoever is behind the wheel.
extends "res://tests/test_base.gd"

const CrowdTest := preload("res://tests/test_spectators.gd")
const SEAT := {"hip": Vector3.ZERO, "floor": -0.3, "harness": 0.45, "hoop": 0.4}
const WHEEL := Vector3(0.0, 0.36, -0.45)


func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_the_cast_is_mixed_and_repeatable() -> void:
	var seen := {"hat": {}, "hair": {}, "beard": {}, "cut": {}, "drink": {}, "smoke": {}}
	var mullets := 0
	for i in 400:
		var person := Driver.cast(_rng(i))
		assert_true(person == Driver.cast(_rng(i)), "seed %d gives two people" % i)
		for key: String in seen:
			seen[key][person[key]] = true
		if person.hair in [PersonShape.Hair.MULLET, PersonShape.Hair.PERM_MULLET]:
			mullets += 1
		if person.hat == PersonShape.Hat.BEER_HELMET:
			assert_true(person.smoke == Driver.Smoke.NONE and person.drink == Driver.Drink.NONE, "a straw and a cigarette in one mouth")
	assert_true(seen.hat.size() == PersonShape.Hat.size() and seen.hair.size() == PersonShape.Hair.size() and seen.beard.size() == PersonShape.Beard.size(), "some never turn up: %s" % seen)
	assert_true(seen.cut.size() == 8 and seen.drink.size() == 2 and seen.smoke.size() == 2, "some never turn up: %s" % seen)
	assert_true(mullets > 160, "only %d mullets in 400" % mullets)


func test_figures_are_sound_and_hands_reach_the_wheel() -> void:
	for i in 10:
		var person := Driver.cast(_rng(i))
		for detail in [3, 2]:
			var mesh := Driver.build(SEAT, WHEEL, true, person, detail)
			var share := CrowdTest.inside_out(mesh)
			assert_true(share < 0.01, "driver %d: %.1f%% inside out" % [i, share * 100.0])
			assert_true(mesh.get_aabb().end.y < 0.94, "driver %d is %.2f m tall in the seat" % [i, mesh.get_aabb().end.y])
			assert_true(mesh.surface_get_array_index_len(0) / 3 < (17000 if detail == 3 else 5500), "driver %d is too fine" % i)
			var arrays := mesh.surface_get_arrays(0)
			var nearest := INF
			for v in arrays[Mesh.ARRAY_VERTEX].size():
				if roundi(arrays[Mesh.ARRAY_TEX_UV][v].x) == 2:
					nearest = minf(nearest, arrays[Mesh.ARRAY_VERTEX][v].distance_to(WHEEL + Vector3(-0.172, 0.02, 0.0)))
			assert_true(nearest < 0.03, "driver %d's left hand is %.0f mm off the rim" % [i, nearest * 1000.0])


func test_detailed_figure_takes_over_up_close() -> void:
	var driver := Driver.seat(SEAT, WHEEL, true, Driver.cast(_rng(3)))
	assert_true(driver.figures[1].mesh != null and driver.figures[1].visibility_range_begin == 0.0, "nobody in the seat at first")
	driver.finish()
	assert_true(driver.figures[0].mesh != null and driver.figures[1].visibility_range_begin == Driver.FAR, "the detailed driver never arrived")
	driver.free()


func test_leaving_before_the_figure_is_done_is_safe() -> void:
	for i in 4:
		Driver.seat(SEAT, WHEEL, true, Driver.cast(_rng(i))).free()


func test_crushing_the_car_leaves_the_driver_alone() -> void:
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.FLEET
	car.audio_enabled = false
	car.freeze = true
	spawn(car)
	var driver := car.get_node("Details/Cab/Driver") as Driver
	driver.finish()
	var before := driver.figures.map(func(figure): return figure.mesh)
	for entry in car.find_child("DamageVisuals", true, false)._meshes:
		for figure in driver.figures:
			assert_true(entry.values().all(func(value): return not is_same(value, figure)), "the driver is crushable")
	assert_true(before == driver.figures.map(func(figure): return figure.mesh), "the driver's mesh was replaced")
	car.free()
