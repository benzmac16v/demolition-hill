# SPDX-License-Identifier: GPL-3.0-or-later
# Sliding on purpose: the handbrake starts it, the throttle and the steering
# hold it, change it and end it, in the cars that can. The driver is a stand-in
# for a player (slide_driver.gd); tests/drift_ground.gd prints the full tables.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PlayerDriver := preload("res://scripts/vehicle/player_driver.gd")
const SlideDriver := preload("res://tests/slide_driver.gd")
const TICKS_PER_SECOND := 120
const TICK := 1.0 / TICKS_PER_SECOND
const KMH := 1.0 / 3.6
const PACKED_DIRT := 1
const SPEED := 60.0 * KMH
const Style := CarBodyBuilder.Style
## Rear-driven with clutches between the back wheels, with an open axle, and
## pulled by the front ones.
const LIMITED_SLIP := [Style.WAGON, Style.MUSCLE, Style.FLEET, Style.WEDGE, Style.CRUISER]
const OPEN_AXLE := [Style.SEDAN, Style.COUPE]
const FRONT_DRIVEN := [Style.ECONOBOX, Style.COMPACT, Style.MINIVAN, Style.MIDSIZE]
const SETTLED := 1.5  # s after turning in from which a slide counts as held


func cleanup() -> void:
	super()
	Input.action_release("throttle")


## `styles` side by side on dry clay, rolling straight at 60 km/h.
func _rolling_cars(styles: Array) -> Array[Car]:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", PACKED_DIRT)
	var shape := BoxShape3D.new()
	shape.size = Vector3(9000.0, 2.0, 9000.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)
	var cars: Array[Car] = []
	for i in styles.size():
		var car: Car = SEDAN.instantiate()
		car.body_style = styles[i]
		car.audio_enabled = false
		car.damage_enabled = false
		car.position = Vector3((i - styles.size() * 0.5) * 400.0, 0.8, 0.0)
		spawn(car)
		car.can_sleep = false
		cars.append(car)
	await physics_frames(TICKS_PER_SECOND)
	for tick in 2 * TICKS_PER_SECOND:
		for car in cars:
			if tick < TICKS_PER_SECOND:
				car.linear_velocity = -car.global_basis.z * SPEED
			car.set_driver_input(SlideDriver.cruise(car, SPEED), 0.0, 0.0, false)
		await tree.physics_frame
	return cars


func _named(car: Car) -> String:
	return CarBodyBuilder.STYLE_NAMES[car.body_style]


## Turns every car in, with the handbrake pulled for `pull` seconds and the
## foot off. Gives [seconds until each tail was 20 degrees out, the widest it got].
func _flick(pull: float) -> Array:
	var cars := await _rolling_cars(range(CarCatalog.OURS))
	var took := cars.map(func(_car: Car) -> float: return INF)
	var widest := cars.map(func(_car: Car) -> float: return 0.0)
	for tick in 2 * TICKS_PER_SECOND:
		var t := tick * TICK
		for i in cars.size():
			var out := SlideDriver.tail_out(cars[i])
			widest[i] = maxf(widest[i], out)
			if out >= 20.0 and took[i] == INF:
				took[i] = t
			var turning := t < SlideDriver.TURN_IN + maxf(pull, 0.3)
			cars[i].set_driver_input(0.0 if t >= SlideDriver.TURN_IN else SlideDriver.cruise(cars[i], SPEED), 0.0, 0.7 if turning else 0.0, t >= SlideDriver.TURN_IN and t < SlideDriver.TURN_IN + pull)
		await tree.physics_frame
	return [took, widest, cars.map(_named)]


## The stand-in driver in each of `styles` for `seconds`, with keys or a stick,
## after a handbrake turn. `plan` says how many degrees of slide it wants at each
## moment; 0 is to drive out of it. Gives a row a car: seconds spent 15 to 60
## degrees out while it wanted a slide, the widest it got, how far it swung the
## other way, whether it spun, when it was last more than 8 degrees out, and the
## slide averaged over each of `stages` ([from, to] in seconds).
func _slide(styles: Array, keys: bool, plan: Callable, seconds: float, stages := [], late := -1.0) -> Array:
	var cars := await _rolling_cars(styles)
	var drivers := cars.map(func(car: Car) -> RefCounted: return SlideDriver.new(car, keys))
	var rows := cars.map(func(car: Car) -> Dictionary:
		return {"car": _named(car), "held": 0.0, "widest": 0.0, "wrong": 0.0, "spun": false, "sliding_until": 0.0, "stages": stages.map(func(_stage: Array) -> float: return 0.0)})
	for tick in int(seconds * TICKS_PER_SECOND):
		var t := tick * TICK
		var want: float = plan.call(t)
		for i in cars.size():
			if late >= 0.0:
				drivers[i].late = late
			drivers[i].drive(want, TICK, SPEED)
			var out := SlideDriver.tail_out(cars[i])
			var row: Dictionary = rows[i]
			row.spun = row.spun or absf(out) > 100.0
			row.widest = maxf(row.widest, out)
			row.wrong = maxf(row.wrong, -out)
			if want > 0.0 and t > SETTLED and out > 15.0 and out < 60.0 and cars[i].linear_velocity.length() > 5.0:
				row.held += TICK
			if absf(out) > 8.0:
				row.sliding_until = t
			for stage in stages.size():
				if t >= stages[stage][0] and t < stages[stage][1]:
					row.stages[stage] += out * TICK / (stages[stage][1] - stages[stage][0])
		await tree.physics_frame
	for i in cars.size():
		rows[i].ends = SlideDriver.tail_out(cars[i])
	return rows


func _hold_30(_t: float) -> float:
	return 30.0


func test_handbrake_turn_at_60_kmh_has_every_tail_20_degrees_out_in_about_a_second() -> void:
	var pulled: Array = await _flick(0.6)

	# 0.70 to 0.94 s: the front tires' grip sets how fast a car comes round.
	for i in CarCatalog.OURS:
		assert_true(pulled[0][i] <= 1.1, "the %s took %.2f s and got to %.0f degrees" % [pulled[2][i], pulled[0][i], pulled[1][i]])


func test_turning_in_at_60_kmh_without_the_handbrake_keeps_every_tail_in() -> void:
	var left: Array = await _flick(0.0)

	for i in CarCatalog.OURS:
		assert_true(left[1][i] < 12.0, "the %s slid %.0f degrees by itself" % [left[2][i], left[1][i]])


func test_keyboard_driver_holds_a_slide_on_the_throttle_with_a_limited_slip_axle() -> void:
	# Regression: a key let go of shut the throttle at once, so tapping it held
	# next to nothing and no car stayed sideways for more than a second or two.
	var rows: Array = await _slide(LIMITED_SLIP, true, _hold_30, 13.5)

	for row: Dictionary in rows:
		assert_true(row.held >= 7.0 and not row.spun, "the %s slid for %.1f s of 12%s" % [row.car, row.held, ", and spun" if row.spun else ""])


func test_stick_driver_holds_a_slide_with_driving_help_on_and_an_open_axle() -> void:
	# Regression: help shut the engine down for wheelspin that a car going
	# sideways needs, and the sedan was straight again after 2 s.
	var rows: Array = await _slide(OPEN_AXLE, false, _hold_30, 13.5)

	for row: Dictionary in rows:
		assert_true(row.held >= 5.0 and not row.spun, "the %s slid for %.1f s of 12%s" % [row.car, row.held, ", and spun" if row.spun else ""])


func test_front_driven_car_comes_straight_after_a_handbrake_turn_whatever_the_throttle() -> void:
	var rows: Array = await _slide(FRONT_DRIVEN, false, _hold_30, 13.5)

	for row: Dictionary in rows:
		assert_true(row.held < 2.0 and absf(row.ends) < 10.0 and not row.spun, "the %s slid for %.1f s and ended %.0f degrees out" % [row.car, row.held, row.ends])


func test_slide_widens_to_40_degrees_and_narrows_to_20_as_the_driver_wants() -> void:
	var plan := func(t: float) -> float: return 40.0 if t >= 4.5 and t < 7.5 else 20.0

	var rows: Array = await _slide(LIMITED_SLIP, true, plan, 10.5, [[3.0, 4.5], [6.0, 7.5], [9.0, 10.5]])

	for row: Dictionary in rows:
		var held: Array = row.stages
		assert_true(held[1] > held[0] + 8.0 and held[2] < held[1] - 8.0 and not row.spun, "the %s slid %.0f, %.0f and %.0f degrees" % [row.car, held[0], held[1], held[2]])


func test_driving_out_of_a_slide_ends_it_in_2_s_without_swinging_back() -> void:
	const LET_GO := 4.5
	var plan := func(t: float) -> float: return 30.0 if t < LET_GO else 0.0

	var rows: Array = await _slide(LIMITED_SLIP + OPEN_AXLE, true, plan, 10.0)

	for row: Dictionary in rows:
		assert_true(row.sliding_until < LET_GO + 2.0 and row.wrong < 20.0 and not row.spun, "the %s slid until %.1f s after, and %.0f degrees the other way" % [row.car, row.sliding_until - LET_GO, row.wrong])


func test_driver_a_quarter_second_late_keeps_sliding_without_spinning() -> void:
	var rows: Array = await _slide(LIMITED_SLIP, false, _hold_30, 13.5, [], 0.25)

	for row: Dictionary in rows:
		assert_true(not row.spun and row.widest < 75.0, "the %s got %.0f degrees out%s" % [row.car, row.widest, " and spun" if row.spun else ""])


func test_pedal_pressed_opens_at_its_rate() -> void:
	var now := PlayerDriver.pedal(0.2, 1.0, 3.0, 6.0, 0.1)

	assert_almost(now, 0.5, "a tenth of a second at 3 a second")


func test_pedal_let_go_closes_at_its_rate_and_not_at_once() -> void:
	var now := PlayerDriver.pedal(1.0, 0.0, 3.0, 6.0, 0.1)

	assert_almost(now, 0.4, "a tenth of a second at 6 a second")


func test_pedal_stops_at_where_the_trigger_is_held() -> void:
	var opening := PlayerDriver.pedal(0.45, 0.5, 3.0, 6.0, 0.1)
	var closing := PlayerDriver.pedal(0.55, 0.5, 3.0, 6.0, 0.1)

	assert_almost(opening, 0.5, "went past it opening")
	assert_almost(closing, 0.5, "went past it closing")


func test_throttle_key_let_go_has_the_engine_pulling_for_a_moment_longer() -> void:
	var cars := await _rolling_cars([Style.SEDAN])
	cars[0].add_child(PlayerDriver.new())
	Input.action_press("throttle")
	await physics_frames(TICKS_PER_SECOND / 2)
	Input.action_release("throttle")

	await physics_frames(TICKS_PER_SECOND / 12)
	var soon: float = cars[0].get_driver_input()[0]
	await physics_frames(TICKS_PER_SECOND / 8)
	var later: float = cars[0].get_driver_input()[0]

	assert_true(soon > 0.3 and soon < 0.7, "%.2f of the throttle a twelfth of a second after" % soon)
	assert_almost(later, 0.0, "still open after a fifth of a second")
