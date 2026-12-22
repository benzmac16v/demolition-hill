# SPDX-License-Identifier: GPL-3.0-or-later
# Integration tests: the real car scene driving on flat ground under Jolt.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const TICKS_PER_SECOND := 120
const SURFACE_PACKED_DIRT := 1


func _flat_ground() -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", SURFACE_PACKED_DIRT)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1000.0, 2.0, 1000.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)


func _car_at(height := 0.8) -> DHVehicle:
	_flat_ground()
	var car: DHVehicle = SEDAN.instantiate()
	car.position = Vector3(0.0, height, 0.0)
	spawn(car)
	return car


func _drive(car: DHVehicle, seconds: float, throttle: float, brake: float, steer: float) -> void:
	for i in int(seconds * TICKS_PER_SECOND):
		car.set_driver_input(throttle, brake, steer, false)
		await tree.physics_frame


func test_car_dropped_on_ground_settles_on_all_four_wheels() -> void:
	# Arrange
	var car := _car_at(1.5)

	# Act
	await physics_frames(3 * TICKS_PER_SECOND)

	# Assert
	assert_true(car.linear_velocity.length() < 0.05, "car should be at rest, v=%s" % car.linear_velocity)
	for i in 4:
		assert_true(car.is_wheel_in_contact(i), "wheel %d should touch the ground" % i)
	var height := car.global_position.y
	assert_true(height > 0.5 and height < 0.9, "ride height %.2f m out of range" % height)


func test_full_throttle_accelerates_forward_in_a_straight_line() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)

	await _drive(car, 5.0, 1.0, 0.0, 0.0)

	var speed := car.get_forward_speed()
	assert_true(speed > 12.0, "expected > 12 m/s after 5 s, got %.1f" % speed)
	assert_true(car.global_position.z < -25.0, "car should travel along -Z, z=%.1f" % car.global_position.z)
	assert_true(absf(car.global_position.x) < 1.5, "lateral drift %.2f m too large" % car.global_position.x)


func test_brakes_stop_the_car_from_speed() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	await _drive(car, 4.0, 1.0, 0.0, 0.0)
	var start_z := car.global_position.z

	# Act: brake until stopped (holding on would select reverse, by design).
	var ticks := 0
	while absf(car.get_forward_speed()) > 0.3 and ticks < 6 * TICKS_PER_SECOND:
		car.set_driver_input(0.0, 0.8, 0.0, false)
		await tree.physics_frame
		ticks += 1

	assert_true(ticks < 6 * TICKS_PER_SECOND, "car should stop within 6 s")
	var distance := absf(car.global_position.z - start_z)
	assert_true(distance < 40.0, "stopping distance %.1f m too long" % distance)


func test_coasting_car_loses_only_what_drag_and_rolling_take() -> void:
	# Regression: the engine's default damping braked every car by 10% of its
	# speed a second.
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	car.linear_velocity = Vector3(0.0, 0.0, -14.0)
	await _drive(car, 0.5, 0.0, 0.0, 0.0)
	var before := car.linear_velocity.length()

	await _drive(car, 2.0, 0.0, 0.0, 0.0)

	var lost := (before - car.linear_velocity.length()) / 2.0
	assert_true(lost > 0.1 and lost < 0.9, "coasting loses %.2f m/s^2" % lost)


func test_steering_right_turns_the_car_right() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)

	await _drive(car, 3.0, 0.5, 0.0, 1.0)

	assert_true(car.global_position.x > 2.0, "car should curve toward +X, x=%.2f" % car.global_position.x)


func test_holding_brake_at_standstill_reverses() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)

	await _drive(car, 3.0, 0.0, 1.0, 0.0)

	assert_true(car.get_gear() == -1, "gearbox should be in reverse")
	assert_true(car.get_forward_speed() < -1.0, "car should roll backward, v=%.2f" % car.get_forward_speed())


func test_throttle_wakes_a_sleeping_car() -> void:
	# Arrange: a car that has settled and been put to sleep by the physics engine.
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	car.sleeping = true
	await physics_frames(2)

	# Act
	await _drive(car, 2.0, 1.0, 0.0, 0.0)

	# Assert
	assert_true(car.get_forward_speed() > 3.0, "sleeping car ignored throttle, v=%.2f" % car.get_forward_speed())
