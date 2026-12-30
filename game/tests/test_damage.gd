# SPDX-License-Identifier: GPL-3.0-or-later
# Integration tests: collision damage on real cars under Jolt.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PICKUP := preload("res://scenes/vehicles/pickup.tscn")
const TICKS_PER_SECOND := 120
const SURFACE_CONCRETE := 4
const ZONE_FRONT := 0
const ZONE_REAR := 1
const ZONE_ENGINE := 4


func _arena() -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", SURFACE_CONCRETE)
	var shape := BoxShape3D.new()
	shape.size = Vector3(400.0, 2.0, 400.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)
	var wall := StaticBody3D.new()
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(20.0, 3.0, 1.0)
	var wall_collider := CollisionShape3D.new()
	wall_collider.shape = wall_shape
	wall_collider.position = Vector3(0.0, 1.5, -40.0)
	wall.add_child(wall_collider)
	spawn(wall)


func _vehicle(scene: PackedScene) -> DHVehicle:
	var car: DHVehicle = scene.instantiate()
	car.position = Vector3(0.0, 0.8, 0.0)
	spawn(car)
	return car


## Drives at `speed` m/s until just short of the wall, then coasts into it.
func _ram_wall(car: DHVehicle, speed: float) -> void:
	for i in 12 * TICKS_PER_SECOND:
		var v := car.get_forward_speed()
		var throttle := clampf((speed - v) * 0.5, 0.0, 1.0) if car.global_position.z > -30.0 else 0.0
		car.set_driver_input(throttle, 0.0, 0.0, false)
		await tree.physics_frame
		if car.global_position.z < -30.0 and car.linear_velocity.length() < 0.3:
			break


func test_hard_wall_crash_damages_front_and_engine() -> void:
	# Arrange
	_arena()
	var car := _vehicle(SEDAN)
	var impacts := []
	car.impacted.connect(func(_p, _n, impulse, damage): impacts.append([impulse, damage]))

	# Act
	await _ram_wall(car, 8.0)

	# Assert
	assert_true(not impacts.is_empty(), "no impact reported")
	assert_true(car.get_zone_health(ZONE_FRONT) < 80.0, "front %.0f" % car.get_zone_health(ZONE_FRONT))
	assert_true(car.get_zone_health(ZONE_ENGINE) < 100.0, "engine untouched")
	assert_true(car.get_zone_health(ZONE_REAR) == 100.0, "rear should be untouched")


func test_gentle_bump_does_no_damage() -> void:
	# Arrange
	_arena()
	var car := _vehicle(SEDAN)

	# Act
	await _ram_wall(car, 1.5)

	# Assert
	assert_true(car.get_zone_health(ZONE_FRONT) == 100.0, "a 1.5 m/s bump damaged the car")


func test_faster_wall_crash_does_more_harm() -> void:
	# Regression: every crash from 22 mph up did the same.
	_arena()
	var engines := []
	for speed: float in [10.0, 16.0]:
		var car := _vehicle(SEDAN)
		await physics_frames(TICKS_PER_SECOND / 2)
		car.global_position.z = -30.0
		car.linear_velocity = Vector3(0.0, 0.0, -speed)
		await physics_frames(TICKS_PER_SECOND)
		engines.append(car.get_zone_health(ZONE_ENGINE))
		car.queue_free()
		await physics_frames(2)

	assert_true(engines[1] < engines[0] - 10.0, "engine %.0f after 10 m/s, %.0f after 16" % engines)
	assert_true(engines[1] > 0.0, "one crash killed a fresh car")


func test_bent_front_wheel_drags_the_car_its_way() -> void:
	_arena()
	var car := _vehicle(SEDAN)
	var state := car.get_damage_state()
	state[6] = 30  # front left
	car.set_damage_state(state)
	car.set_gear_request(0)
	await physics_frames(TICKS_PER_SECOND)
	car.global_position.z = 150.0
	car.linear_velocity = Vector3(0.0, 0.0, -15.0)
	await physics_frames(2 * TICKS_PER_SECOND)

	assert_true(car.rotation.y > deg_to_rad(3.0), "turned %.1f degrees to the left" % rad_to_deg(car.rotation.y))
	assert_true(car.linear_velocity.length() < 14.3, "still doing %.1f m/s" % car.linear_velocity.length())


func test_truck_is_immune_to_damage() -> void:
	# Arrange
	_arena()
	var truck := _vehicle(PICKUP)

	# Act
	await _ram_wall(truck, 8.0)

	# Assert
	assert_true(truck.is_alive() and truck.get_zone_health(ZONE_FRONT) == 100.0, "truck took damage")


func test_wrecked_car_has_no_drive() -> void:
	# Arrange: wreck the car with direct impacts on the nose.
	_arena()
	var car := _vehicle(SEDAN)
	await physics_frames(TICKS_PER_SECOND)
	var destroyed := [false]
	car.destroyed.connect(func(): destroyed[0] = true)
	while car.is_alive():
		car.apply_impact(Vector3(0.0, 0.0, -2.3), 25000.0)

	# Act
	for i in 2 * TICKS_PER_SECOND:
		car.set_driver_input(1.0, 0.0, 0.0, false)
		await tree.physics_frame

	# Assert
	assert_true(destroyed[0], "destroyed signal not emitted")
	assert_true(absf(car.get_forward_speed()) < 0.5, "wrecked car drove at %.1f m/s" % car.get_forward_speed())


func test_impact_crushes_the_body_mesh_inward() -> void:
	# Arrange
	_arena()
	var car := _vehicle(SEDAN)
	await physics_frames(2)
	var body := car.get_node("Body") as MeshInstance3D
	var before := _front_most_z(body.mesh)

	# Act: simulate the signal a nose hit produces.
	car.impacted.emit(Vector3(0.0, 0.0, -2.7), Vector3(0.0, 0.0, 1.0), 20000.0, 40.0)
	# Hits are batched; wait for the next mesh rebuild.
	await tree.create_timer(0.12).timeout
	await tree.process_frame

	# Assert: the nose moved back (toward +Z).
	assert_true(_front_most_z(body.mesh) > before + 0.05, "body mesh was not crushed")


func test_damage_state_round_trips_through_bytes() -> void:
	# Arrange
	_arena()
	var damaged := _vehicle(SEDAN)
	damaged.apply_impact(Vector3(0.0, 0.0, 2.3), 15000.0)
	var copy := _vehicle(SEDAN)

	# Act
	copy.set_damage_state(damaged.get_damage_state())

	# Assert
	assert_almost(copy.get_zone_health(ZONE_REAR), ceilf(damaged.get_zone_health(ZONE_REAR)), "rear health copied", 0.01)


func _front_most_z(mesh: Mesh) -> float:
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var most := INF
	for v in vertices:
		if absf(v.x) < 0.3:
			most = minf(most, v.z)
	return most
