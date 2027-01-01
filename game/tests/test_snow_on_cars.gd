# SPDX-License-Identifier: GPL-3.0-or-later
# Snow packing onto the cars, and how it travels to the shaders.
extends "res://tests/test_base.gd"

const PACKED_SNOW := 8
const LOOSE_SNOW := 9
const CLAY := 1
const TWO_LAPS := 800.0


func test_snow_two_laps_covers_most_of_the_car_but_never_over_full() -> void:
	var after := Car.snowed_on(0.0, PACKED_SNOW, TWO_LAPS, 0.0)

	assert_true(after > 0.5 and after < 1.0, "two laps left %.2f" % after)
	assert_true(Car.snowed_on(after, LOOSE_SNOW, 100000.0, 1.0) <= 1.0, "more than a full coat")


func test_snow_sliding_and_loose_snow_pack_on_faster() -> void:
	var rolling := Car.snowed_on(0.0, PACKED_SNOW, 100.0, 0.0)

	assert_true(Car.snowed_on(0.0, PACKED_SNOW, 100.0, 1.0) > rolling, "sliding adds nothing")
	assert_true(Car.snowed_on(0.0, LOOSE_SNOW, 100.0, 0.0) > rolling, "deep snow adds nothing")


func test_snow_clay_leaves_the_car_without_any() -> void:
	assert_true(Car.snowed_on(0.0, CLAY, TWO_LAPS, 1.0) == 0.0, "snow off clay")


func test_coat_carries_mud_and_snow_apart() -> void:
	# Takes them out again the way caked_snow.gdshaderinc does.
	for mud: float in [0.0, 0.3, 1.0]:
		for snow: float in [0.0, 0.25, 1.0]:
			var coat := Car.coat(mud, snow)
			assert_almost(fposmod(coat, 1.0), mud, "mud of %.2f, %.2f" % [mud, snow], 0.002)
			assert_almost(floorf(coat) / 64.0, snow, "snow of %.2f, %.2f" % [mud, snow], 0.01)


func test_snow_driving_on_the_snow_track_shows_on_paint_and_bumpers() -> void:
	# Arrange
	var track := RaceTrack.new()
	track.paving = RaceTrack.Paving.SNOW
	spawn(track)
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	spawn(car)
	car.global_transform = track.transform_at(40.0, 0.0).translated(Vector3.UP * 0.6)
	await physics_frames(60)

	# Act
	car.set_driver_input(1.0, 0.0, 0.0, false)
	await physics_frames(600)
	var driven: float = car.snow
	car.snow = maxf(car.snow, 0.1)  # past the first step the paint can show
	await physics_frames(90)

	# Assert
	var coat: float = (car.get_node("Body") as MeshInstance3D).get_instance_shader_parameter("dirt_amount")
	assert_true(driven > 0.0, "no snow after driving")
	assert_true(coat >= 1.0, "the paint shows none: %.2f" % coat)
	assert_true(not car._snow_catchers.is_empty(), "nothing but the paint takes snow")


func test_snow_hard_hit_knocks_some_off() -> void:
	# Arrange
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.freeze = true
	spawn(car)
	car.snow = 0.8

	# Act
	car.impacted.emit(Vector3.ZERO, Vector3.FORWARD, 30000.0, 1.0)

	# Assert
	assert_true(car.snow < 0.6 and car.snow > 0.0, "left: %.2f" % car.snow)
