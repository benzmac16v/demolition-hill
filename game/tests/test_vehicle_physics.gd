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
	car.set_driver_input(0.0, 0.0, 0.0, true)  # in Drive it would creep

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


func _rolling_car(speed: float) -> DHVehicle:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND / 2)
	car.linear_velocity = Vector3(0.0, 0.0, -speed)
	await _drive(car, 0.25, 0.25, 0.0, 0.0)
	return car


## Degrees the car travels sideways of its nose, + = to the right.
func _slide(car: DHVehicle) -> float:
	var v := car.global_basis.inverse() * car.linear_velocity
	return rad_to_deg(atan2(v.x, -v.z))


func test_full_throttle_in_a_turn_slides_without_spinning() -> void:
	# Regression: two-thirds throttle in a turn used to spin the car right round.
	var car: DHVehicle = await _rolling_car(10.0)
	await _drive(car, 1.0, 0.3, 0.0, 0.6)

	var widest := 0.0
	for i in 2 * TICKS_PER_SECOND:
		car.set_driver_input(1.0, 0.0, 0.6, false)
		await tree.physics_frame
		widest = maxf(widest, absf(_slide(car)))

	assert_true(widest > 15.0, "full throttle should still push the tail out, got %.0f degrees" % widest)
	assert_true(widest < 60.0, "full throttle spun the car: %.0f degrees" % widest)


func test_lifting_off_in_a_turn_tightens_the_line() -> void:
	var car: DHVehicle = await _rolling_car(14.0)
	await _drive(car, 1.2, 0.45, 0.0, 1.0)
	var on_throttle := await _curvature(car, 0.45)

	await _drive(car, 0.5, 0.0, 0.0, 1.0)
	var lifted := await _curvature(car, 0.0)

	assert_true(lifted > on_throttle * 1.1, "curvature %.4f on the throttle, %.4f off it" % [on_throttle, lifted])


## How tightly the car's path bends (1/m), over a quarter of a second.
func _curvature(car: DHVehicle, throttle: float) -> float:
	var from := car.linear_velocity
	await _drive(car, 0.25, throttle, 0.0, 1.0)
	var to := car.linear_velocity
	return absf(Vector2(from.x, from.z).angle_to(Vector2(to.x, to.z))) / (0.25 * to.length())


func _throw_into_a_slide(correct: bool) -> Array:
	var car: DHVehicle = await _rolling_car(14.0)
	await _drive(car, 0.6, 0.4, 0.0, 0.4)
	car.angular_velocity.y = -1.2
	await _drive(car, 0.25, 0.4, 0.0, 0.4)
	var widest := 0.0
	var other_way := 0.0
	for i in 4 * TICKS_PER_SECOND:
		var slide := _slide(car)
		car.set_driver_input(0.15, 0.0, clampf(slide / 18.0, -1.0, 1.0) if correct else 0.4, false)
		await tree.physics_frame
		widest = maxf(widest, -slide)
		other_way = maxf(other_way, slide)
	return [widest, other_way, absf(_slide(car))]


func test_steering_into_a_skid_catches_it() -> void:
	var caught: Array = await _throw_into_a_slide(true)

	assert_true(caught[0] > 20.0, "that was no skid: %.0f degrees" % caught[0])
	assert_true(caught[0] < 50.0 and caught[2] < 8.0, "slide went to %.0f and ended at %.0f degrees" % [caught[0], caught[2]])
	assert_true(caught[1] < 15.0, "snapped %.0f degrees the other way" % caught[1])


func test_letting_go_of_the_wheel_in_a_slide_straightens_the_car() -> void:
	# Regression: the wheels centred themselves, and every car spun right round.
	var car: DHVehicle = await _rolling_car(18.0)
	for i in 78:
		car.set_driver_input(0.0, 0.0, 0.7, i > 30)
		await tree.physics_frame
	var widest := 0.0
	for i in 3 * TICKS_PER_SECOND:
		car.set_driver_input(0.0, 0.0, 0.0, false)
		await tree.physics_frame
		if car.linear_velocity.length() > 4.0:
			widest = maxf(widest, absf(_slide(car)))

	assert_true(widest > 8.0, "that was no slide: %.0f degrees" % widest)
	assert_true(widest < 60.0, "hands off, it went %.0f degrees sideways" % widest)


func test_ignoring_a_skid_lets_it_grow() -> void:
	var ignored: Array = await _throw_into_a_slide(false)
	cleanup()
	var caught: Array = await _throw_into_a_slide(true)

	assert_true(ignored[0] > caught[0] * 1.5,
			"ignored, the skid reached %.0f degrees; caught, %.0f" % [ignored[0], caught[0]])


func test_cornering_leans_the_body_as_far_as_its_springs_allow() -> void:
	# Regression: tires pushed at their outer edge, which held the body up and
	# hid more than half of its lean.
	var car: DHVehicle = await _rolling_car(12.0)
	for part in ["front_anti_roll", "rear_anti_roll", "front_roll_center", "rear_roll_center"]:
		car.set(part, 0.0)
	var lean := 0.0
	var side_g := 0.0
	for i in 5 * TICKS_PER_SECOND:
		var before := car.linear_velocity
		car.set_driver_input(clampf(0.15 + (12.0 - before.length()) * 0.5, 0.0, 1.0), 0.0, 0.2, false)
		await tree.physics_frame
		if i >= 3 * TICKS_PER_SECOND:
			lean += absf(car.rotation.z)
			side_g += absf((car.linear_velocity - before).dot(car.global_basis.x)) * TICKS_PER_SECOND / 9.81

	# By hand: weight times height, against four springs half a track out.
	var height := (car.global_transform * car.center_of_mass).y
	var tipping := car.mass * 9.81 * height
	var half_track := car.track_width * 0.5
	var expected := tipping / (4.0 * car.spring_rate * half_track * half_track - tipping)
	var measured := lean / side_g
	assert_true(absf(measured / expected - 1.0) < 0.15,
			"leans %.1f degrees per g, should be %.1f" % [rad_to_deg(measured), rad_to_deg(expected)])


func test_manual_car_stays_in_the_gear_asked_for() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	car.set_gear_request(2)

	await _drive(car, 5.0, 1.0, 0.0, 0.0)
	assert_true(car.get_gear() == 2 and car.get_forward_speed() > 8.0,
		"gear %d at %.1f m/s" % [car.get_gear(), car.get_forward_speed()])

	await _drive(car, 5.0, 0.0, 1.0, 0.0)
	assert_true(car.get_gear() == 2 and absf(car.get_forward_speed()) < 0.3, "braking should only brake")


func test_manual_car_reverses_on_the_throttle() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	car.set_gear_request(-1)

	await _drive(car, 2.0, 0.6, 0.0, 0.0)

	assert_true(car.get_forward_speed() < -2.0, "v=%.2f" % car.get_forward_speed())


## A corner on a snapped spring leans the car, but flat ground pushes straight up.
func test_leaning_car_on_flat_ground_stays_where_it_is() -> void:
	_flat_ground()
	var car := _car_at()
	car.crumple_zones = false
	for i in 40:
		car.apply_impact(Vector3(0.8, 0.0, -1.5), 5000.0)
		if car.is_spring_broken(1):
			break
	assert_true(car.is_spring_broken(1), "the hits should have snapped the front right spring")
	car.set_gear_request(0)
	await physics_frames(240)
	var from := car.global_position
	for i in 600:
		car.can_sleep = false
		await physics_frames(1)
	assert_true(car.global_position.distance_to(from) < 0.05, "a leaning car moved %.2f m by itself" % car.global_position.distance_to(from))


func test_braking_from_speed_dives_without_sinking() -> void:
	var car := await _rolling_car(28.0)
	await physics_frames(60)
	var stood := car.global_position.y
	var sank := 0.0
	for i in 120:
		car.set_driver_input(0.0, 0.8, 0.0, false)
		await physics_frames(1)
		sank = maxf(sank, stood - car.global_position.y)
	assert_true(car.rotation.x < -0.01, "the nose should go down, not %.3f" % car.rotation.x)
	assert_true(sank < 0.025, "the whole body sank %.3f m" % sank)


## Pushed over at the ground by tires that won't let go, a car tips about where
## half its track over its height says.
func test_tall_car_tips_where_its_height_says() -> void:
	_flat_ground()
	var car: DHVehicle = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.SUV
	car.position = Vector3(0, 0.9, 0)
	spawn(car)
	car.grip_scale = 5.0
	car.can_sleep = false
	await physics_frames(180)
	var height := (car.global_transform * car.center_of_mass).y
	var stable := car.track_width * 0.5 / height
	var pull := stable * 0.6
	while pull < 3.0 and absf(car.global_basis.x.y) < 0.4:
		pull += 0.08 / 120.0  # slow, as it takes a while to go over
		car.set_driver_input(0.0, 1.0, 0.0, true)
		car.set_gear_request(0)
		car.apply_central_force(Vector3.RIGHT * pull * car.mass * 9.81)
		await physics_frames(1)
	assert_true(pull > stable * 0.8 and pull < stable * 1.1, "tipped at %.2f g, against %.2f g by its shape" % [pull, stable])


func test_full_throttle_from_rest_leans_a_rear_driven_car_right() -> void:
	_flat_ground()
	var car := _car_at()
	await physics_frames(240)
	var most := 0.0
	for i in 60:
		car.set_driver_input(1.0, 0.0, 0.0, false)
		await physics_frames(1)
		most = maxf(most, rad_to_deg(-asin(car.global_basis.x.y)))
	assert_true(most > 0.3 and most < 2.5, "leaned %.2f degrees to the right" % most)


func test_car_left_in_drive_creeps_at_walking_pace_until_held() -> void:
	var car := _car_at()
	await physics_frames(5 * TICKS_PER_SECOND)
	var crept := car.get_forward_speed()
	car.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(TICKS_PER_SECOND)

	assert_true(crept > 0.2 and crept < 2.0, "creeps at %.2f m/s" % crept)
	assert_true(car.linear_velocity.length() < 0.05, "the handbrake doesn't hold it: %.2f m/s" % car.linear_velocity.length())


func test_shoved_backward_a_floored_car_drives_out_of_it() -> void:
	var car := _car_at()
	await physics_frames(TICKS_PER_SECOND)
	await _drive(car, 1.5, 0.0, 1.0, 0.0)
	assert_true(car.get_gear() < 0, "not in reverse")
	for i in TICKS_PER_SECOND:
		car.apply_central_force(Vector3.BACK * 6000.0)
		car.linear_velocity.z = clampf(car.linear_velocity.z, 1.0, 1.8)
		car.set_driver_input(1.0, 0.0, 0.0, false)
		await tree.physics_frame

	assert_true(car.get_gear() == 1, "still in gear %d" % car.get_gear())


func test_handbrake_holds_a_car_on_a_hill() -> void:
	# Regression: it slid 17 cm in five seconds on clay.
	var slope := StaticBody3D.new()
	slope.set_meta("dh_surface", SURFACE_PACKED_DIRT)
	var shape := BoxShape3D.new()
	shape.size = Vector3(100.0, 2.0, 100.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	slope.add_child(collider)
	slope.rotation.x = deg_to_rad(9.0)
	spawn(slope)
	var car: DHVehicle = SEDAN.instantiate()
	car.transform = Transform3D(slope.basis, slope.basis.y * 0.75)
	spawn(car)
	car.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(2 * TICKS_PER_SECOND)
	var from := car.global_position

	car.can_sleep = false
	await physics_frames(5 * TICKS_PER_SECOND)

	var slid := car.global_position.distance_to(from)
	assert_true(slid < 0.02, "slid %.0f mm" % (slid * 1000.0))
