# SPDX-License-Identifier: GPL-3.0-or-later
# What the tyres throw up, and when.
extends "res://tests/test_base.gd"

const LOOSE := 0
const PACKED := 1
const DAMP := 2
const GRASS := 3
const ASPHALT := 7
const RACING := 15.0
const ROLLING := Vector2(0.02, 0.02)
const SLIDING := Vector2(0.3, 0.5)


func test_wet_clay_throws_mud_and_no_dust() -> void:
	for surface in [PACKED, DAMP]:
		var thrown := CarEffects.thrown_up(surface, RACING, ROLLING)
		assert_true(thrown.x > 0.3 and thrown.y == 0.0 and thrown.z == 0.0, "surface %d threw %s" % [surface, thrown])


func test_the_wettest_clay_throws_the_most_mud() -> void:
	var damp := CarEffects.thrown_up(DAMP, RACING, ROLLING).x
	assert_true(damp > CarEffects.thrown_up(PACKED, RACING, ROLLING).x, "packed clay out-muds the damp patches")
	assert_true(damp > CarEffects.thrown_up(LOOSE, RACING, ROLLING).x, "the dry cushion out-muds the damp patches")


func test_sliding_throws_more_mud_than_rolling() -> void:
	assert_true(CarEffects.thrown_up(PACKED, RACING, SLIDING).x > CarEffects.thrown_up(PACKED, RACING, ROLLING).x, "no extra mud in a slide")


func test_only_the_dry_cushion_raises_dust() -> void:
	assert_true(CarEffects.thrown_up(LOOSE, RACING, ROLLING).y > 0.2, "the loose cushion is dustless")


func test_asphalt_smokes_only_in_a_slide_and_never_throws_mud() -> void:
	assert_true(CarEffects.thrown_up(ASPHALT, RACING, ROLLING) == Vector3.ZERO, "rolling tyres smoke")
	var slide := CarEffects.thrown_up(ASPHALT, RACING, Vector2(1.0, 1.0))
	assert_true(slide.z > 0.5 and slide.x == 0.0, "sliding on asphalt threw %s" % slide)


func test_a_parked_car_and_grass_throw_nothing() -> void:
	assert_true(CarEffects.thrown_up(DAMP, 0.0, Vector2.ZERO) == Vector3.ZERO, "a parked car throws mud")
	assert_true(CarEffects.thrown_up(GRASS, RACING, SLIDING) == Vector3.ZERO, "grass throws mud")


func test_lamps_break_one_at_a_time_and_with_the_beam() -> void:
	assert_true(CarEffects.lamps_broken(0.0) == 0 and CarEffects.lamps_broken(0.5) == 0, "broken by a light knock")
	assert_true(CarEffects.lamps_broken(0.6) == 1 and CarEffects.lamps_broken(0.95) == 2, "lamps don't go one by one")
	for health in [100.0, 60.0, 40.0, 20.0, 5.0]:
		var lit := 2 - CarEffects.lamps_broken(1.0 - health / 100.0)
		assert_almost(CarLights.strength(health, true), lit * 0.5, "beam at %d health" % health, 0.001)


func test_smashing_the_nose_throws_glass_once_per_lamp() -> void:
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.freeze = true
	spawn(car)
	var effects: CarEffects = car.get_node("Effects")
	var state := car.get_damage_state()
	state[Car.Zone.FRONT] = int(state[Car.Zone.FRONT] * 0.4)
	car.set_damage_state(state)

	effects._update_lamps()

	assert_true(effects._broken == Vector2i(1, 0), "broken: %s" % effects._broken)
	assert_true((effects.get_node("Glass") as GPUParticles3D).emitting, "no glass")


func test_floodlights_shine_through_dust_and_smoke() -> void:
	assert_true(CarEffects.puff_material().backlight_enabled, "smoke is only lit from the front")


func test_thrown_mud_starts_at_every_tyre_and_half_of_it_outside_the_tread() -> void:
	# Arrange
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.freeze = true

	# Act
	spawn(car)

	# Assert
	var effects: CarEffects = car.get_node("Effects")
	var places := effects._points.get_image()
	var per_wheel := [0, 0, 0, 0]
	var spilled := 0
	for i in CarEffects.POINTS:
		var pixel := places.get_pixel(i, 0)
		var at := Vector3(pixel.r, pixel.g, pixel.b)
		for wheel in 4:
			var hub: Vector3 = car.get_wheel_transform(wheel).origin
			if at.distance_to(hub) < car.wheel_radius * 1.25:
				per_wheel[wheel] += 1
				if absf(at.x) > absf(hub.x) + 0.12:
					spilled += 1
	assert_true(per_wheel.min() >= 6, "points per wheel: %s" % [per_wheel])
	assert_true(spilled >= CarEffects.POINTS / 3, "only %d come out beside the tyres" % spilled)


func test_reversing_throws_mud_forward() -> void:
	# Arrange
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.freeze = true
	spawn(car)
	var effects: CarEffects = car.get_node("Effects")

	# Act
	effects._face(true)

	# Assert
	var process := (effects.get_node("Clods") as GPUParticles3D).process_material as ParticleProcessMaterial
	for i in CarEffects.POINTS:
		if process.emission_normal_texture.get_image().get_pixel(i, 0).b >= 0.0:
			fail("point %d throws backward" % i)
			return


func test_a_field_of_cars_takes_turns_at_its_twice_a_second_work() -> void:
	# Arrange
	var cars: Array[Car] = []
	for i in 8:
		cars.append(load("res://scenes/vehicles/sedan.tscn").instantiate())

	# Act
	var due := cars.map(func(car: Car) -> float: return snappedf(car._grime_timer, 0.01))

	# Assert
	var turns := {}
	for at: float in due:
		turns[at] = true
	assert_true(turns.size() >= 6, "due at the same time: %s" % [due])
	for car in cars:
		car.free()
