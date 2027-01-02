# SPDX-License-Identifier: GPL-3.0-or-later
# The handbrake locks the back wheels at once and starts a slide, in every car.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PlayerDriver := preload("res://scripts/vehicle/player_driver.gd")
const TICKS_PER_SECOND := 120
const MPH := 0.44704
const PACKED_DIRT := 1
const ASPHALT := 7
const STYLES := CarCatalog.OURS
const LOCKED := -0.95  # slip ratio; -1 is a wheel that stands still
const ACTIONS := ["throttle", "handbrake"]

var _was := {}


## As the game is set up, whatever the player here chose.
func _default_controls() -> void:
	_was = {"driving_help": Settings.driving_help, "manual_gearbox": Settings.manual_gearbox}
	Settings.driving_help = true
	Settings.manual_gearbox = false


func cleanup() -> void:
	super()
	for action: String in ACTIONS:
		Input.action_release(action)
	for value: String in _was:
		Settings.set(value, _was[value])
	_was.clear()


## All styles side by side on one kind of ground, rolling straight.
func _rolling_cars(surface: int, speed: float) -> Array[Car]:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", surface)
	var shape := BoxShape3D.new()
	shape.size = Vector3(4000.0, 2.0, 2000.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)
	var cars: Array[Car] = []
	for style in STYLES:
		var car: Car = SEDAN.instantiate()
		car.body_style = style
		car.audio_enabled = false
		car.position = Vector3((style - STYLES * 0.5) * 100.0, 0.8, 0.0)
		spawn(car)
		cars.append(car)
	await physics_frames(TICKS_PER_SECOND)
	for tick in TICKS_PER_SECOND:
		for car in cars:
			if tick < TICKS_PER_SECOND / 2:
				car.linear_velocity = -car.global_basis.z * speed
			car.set_driver_input(clampf((speed - car.linear_velocity.length()) * 0.5 + 0.15, 0.0, 1.0), 0.0, 0.0, false)
		await tree.physics_frame
	return cars


func _named(car: Car) -> String:
	return CarBodyBuilder.STYLE_NAMES[car.body_style]


func _rears_locked(car: Car) -> bool:
	return car.get_wheel_slip(2).x < LOCKED and car.get_wheel_slip(3).x < LOCKED


## Degrees the tail hangs out in a right turn.
func _tail_out(car: Car) -> float:
	var along := car.global_basis.inverse() * car.linear_velocity
	return -rad_to_deg(atan2(along.x, -along.z))


## Seconds each car's back wheels take to lock, INF if they don't in one.
func _time_to_lock(cars: Array[Car], pull: Callable) -> Array:
	var took := cars.map(func(_car: Car) -> float: return INF)
	for tick in TICKS_PER_SECOND:
		for car in cars:
			pull.call(car)
		await tree.physics_frame
		for i in cars.size():
			if took[i] == INF and _rears_locked(cars[i]):
				took[i] = (tick + 1.0) / TICKS_PER_SECOND
	return took


## Fastest each car turns in two seconds at half throttle and a steady wheel, rad/s.
func _peak_yaw(pulled_for: float) -> Array:
	cleanup()
	var cars := await _rolling_cars(PACKED_DIRT, 35.0 * MPH)
	var peak := cars.map(func(_car: Car) -> float: return 0.0)
	for tick in 2 * TICKS_PER_SECOND:
		var since := float(tick) / TICKS_PER_SECOND - 0.3
		for i in cars.size():
			cars[i].set_driver_input(0.5, 0.0, 0.6, since >= 0.0 and since < pulled_for)
			peak[i] = maxf(peak[i], -cars[i].angular_velocity.y)
		await tree.physics_frame
	return peak


func test_handbrake_on_dirt_at_45_mph_locks_the_rears_in_a_quarter_second() -> void:
	var cars := await _rolling_cars(PACKED_DIRT, 45.0 * MPH)

	# Half throttle: the engine pushes against it, and at 1300 N*m it won.
	var took := await _time_to_lock(cars, func(car: Car) -> void: car.set_driver_input(0.5, 0.0, 0.0, true))

	for i in cars.size():
		assert_true(took[i] <= 0.25, "the %s took %.2f s" % [_named(cars[i]), took[i]])
		assert_true(cars[i].get_wheel_slip(0).x > -0.2 and cars[i].get_wheel_slip(1).x > -0.2, "the %s's front wheels stopped as well" % _named(cars[i]))


func test_handbrake_on_asphalt_at_60_mph_locks_the_rears_in_0_3_s() -> void:
	var cars := await _rolling_cars(ASPHALT, 60.0 * MPH)

	var took := await _time_to_lock(cars, func(car: Car) -> void: car.set_driver_input(0.0, 0.0, 0.0, true))

	for i in cars.size():
		assert_true(took[i] <= 0.3, "the %s took %.2f s" % [_named(cars[i]), took[i]])


func test_handbrake_turn_nearly_doubles_how_fast_every_car_turns() -> void:
	var without := await _peak_yaw(0.0)
	var with := await _peak_yaw(0.6)

	for style in STYLES:
		assert_true(with[style] > 1.8 * without[style], "the %s turns %.2f times as fast" % [CarBodyBuilder.STYLE_NAMES[style], with[style] / without[style]])


func test_player_with_the_gas_floored_still_locks_the_rears() -> void:
	# Regression: no rear-driven car's wheels locked with the throttle open, and
	# pulling the handbrake in a slide even slowed the turn.
	_default_controls()
	var cars := await _rolling_cars(PACKED_DIRT, 45.0 * MPH)
	for car in cars:
		car.add_child(PlayerDriver.new())
	Input.action_press("throttle")
	await physics_frames(TICKS_PER_SECOND / 2)
	Input.action_press("handbrake")

	var took := await _time_to_lock(cars, func(_car: Car) -> void: pass)

	for i in cars.size():
		assert_true(took[i] <= 0.35, "the %s took %.2f s" % [_named(cars[i]), took[i]])


func test_tap_of_the_handbrake_in_a_turn_is_caught_by_steering() -> void:
	# A fifth of a second late, and no more lock than it takes: one who saws at
	# the wheel has the light hatch swinging from side to side, tap or no tap.
	const LATE := TICKS_PER_SECOND / 5
	var cars := await _rolling_cars(PACKED_DIRT, 40.0 * MPH)
	var seen := cars.map(func(_car: Car) -> Array: return [])
	var widest := cars.map(func(_car: Car) -> float: return 0.0)

	for tick in 5 * TICKS_PER_SECOND:
		for i in cars.size():
			seen[i].append(_tail_out(cars[i]))
			var was: float = seen[i][maxi(tick - LATE, 0)]
			var since := float(tick) / TICKS_PER_SECOND - 0.3
			var turning := since < 0.25
			cars[i].set_driver_input(0.15, 0.0, 0.5 if turning else clampf(-was / 30.0, -1.0, 1.0), since >= 0.0 and since < 0.15)
			widest[i] = maxf(widest[i], absf(seen[i][tick]))
		await tree.physics_frame

	for i in cars.size():
		assert_true(widest[i] < 30.0 and absf(_tail_out(cars[i])) < 5.0, "the %s slid %.0f degrees and ended at %.0f" % [_named(cars[i]), widest[i], _tail_out(cars[i])])


func test_letting_the_handbrake_off_has_the_rears_rolling_again_at_once() -> void:
	var cars := await _rolling_cars(PACKED_DIRT, 45.0 * MPH)
	for tick in TICKS_PER_SECOND / 2:
		for car in cars:
			car.set_driver_input(0.0, 0.0, 0.0, true)
		await tree.physics_frame
	for tick in TICKS_PER_SECOND / 4:
		for car in cars:
			car.set_driver_input(0.0, 0.0, 0.0, false)
		await tree.physics_frame

	for car in cars:
		assert_true(car.get_wheel_slip(2).x > -0.1 and car.get_wheel_slip(3).x > -0.1, "the %s's still drag at %.2f" % [_named(car), car.get_wheel_slip(2).x])
