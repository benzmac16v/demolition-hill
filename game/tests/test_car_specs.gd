# SPDX-License-Identifier: GPL-3.0-or-later
# Each body style drives its own way.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const TICKS_PER_SECOND := 120


func _ground(surface := 7) -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", surface)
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
		# Held straight: a live axle pulls to the right under power.
		car.set_driver_input(1.0, 0.0, clampf(car.rotation.y * 2.0 + car.angular_velocity.y * 0.4, -1.0, 1.0), false)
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


func test_every_style_sits_level_on_its_own_wheels() -> void:
	_ground()
	var cars: Array[Car] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		cars.append(_car(style, Vector3(style * 10.0, 0.8, 0.0)))

	await physics_frames(4 * TICKS_PER_SECOND)

	for car in cars:
		var off := car.global_position.y - cars[0].global_position.y - CarCatalog.stands_higher(car.body_style)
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


const TURN_SPEED := 14.0
const REAR_DRIVEN := [CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.COUPE, CarBodyBuilder.Style.WAGON, CarBodyBuilder.Style.HATCH,
	CarBodyBuilder.Style.MUSCLE, CarBodyBuilder.Style.FLEET, CarBodyBuilder.Style.WEDGE, CarBodyBuilder.Style.CRUISER]
const FRONT_DRIVEN := [CarBodyBuilder.Style.ECONOBOX, CarBodyBuilder.Style.COMPACT, CarBodyBuilder.Style.MINIVAN, CarBodyBuilder.Style.MIDSIZE]


## `styles` on dry clay, settled in a right turn at `g` and `speed`. Gives the
## cars and how far each one's wheel is turned for it.
func _in_a_turn(styles: Array, g: float, speed: float) -> Array:
	_ground(1)
	var cars: Array[Car] = []
	var steer: Array[float] = []
	for style: int in styles:
		cars.append(_car(style, Vector3(cars.size() * 100.0 - 400.0, 0.8, 0.0)))
		steer.append(0.05)
	await physics_frames(TICKS_PER_SECOND)
	for car in cars:
		car.linear_velocity = Vector3(0.0, 0.0, -speed)
	for tick in 4 * TICKS_PER_SECOND:
		for i in cars.size():
			var now := cars[i].linear_velocity.length() * -cars[i].angular_velocity.y / 9.81
			steer[i] = clampf(steer[i] + (g - now) * 0.5 / TICKS_PER_SECOND, 0.0, 1.0)
			cars[i].set_driver_input(clampf((speed - cars[i].linear_velocity.length()) * 0.8 + 0.12, 0.0, 0.7), 0.0, steer[i], false)
		await tree.physics_frame
	return [cars, steer]


## Degrees the tail hangs out in a right turn.
func _tail_out(car: Car) -> float:
	var along := car.global_basis.inverse() * car.linear_velocity
	return -rad_to_deg(atan2(along.x, -along.z))


func test_flooring_a_rear_driven_car_in_a_turn_brings_its_tail_round() -> void:
	# Regression: all but the muscle car and the wedge stopped at 20 to 28
	# degrees. The sedan is the steady one, and an open axle holds back the
	# coupe and the hatch.
	const LEAST := {CarBodyBuilder.Style.SEDAN: 20.0, CarBodyBuilder.Style.COUPE: 35.0, CarBodyBuilder.Style.HATCH: 30.0}
	var turning: Array = await _in_a_turn(REAR_DRIVEN, 0.58, TURN_SPEED)
	var cars: Array[Car] = turning[0]
	var widest := cars.map(func(_car: Car) -> float: return 0.0)
	for tick in 3 * TICKS_PER_SECOND:
		for i in cars.size():
			cars[i].set_driver_input(1.0, 0.0, turning[1][i], false)
			widest[i] = maxf(widest[i], _tail_out(cars[i]))
		await tree.physics_frame

	for i in cars.size():
		assert_true(widest[i] > LEAST.get(cars[i].body_style, 40.0), "the %s slid only %.0f degrees" % [CarBodyBuilder.STYLE_NAMES[cars[i].body_style], widest[i]])


func test_a_power_slide_is_caught_by_a_driver_who_reacts_late() -> void:
	const LATE := TICKS_PER_SECOND / 5
	var turning: Array = await _in_a_turn(REAR_DRIVEN, 0.58, TURN_SPEED)
	var cars: Array[Car] = turning[0]
	var seen := cars.map(func(_car: Car) -> Array: return [])
	var widest := cars.map(func(_car: Car) -> float: return 0.0)
	var caught := cars.map(func(_car: Car) -> bool: return false)

	# Act: floored until they see 15 degrees, which they do a fifth of a second late.
	for tick in 9 * TICKS_PER_SECOND:
		for i in cars.size():
			seen[i].append(_tail_out(cars[i]))
			var was: float = seen[i][maxi(tick - LATE, 0)]
			caught[i] = caught[i] or was > 15.0
			cars[i].set_driver_input(0.15 if caught[i] else 1.0, 0.0, clampf(-was / 15.0, -1.0, 1.0) if caught[i] else turning[1][i], false)
			widest[i] = maxf(widest[i], absf(seen[i][tick]))
		await tree.physics_frame

	for i in cars.size():
		var named: String = CarBodyBuilder.STYLE_NAMES[cars[i].body_style]
		assert_true(caught[i], "the %s never slid" % named)
		assert_true(widest[i] < 60.0 and absf(_tail_out(cars[i])) < 10.0, "the %s slid %.0f degrees and ended at %.0f" % [named, widest[i], _tail_out(cars[i])])


func test_flooring_a_front_driven_car_in_a_turn_pushes_it_wide() -> void:
	var turning: Array = await _in_a_turn(FRONT_DRIVEN, 0.58, TURN_SPEED)
	var cars: Array[Car] = turning[0]
	var bend := cars.map(func(car: Car) -> float: return absf(car.angular_velocity.y) / car.linear_velocity.length())
	for tick in TICKS_PER_SECOND:
		for i in cars.size():
			cars[i].set_driver_input(1.0, 0.0, turning[1][i], false)
		await tree.physics_frame

	for i in cars.size():
		var now := absf(cars[i].angular_velocity.y) / cars[i].linear_velocity.length()
		assert_true(now < bend[i] * 0.9 and _tail_out(cars[i]) < 6.0, "the %s turns %.2f times as tightly, tail %.0f degrees out" % [CarBodyBuilder.STYLE_NAMES[cars[i].body_style], now / bend[i], _tail_out(cars[i])])


func test_lifting_off_at_the_limit_tucks_a_front_driven_car_in() -> void:
	# Regression: they rolled like cars with a live rear axle, and the heavier
	# ones' tails moved some 3 degrees.
	var turning: Array = await _in_a_turn(FRONT_DRIVEN, 0.66, 21.0)
	var cars: Array[Car] = turning[0]
	var bend := cars.map(func(car: Car) -> float: return absf(car.angular_velocity.y) / car.linear_velocity.length())
	var from := cars.map(_tail_out)
	var widest := from.duplicate()
	var tightest := cars.map(func(_car: Car) -> float: return 0.0)
	for tick in 3 * TICKS_PER_SECOND:
		for i in cars.size():
			cars[i].set_driver_input(0.0, 0.0, turning[1][i], false)
			widest[i] = maxf(widest[i], _tail_out(cars[i]))
			if tick < TICKS_PER_SECOND:
				tightest[i] = absf(cars[i].angular_velocity.y) / cars[i].linear_velocity.length() / bend[i]
		await tree.physics_frame

	for i in cars.size():
		var named: String = CarBodyBuilder.STYLE_NAMES[cars[i].body_style]
		assert_true(tightest[i] > 1.15, "the %s turns only %.2f times as tightly" % [named, tightest[i]])
		assert_true(widest[i] - from[i] > 3.6, "the %s's tail moves only %.1f degrees" % [named, widest[i] - from[i]])
		assert_true(widest[i] < 30.0, "the %s spins, %.0f degrees" % [named, widest[i]])


func test_braking_gently_in_a_turn_keeps_the_tail_behind() -> void:
	# Regression: braking at a third of the pedal in a 0.5 g turn, the sedan
	# came round by 45 degrees and the fleet car by 54.
	const SPEED := 22.0
	_ground()
	var cars: Array[Car] = []
	var steer: Array[float] = []
	for style: int in [CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.WAGON, CarBodyBuilder.Style.VAN, CarBodyBuilder.Style.FLEET, CarBodyBuilder.Style.CRUISER]:
		cars.append(_car(style, Vector3(cars.size() * 130.0, 0.8, 0.0)))
		steer.append(0.05)
	await physics_frames(TICKS_PER_SECOND)
	for car in cars:
		car.set_driving_help(false)
		car.linear_velocity = Vector3(0.0, 0.0, -SPEED)
	for tick in 4 * TICKS_PER_SECOND:
		for i in cars.size():
			var g := cars[i].linear_velocity.length() * -cars[i].angular_velocity.y / 9.81
			steer[i] = clampf(steer[i] + (0.55 - g) * 0.35 / TICKS_PER_SECOND, 0.0, 1.0)
			cars[i].set_driver_input(clampf((SPEED - cars[i].linear_velocity.length()) * 0.8 + 0.12, 0.0, 1.0), 0.0, steer[i], false)
		await tree.physics_frame

	var slid := cars.map(func(_car: Car) -> float: return 0.0)
	for tick in 3 * TICKS_PER_SECOND:
		for i in cars.size():
			cars[i].set_driver_input(0.0, 0.35, steer[i], false)
			var along := cars[i].global_basis.inverse() * cars[i].linear_velocity
			if along.length() > 5.0:
				slid[i] = maxf(slid[i], absf(rad_to_deg(atan2(along.x, -along.z))))
		await tree.physics_frame

	for i in cars.size():
		assert_true(slid[i] < 15.0, "the %s's tail came round by %.0f degrees" % [CarBodyBuilder.STYLE_NAMES[cars[i].body_style], slid[i]])


func test_every_style_has_its_own_size() -> void:
	var sizes := {}
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var car := _car(style, Vector3(style * 10.0, 0.8, 0.0))
		var size: Dictionary = CarBodyBuilder.SIZES[style]
		assert_almost(car.wheelbase, size.wheelbase, "wheelbase")
		assert_almost(CarBodyBuilder.profile(style).length, size.length, "%s's length" % CarBodyBuilder.STYLE_NAMES[style])
		var core := (car.get_node("LowerCollider") as CollisionShape3D).shape as BoxShape3D
		for end: String in ["FrontCollider", "RearCollider"]:
			var axle := car.get_node(end) as CollisionShape3D
			var box := axle.shape as BoxShape3D
			assert_true(box.size.x >= size.track - 0.001, "%s's wheels can end up inside a wall" % CarBodyBuilder.STYLE_NAMES[style])
			assert_true(absf(absf(axle.position.z) - size.wheelbase * 0.5) < box.size.z * 0.5, "%s's axle isn't covered" % CarBodyBuilder.STYLE_NAMES[style])
		assert_true(core.size.x > 0.6, "%s has nothing rigid between its doors" % CarBodyBuilder.STYLE_NAMES[style])
		assert_true(core.size.z < size.length - 1.0 and core.size.x < size.width, "the rigid core sticks out")
		assert_true(size.wheelbase < size.length - 1.3 and size.track < size.width - 0.2, "wheels out of the body")
		sizes[size] = true
	assert_true(sizes.size() == CarBodyBuilder.STYLE_NAMES.size(), "two styles are the same size")


## Full lock and full throttle from rest: [degrees turned, metres across].
func _doughnut(style: int, help: bool) -> Array:
	cleanup()
	_ground()
	var car := _car(style)
	car.set_driving_help(help)
	await physics_frames(TICKS_PER_SECOND)
	var turned := 0.0
	var low := Vector3.INF
	var high := -Vector3.INF
	for i in 9 * TICKS_PER_SECOND:
		car.set_driver_input(1.0, 0.0, 1.0, false)
		await tree.physics_frame
		if i > 3 * TICKS_PER_SECOND:
			turned += absf(rad_to_deg(car.angular_velocity.y)) / TICKS_PER_SECOND
			low = low.min(car.global_position)
			high = high.max(car.global_position)
	return [turned, maxf(high.x - low.x, high.z - low.z)]


func test_muscle_car_does_doughnuts() -> void:
	for help: bool in [true, false]:
		var muscle: Array = await _doughnut(CarBodyBuilder.Style.MUSCLE, help)
		assert_true(muscle[0] > 360.0 and muscle[1] < 8.0, "turned %.0f degrees over %.1f m" % muscle)
	var compact: Array = await _doughnut(CarBodyBuilder.Style.COMPACT, true)
	assert_true(compact[1] > 15.0, "front-wheel drive did a doughnut")


func test_a_bashed_side_sags_and_leans_further() -> void:
	_ground()
	var sound := _car(CarBodyBuilder.Style.SEDAN)
	var bashed := _car(CarBodyBuilder.Style.SEDAN, Vector3(60.0, 0.8, 0.0))
	await physics_frames(TICKS_PER_SECOND)
	for z: float in [-1.5, 1.5]:
		for i in 2:
			bashed.apply_impact(Vector3(0.95, 0.0, z), 14000.0)
	await physics_frames(2 * TICKS_PER_SECOND)
	var sag := absf(bashed.rotation.z)
	assert_true(sag > deg_to_rad(0.2), "a bashed side should sag, %.1f degrees" % rad_to_deg(sag))
	assert_true(sag < deg_to_rad(8.0), "sagged %.1f degrees" % rad_to_deg(sag))
	assert_true(absf(sound.rotation.z) < deg_to_rad(0.3), "a sound car leans at rest")
	# Turning left throws the weight on the bashed right side. Per g, because
	# bent wheels grip less too.
	for car: Car in [sound, bashed]:
		car.linear_velocity = -car.global_basis.z * 12.0
	var lean := [0.0, 0.0]
	var side := [0.0, 0.0]
	for i in 3 * TICKS_PER_SECOND:
		for k in 2:
			var car: Car = [sound, bashed][k]
			car.set_driver_input(clampf((12.0 - car.linear_velocity.length()) * 0.5 + 0.1, 0.0, 1.0), 0.0, -0.3, false)
			if i >= 2 * TICKS_PER_SECOND:
				lean[k] += rad_to_deg(absf(car.rotation.z) - (sag if k == 1 else 0.0))
				side[k] += car.linear_velocity.length() * absf(car.angular_velocity.y) / 9.81
		await tree.physics_frame
	var before: float = lean[0] / side[0]
	var after: float = lean[1] / side[1]
	assert_true(after > before * 1.15, "sound leans %.1f degrees per g, bashed %.1f; sag %.1f" % [before, after, rad_to_deg(sag)])


func test_a_bashed_body_twists_more() -> void:
	_ground()
	var cars: Array[Car] = [_car(CarBodyBuilder.Style.SEDAN), _car(CarBodyBuilder.Style.SEDAN, Vector3(80.0, 0.8, 0.0))]
	cars[1].set_damage_state(PackedByteArray([20, 20, 20, 20, 100, 100, 30, 30, 30, 30]))
	# A block under one front wheel and the opposite back one.
	for car in cars:
		car.set_driver_input(0.0, 0.0, 0.0, true)
		for corner: Vector2 in [Vector2(-0.8, -1.5), Vector2(0.8, 1.5)]:
			var block := StaticBody3D.new()
			var shape := CollisionShape3D.new()
			shape.shape = BoxShape3D.new()
			(shape.shape as BoxShape3D).size = Vector3(0.6, 0.12, 0.8)
			block.add_child(shape)
			block.position = Vector3(car.position.x + corner.x, 0.0, corner.y)
			spawn(block)
	await physics_frames(3 * TICKS_PER_SECOND)
	var sound := absf(rad_to_deg(cars[0].get_body_twist()))
	var bashed := absf(rad_to_deg(cars[1].get_body_twist()))
	assert_true(sound > 0.05 and sound < 1.0, "a sound body twists %.2f degrees" % sound)
	assert_true(bashed > sound * 2.0, "bashed twists %.2f degrees, sound %.2f" % [bashed, sound])
	await tree.process_frame
	await tree.process_frame
	var shown: Vector4 = cars[1].get_node("Body").get_instance_shader_parameter("tear_zone")
	assert_true(absf(shown.z) > 0.0, "the bodywork doesn't show it")
	assert_true(shown.x > -10.0, "lost where the metal tears")


func test_a_corner_with_nothing_left_breaks_its_spring() -> void:
	_ground()
	var car := _car(CarBodyBuilder.Style.SEDAN)
	await physics_frames(2 * TICKS_PER_SECOND)
	var stood := car.global_position.y
	assert_true(not car.is_spring_broken(1), "broken from new")
	car.set_damage_state(PackedByteArray([60, 100, 100, 60, 100, 100, 100, 0, 100, 100]))
	await physics_frames(3 * TICKS_PER_SECOND)
	assert_true(car.is_spring_broken(1) and not car.is_spring_broken(0) and not car.is_spring_broken(3), "the wrong spring broke")
	# Down at the front right: nose low and leaning right.
	assert_true(car.rotation.x < deg_to_rad(-0.7) and car.rotation.z < deg_to_rad(-1.3), "it sits at %s" % car.rotation_degrees)
	assert_true(car.global_position.y < stood - 0.02 and absf(car.linear_velocity.y) < 0.03, "down %.3f m, moving at %s" % [stood - car.global_position.y, car.linear_velocity])
	# It still drives.
	for i in 4 * TICKS_PER_SECOND:
		car.set_driver_input(0.8, 0.0, 0.0, false)
		await tree.physics_frame
	assert_true(car.get_forward_speed() > 8.0 and car.global_basis.y.y > 0.95, "%.1f m/s" % car.get_forward_speed())


func test_a_wheel_against_a_wall_still_feels_the_ground() -> void:
	_ground()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(1.0, 2.0, 20.0)
	wall.add_child(shape)
	wall.position = Vector3(1.36, 1.0, 0.0)
	spawn(wall)
	var car := _car(CarBodyBuilder.Style.SEDAN, Vector3(0.0, 0.62, 0.0))
	car.freeze = true
	await physics_frames(5)
	for wheel in 4:
		assert_true(car.is_wheel_in_contact(wheel), "wheel %d lost the ground beside a wall" % wheel)


func test_every_style_has_its_own_engine_and_gearbox() -> void:
	_ground()
	var redlines := {}
	var gearboxes := {}
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var title: String = CarBodyBuilder.STYLE_NAMES[style]
		var car := _car(style, Vector3(style * 10.0, 0.8, 0.0))
		assert_almost(car.get_redline_rpm(), CarSpecs.of(style).redline, "%s's redline" % title)
		assert_almost(car.get_idle_rpm(), CarSpecs.of(style).idle, "%s's idle" % title)
		assert_true(car.get_upshift_rpm() < car.get_redline_rpm() * 0.95, "%s is shifted at the limit" % title)
		# After a shift the engine is still pulling, not labouring.
		var gears := car.gear_ratios
		for i in range(1, gears.size()):
			assert_true(car.get_upshift_rpm() * gears[i] / gears[i - 1] > car.get_redline_rpm() * 0.4, "%s: gear %d is too tall" % [title, i + 1])
		redlines[car.get_redline_rpm()] = title
		gearboxes[gears] = title
	assert_true(redlines.size() == CarBodyBuilder.STYLE_NAMES.size(), "two cars share a redline")
	assert_true(gearboxes.size() == CarBodyBuilder.STYLE_NAMES.size(), "two cars share a gearbox")


func test_held_in_first_each_engine_stops_at_its_own_redline() -> void:
	_ground()
	var cars: Array[Car] = []
	for style: int in [CarBodyBuilder.Style.VAN, CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.COMPACT]:
		cars.append(_car(style, Vector3(cars.size() * 20.0, 0.8, 0.0)))
	await physics_frames(TICKS_PER_SECOND)
	var most := [0.0, 0.0, 0.0]
	for i in 12 * TICKS_PER_SECOND:
		for k in cars.size():
			cars[k].set_gear_request(1)
			cars[k].set_driver_input(1.0, 0.0, 0.0, false)
			most[k] = maxf(most[k], cars[k].get_engine_rpm())
		await tree.physics_frame
	for k in cars.size():
		var redline := cars[k].get_redline_rpm()
		assert_true(most[k] > redline * 0.97 and most[k] < redline * 1.06, "car %d got to %.0f of %.0f rpm" % [k, most[k], redline])


func test_speed_follows_from_revs_and_gear_in_every_car() -> void:
	# Arrange: all of them rolling at 20 m/s on dry asphalt.
	_ground()
	var cars: Array[Car] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		cars.append(_car(style, Vector3((style - 7) * 20.0, 0.8, 300.0)))
	await physics_frames(TICKS_PER_SECOND)
	for car in cars:
		car.linear_velocity = -car.global_basis.z * 20.0
	# Act: second by hand, then top. The one shift is over well before the look.
	for top: bool in [false, true]:
		for i in 2 * TICKS_PER_SECOND:
			for car in cars:
				car.set_gear_request(car.gear_ratios.size() if top else 2)
				car.set_driver_input(0.15, 0.0, 0.0, false)
			await tree.physics_frame
		# Assert
		for car in cars:
			var title: String = CarBodyBuilder.STYLE_NAMES[car.body_style]
			var turns := car.get_engine_rpm() / 60.0 / (car.gear_ratios[car.get_gear() - 1] * car.final_drive)
			assert_almost(turns * TAU * car.wheel_radius / car.get_forward_speed(), 1.0, "%s in %d" % [title, car.get_gear()], 0.02)


## The old diesel off-roader: a 4.88 axle and no overdrive, as the real ones had.
const SHORT_GEARED := {CarBodyBuilder.Style.OFFROADER: 3500.0}


func test_every_car_cruises_at_believable_revs() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange
		var spec := CarSpecs.of(style)
		var wheel: float = CarBodyBuilder.SIZES[style].wheel_radius
		# Act
		var at_60_mph: float = 60.0 * 0.44704 / (TAU * wheel) * 60.0 * spec.ratios[-1] * spec.final
		# Assert: from an overdrive's loping to a small three-speed's drone.
		assert_true(at_60_mph > 1500.0 and at_60_mph < SHORT_GEARED.get(style, 3000.0), "%s does %.0f rpm at 60 mph" % [CarBodyBuilder.STYLE_NAMES[style], at_60_mph])
