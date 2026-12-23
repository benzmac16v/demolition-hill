# SPDX-License-Identifier: GPL-3.0-or-later
# Crumple zones: crashes take time, metal stays bent, and crushed cars meet
# where the metal is.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const TICK := 1.0 / 120.0


func _car(position: Vector3, yaw := 0.0) -> Car:
	var car: Car = SEDAN.instantiate()
	car.audio_enabled = false
	car.position = position
	car.rotation.y = yaw
	spawn(car)
	return car


func _box(position: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = position
	body.set_meta("dh_surface", 7)
	spawn(body)


func _ground() -> void:
	_box(Vector3(0, -1, 0), Vector3(200, 2, 200))


## Drives `car` forward at `speed` and returns its peak deceleration (g).
func _launch(car: Car, speed: float, ticks := 120) -> float:
	await physics_frames(60)
	car.linear_velocity = -car.global_basis.z * speed
	await physics_frames(1)
	var last := car.linear_velocity
	var peak := 0.0
	for i in ticks:
		await physics_frames(1)
		peak = maxf(peak, (car.linear_velocity - last).length() / TICK / 9.81)
		last = car.linear_velocity
	return peak


func test_wall_crash_folds_the_nose_instead_of_stopping_dead() -> void:
	# Arrange
	_ground()
	_box(Vector3(0, 1, -6), Vector3(20, 4, 2))
	var car := _car(Vector3(0, 0.62, 0))

	# Act
	var peak := await _launch(car, 10.0)

	# Assert: a rigid box stops at over 120 g here.
	assert_true(peak > 8.0 and peak < 45.0, "peak deceleration was %.0f g" % peak)
	assert_true(car.get_dent(0, 0.0) > 0.15, "nose only dented %.2f m" % car.get_dent(0, 0.0))
	assert_true(car.get_crushed_share(1) == 0.0, "the tail was crushed too")
	assert_true(car.get_zone_health(Car.Zone.FRONT) < 70.0, "the crash did no damage")


func test_crushed_nose_rests_closer_to_the_wall() -> void:
	# Arrange
	_ground()
	_box(Vector3(0, 1, -6), Vector3(20, 4, 2))
	var car := _car(Vector3(0, 0.62, 0))
	await _launch(car, 10.0)

	# Act: lean on the wall with the engine.
	for i in 240:
		car.set_driver_input(0.4, 0.0, 0.0, false)
		await physics_frames(1)

	# Assert: the undamaged nose would stop the centre 2.7 m short of it.
	var gap := car.global_position.z + 5.0
	assert_true(gap < 2.6 and gap > 2.05, "car's centre rests %.2f m from the wall" % gap)


func test_head_on_crash_crushes_both_noses_alike() -> void:
	# Arrange
	_ground()
	var a := _car(Vector3(0, 0.62, 0))
	var b := _car(Vector3(0, 0.62, -12), PI)
	await physics_frames(60)

	# Act
	a.linear_velocity = Vector3(0, 0, -9)
	b.linear_velocity = Vector3(0, 0, 9)
	await physics_frames(120)

	# Assert
	assert_true(a.get_dent(0, 0.0) > 0.1, "first nose dented %.2f m" % a.get_dent(0, 0.0))
	assert_almost(a.get_dent(0, 0.0), b.get_dent(0, 0.0), "noses crushed unequally", 0.05)
	assert_true(absf(a.linear_velocity.z) < 2.0, "bounced off at %.1f m/s" % a.linear_velocity.z)


func test_shoving_a_car_does_not_dent_it() -> void:
	# Arrange
	_ground()
	var pusher := _car(Vector3(0, 0.62, 0))
	var pushed := _car(Vector3(0, 0.62, -5.6))
	await physics_frames(60)

	# Act
	for i in 300:
		pusher.set_driver_input(0.6, 0.0, 0.0, false)
		await physics_frames(1)

	# Assert
	assert_true(pushed.global_position.z < -8.0, "the car wasn't pushed (z %.1f)" % pushed.global_position.z)
	assert_true(pushed.get_crushed_share(1) < 0.05, "a shove crushed the tail %.0f%%" % (pushed.get_crushed_share(1) * 100.0))


func test_reset_damage_straightens_the_metal() -> void:
	# Arrange
	var car := _car(Vector3(0, 5, 0))
	var bashed := car.get_damage_state()
	bashed[Car.Zone.FRONT] = 40
	car.set_damage_state(bashed)
	assert_true(car.get_crushed_share(0) > 0.4, "the host's damage didn't crush the copy")

	# Act
	car.reset_damage()

	# Assert
	assert_true(car.get_crushed_share(0) == 0.0, "still crushed after a reset")
