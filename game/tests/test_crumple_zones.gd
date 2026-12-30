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


func test_torn_noses_catch_but_come_free() -> void:
	# Arrange: two pairs nose to nose, one with its noses bashed in.
	_ground()
	var gaps := []
	for crushed: bool in [false, true]:
		var x := 30.0 if crushed else 0.0
		var a := _car(Vector3(x, 0.62, 0))
		var b := _car(Vector3(x, 0.62, -4.7 if crushed else -5.4), PI)
		for car: Car in [a, b]:
			car.set_gear_request(0)
			if crushed:
				var state := car.get_damage_state()
				state[Car.Zone.FRONT] = 30
				car.set_damage_state(state)
		await physics_frames(30)
		gaps.append([a, b])

	# Act: pulled apart.
	for pair: Array in gaps:
		pair[0].linear_velocity = Vector3(0, 0, 1.5)
	await physics_frames(60)
	var kept: Array = gaps.map(func(pair: Array) -> float: return pair[0].linear_velocity.z)
	for i in 180:
		gaps[1][0].apply_central_force(Vector3(0, 0, 6000))
		await physics_frames(1)

	# Assert
	assert_true(kept[1] < kept[0] - 0.2, "bashed noses part at %.2f m/s, whole ones at %.2f" % [kept[1], kept[0]])
	assert_true(gaps[1][0].global_position.z - gaps[1][1].global_position.z > 5.5, "they never came free")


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


func test_post_anywhere_on_the_nose_or_the_door_folds_metal() -> void:
	# Regression: a post slipped between the strips and hit the rigid core.
	_ground()
	for i in 4:
		var x := i * 20.0
		if i < 2:
			_box(Vector3(x + [0.24, 0.7][i], 1, -6), Vector3(0.3, 4, 0.3))
		else:
			_box(Vector3(x - 5, 1, [0.4, 0.6][i - 2]), Vector3(0.3, 4, 0.3))
	var cars: Array[Car] = []
	for i in 4:
		cars.append(_car(Vector3(i * 20.0, 0.62, 0)))
	await physics_frames(60)
	for i in 4:
		cars[i].set_gear_request(0)
		cars[i].linear_velocity = Vector3(0, 0, -9) if i < 2 else Vector3(-9, 0, 0)

	await physics_frames(120)

	for i in 4:
		assert_true(cars[i].get_crushed_share(0 if i < 2 else 2) > 0.2, "post %d crushed %.0f%%" % [i, cars[i].get_crushed_share(0 if i < 2 else 2) * 100.0])


func test_drawn_nose_ends_where_the_metal_does() -> void:
	# Regression: it was drawn 0.4 m further in, so cars shoved each other
	# across a gap.
	_ground()
	_box(Vector3(0, 1, -6), Vector3(20, 4, 2))
	var car := _car(Vector3(0, 0.62, 0))
	var body := car.get_node("Body") as MeshInstance3D
	await physics_frames(2)
	var whole := _reach(body)
	await _launch(car, 7.0)
	await tree.create_timer(0.6).timeout

	var drawn := whole - _reach(body)
	var metal := car.get_dent(0, 0.0)
	assert_true(metal > 0.1, "only dented %.2f m" % metal)
	assert_true(drawn > metal - 0.05 and drawn < metal + 0.12, "drawn %.2f m in, the metal %.2f" % [drawn, metal])


## How far forward a body mesh reaches near its middle.
func _reach(body: MeshInstance3D) -> float:
	var most := -INF
	for v: Vector3 in body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if absf(v.x) < 0.3:
			most = maxf(most, -v.z)
	return most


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
