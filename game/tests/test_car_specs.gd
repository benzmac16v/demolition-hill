# SPDX-License-Identifier: GPL-3.0-or-later
# Each body style drives its own way.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const TICKS_PER_SECOND := 120


func _ground() -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", 7)
	_box(ground, Vector3(1000.0, 2.0, 1000.0), Vector3(0.0, -1.0, 0.0))
	spawn(ground)


func _box(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = at
	body.add_child(collider)


func _car(style: int, at := Vector3(0.0, 0.8, 0.0)) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.audio_enabled = false
	car.position = at
	spawn(car)
	return car


func _speed_after_launch(style: int) -> float:
	cleanup()
	_ground()
	var car := _car(style)
	await physics_frames(TICKS_PER_SECOND)
	# Off the line every car is held back by its tires, not its engine.
	for i in 8 * TICKS_PER_SECOND:
		car.set_driver_input(1.0, 0.0, 0.0, false)
		await tree.physics_frame
	return car.get_forward_speed()


func test_every_style_has_its_own_specs() -> void:
	var seen := {}
	for style in CarBodyBuilder.STYLE_NAMES.size():
		assert_true(CarSpecs.SPECS.has(style), "%s has no specs" % CarBodyBuilder.STYLE_NAMES[style])
		seen[CarSpecs.of(style)] = true
		for rating in CarSpecs.ratings(style).values():
			assert_true(rating >= 0.0 and rating <= 1.0, "%s has a rating off the bar" % CarBodyBuilder.STYLE_NAMES[style])
	assert_true(seen.size() == CarBodyBuilder.STYLE_NAMES.size(), "two styles share the same specs")


func test_sedan_style_drives_like_the_bare_scene() -> void:
	_ground()
	var bare := _car(-1)
	var sedan := _car(CarBodyBuilder.Style.SEDAN, Vector3(20.0, 0.8, 0.0))

	for property in ["mass", "spring_rate", "mount_height", "engine_torque_scale", "cornering_stiffness", "wheelspin_limit", "body_strength"]:
		assert_almost(sedan.get(property), bare.get(property), "sedan's %s differs from the scene" % property)


func test_every_style_sits_level_at_the_same_height() -> void:
	_ground()
	var cars: Array[Car] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		cars.append(_car(style, Vector3(style * 10.0, 0.8, 0.0)))

	await physics_frames(4 * TICKS_PER_SECOND)

	for car in cars:
		var off := car.global_position.y - cars[0].global_position.y
		assert_true(absf(off) < 0.03, "%s sits %.0f mm off the sedan" % [CarBodyBuilder.STYLE_NAMES[car.body_style], off * 1000.0])
		assert_true(absf(car.rotation.x) < deg_to_rad(1.5), "%s leans on its nose or tail" % CarBodyBuilder.STYLE_NAMES[car.body_style])


func test_muscle_car_out_accelerates_the_van() -> void:
	var muscle := await _speed_after_launch(CarBodyBuilder.Style.MUSCLE)
	var van := await _speed_after_launch(CarBodyBuilder.Style.VAN)

	assert_true(muscle > van * 1.1, "muscle car %.1f m/s, van %.1f m/s after 8 s" % [muscle, van])


func test_heavy_car_shoves_a_light_one_back() -> void:
	# Arrange: nose to nose, same speed.
	_ground()
	var van := _car(CarBodyBuilder.Style.VAN, Vector3(0.0, 0.8, 6.0))
	var hatch := _car(CarBodyBuilder.Style.HATCH, Vector3(0.0, 0.8, -6.0))
	hatch.rotation.y = PI
	await physics_frames(TICKS_PER_SECOND)
	van.linear_velocity = Vector3(0.0, 0.0, -10.0)
	hatch.linear_velocity = Vector3(0.0, 0.0, 10.0)

	# Act
	await physics_frames(TICKS_PER_SECOND / 2)

	# Assert
	assert_true(hatch.linear_velocity.z < -1.0, "hatch should be knocked backwards, v=%s" % hatch.linear_velocity)


func test_stronger_body_loses_less_health_in_the_same_crash() -> void:
	var left := []
	for strength in [0.8, 1.2]:
		cleanup()
		_ground()
		var wall := StaticBody3D.new()
		_box(wall, Vector3(20.0, 4.0, 1.0), Vector3(0.0, 2.0, -10.0))
		spawn(wall)
		var car := _car(-1)
		car.damage_enabled = true
		car.body_strength = strength
		await physics_frames(TICKS_PER_SECOND)
		car.linear_velocity = Vector3(0.0, 0.0, -9.0)
		await physics_frames(2 * TICKS_PER_SECOND)
		left.append(car.get_zone_health(Car.Zone.FRONT))

	assert_true(left[0] < 100.0, "that was no crash")
	assert_true(left[1] > left[0] + 3.0, "weak body kept %.0f, strong one %.0f" % left)


func test_no_car_locks_its_back_wheels_first() -> void:
	# Regression: the plain sedan's did on pavement, which swaps its ends.
	_ground()
	var cars: Array[Car] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		cars.append(_car(style, Vector3(style * 12.0 - 84.0, 0.8, 0.0)))
	await physics_frames(TICKS_PER_SECOND)
	for car in cars:
		car.linear_velocity = Vector3(0.0, 0.0, -25.0)
		car.set_driving_help(false)
	for i in TICKS_PER_SECOND / 2:
		for car in cars:
			car.set_driver_input(0.2, 0.0, 0.0, false)
		await tree.physics_frame

	# Act: press harder and harder until something locks.
	var first := {}
	for i in 3 * TICKS_PER_SECOND:
		for car in cars:
			car.set_driver_input(0.0, i / (3.0 * TICKS_PER_SECOND), 0.0, false)
		await tree.physics_frame
		for car in cars:
			if car in first or car.get_forward_speed() < 5.0:
				continue
			if minf(car.get_wheel_slip(2).x, car.get_wheel_slip(3).x) < -0.5:
				first[car] = "back"
			elif minf(car.get_wheel_slip(0).x, car.get_wheel_slip(1).x) < -0.5:
				first[car] = "front"

	# Assert
	for car in cars:
		assert_true(first.get(car, "") == "front", "%s locked its %s wheels first" % [CarBodyBuilder.STYLE_NAMES[car.body_style], first.get(car, "no")])


func test_newer_small_cars_are_pulled_by_their_front_wheels() -> void:
	_ground()
	var compact := _car(CarBodyBuilder.Style.COMPACT)
	var coupe := _car(CarBodyBuilder.Style.COUPE, Vector3(10.0, 0.8, 0.0))
	await physics_frames(TICKS_PER_SECOND)
	assert_true(compact.get_wheel_load(0) > compact.get_wheel_load(2) * 1.3, "the compact isn't nose-heavy")
	for car: Car in [compact, coupe]:
		car.set_driving_help(false)
		car.set_driver_input(1.0, 0.0, 0.0, false)
	await physics_frames(TICKS_PER_SECOND / 2)

	assert_true(compact.get_wheel_slip(0).x > 0.05 and absf(compact.get_wheel_slip(2).x) < 0.05, "the compact isn't front-wheel drive")
	assert_true(coupe.get_wheel_slip(2).x > 0.05 and absf(coupe.get_wheel_slip(0).x) < 0.05, "the coupe isn't rear-wheel drive")
