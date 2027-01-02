# SPDX-License-Identifier: GPL-3.0-or-later
# Handbrake turns and slides for every body style, printed as tables
# (docs/VEHICLE_PHYSICS.md, "Sliding on purpose"). Not a test suite:
# godot --headless --fixed-fps 120 --path game --script res://tests/drift_ground.gd
#     [-- --surface=1 --speeds=40,60,90 --tests=flick,hold,angles,exit,late --styles=2,5,8 --keys --no-help --monster
#      --late=0.15 --seat=steer_gain:1.1 --trace]
# --keys drives as a keyboard does: full lock or none, floored or lifted.
# The driver here is a stand-in for a player. Nothing of it ships in the game.
extends SceneTree

const TPS := 120
const KMH := 1.0 / 3.6
const LANE := 400.0
var SlideDriver: GDScript

var _surface := 1
var _help := true
var _keys := false
var _styles := []
var _speeds := [40.0, 60.0, 90.0]
var _names := []
var _stands := 0.75  # m the origin is set down from
var _trace := false
var _monster := false  # one of our monster trucks instead
var _lag := 0.15
var _seat := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var tests := ["flick", "hold", "angles", "exit", "late"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--surface="):
			_surface = int(arg.get_slice("=", 1))
		elif arg == "--keys":
			_keys = true
		elif arg == "--trace":
			_trace = true
		elif arg.begins_with("--late="):
			_lag = float(arg.get_slice("=", 1))
		elif arg.begins_with("--seat="):
			for pair in arg.get_slice("=", 1).split(","):
				_seat[pair.get_slice(":", 0)] = float(pair.get_slice(":", 1))
		elif arg == "--no-help":
			_help = false
		elif arg == "--monster":
			_monster = true
		elif arg.begins_with("--tests="):
			tests = Array(arg.get_slice("=", 1).split(","))
		elif arg.begins_with("--speeds="):
			_speeds = Array(arg.get_slice("=", 1).split(",")).map(func(s): return float(s))
		elif arg.begins_with("--styles="):
			_styles = Array(arg.get_slice("=", 1).split(",")).map(func(s): return int(s))
	SlideDriver = load("res://tests/slide_driver.gd")
	_names = load("res://scripts/vehicle/car_body_builder.gd").STYLE_NAMES
	var trucks: GDScript = load("res://scripts/vehicle/monster_truck.gd")
	if _monster:
		_styles = [trucks.ours()[0]]
		_stands = trucks.stands()
	if _styles.is_empty():
		_styles = range(_names.size())
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", _surface)
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(9000.0, 4.0, 9000.0)
	collider.shape = slab
	collider.position.y = -2.0
	ground.add_child(collider)
	root.add_child(ground)
	print("surface %d, %s, driving help %s" % [_surface, "keys" if _keys else "stick and triggers", "on" if _help else "off"])
	for test: String in tests:
		for speed: float in _speeds:
			await call("_" + test, speed)
	quit()


## What a car is called: ours by name, a mod's or a monster truck by its id.
func _name(style: int) -> String:
	return _names[style] if style < _names.size() else str(load("res://scripts/mods/car_catalog.gd").id_of(style))


## Every style side by side, rolling straight at `speed` km/h.
func _rolling(speed: float) -> Array:
	var cars := []
	for i in _styles.size():
		var car: RigidBody3D = load("res://scenes/vehicles/sedan.tscn").instantiate()
		car.body_style = _styles[i]
		car.audio_enabled = false
		car.damage_enabled = false
		car.crumple_zones = false
		car.position = Vector3((i - _styles.size() * 0.5) * LANE, _stands, 0.0)
		root.add_child(car)
		car.can_sleep = false
		car.set_driving_help(_help)
		cars.append(car)
	for i in TPS:
		await physics_frame
	for tick in 2 * TPS:
		for car: RigidBody3D in cars:
			if tick < TPS:
				car.linear_velocity = -car.global_basis.z * speed * KMH
			car.set_driver_input(SlideDriver.cruise(car, speed * KMH), 0.0, 0.0, false)
		await physics_frame
	return cars


func _free(cars: Array) -> void:
	for car: RigidBody3D in cars:
		car.free()


## Turn in, pull the handbrake for a while with the foot off, then let go of
## everything: what the handbrake alone does.
func _flick(speed: float) -> void:
	print("\nflick at %.0f km/h: peak yaw (deg/s) / peak slide (deg) / s to 20 deg / km/h lost in 2 s / slide after 4 s" % speed)
	var rows := {}
	for pull: float in [0.0, 0.3, 0.6, 1.0]:
		var cars := await _rolling(speed)
		var yaw := cars.map(func(_c): return 0.0)
		var slide := cars.map(func(_c): return 0.0)
		var to_20 := cars.map(func(_c): return INF)
		var lost := cars.map(func(_c): return 0.0)
		for tick in 4 * TPS:
			var t := float(tick) / TPS
			for i in cars.size():
				var car: RigidBody3D = cars[i]
				var out: float = SlideDriver.tail_out(car)
				yaw[i] = maxf(yaw[i], rad_to_deg(-car.angular_velocity.y))
				slide[i] = maxf(slide[i], absf(out))
				if out >= 20.0 and to_20[i] == INF:
					to_20[i] = t
				if tick == 2 * TPS:
					lost[i] = speed - car.linear_velocity.length() / KMH
				var pulled := t >= 0.15 and t < 0.15 + pull
				var turning := t < 0.15 + maxf(pull, 0.3)
				var steer := (1.0 if _keys else 0.7) if turning else 0.0
				car.set_driver_input(0.0 if t >= 0.15 else SlideDriver.cruise(car, speed * KMH), 0.0, steer, pulled)
				if _trace and tick % 12 == 0 and t < 2.0:
					print("%-9s pull %.1f  %4.1f s  out %5.1f  yaw %5.1f deg/s  %5.1f km/h  wheels %4.1f deg  slip ratio %5.2f %5.2f %5.2f %5.2f  slide %4.1f %4.1f %4.1f %4.1f  load %5.0f %5.0f %5.0f %5.0f" % [_name(_styles[i]), pull, t, out, rad_to_deg(-car.angular_velocity.y), car.linear_velocity.length() / KMH, rad_to_deg(SlideDriver.wheel_angle(car)), car.get_wheel_slip(0).x, car.get_wheel_slip(1).x, car.get_wheel_slip(2).x, car.get_wheel_slip(3).x, car.get_wheel_slide(0), car.get_wheel_slide(1), car.get_wheel_slide(2), car.get_wheel_slide(3), car.get_wheel_load(0), car.get_wheel_load(1), car.get_wheel_load(2), car.get_wheel_load(3)])
			await physics_frame
		for i in cars.size():
			rows[i] = rows.get(i, "") + "  | %.1f s: %3.0f %3.0f %4s %3.0f %4.0f" % [pull, yaw[i], slide[i], ("%.2f" % to_20[i]) if to_20[i] < INF else "-", lost[i], SlideDriver.tail_out(cars[i])]
		_free(cars)
	for i in _styles.size():
		print("%-10s%s" % [_name(_styles[i]), rows[i]])


## One run with the stand-in driver: a flick, then `plan` says what slide to
## hold at each moment (degrees; 0 = drive out of it). Returns a row per car.
func _drive(speed: float, plan: Callable, seconds: float, late := 0.0, seat := {}) -> Array:
	var cars := await _rolling(speed)
	var drivers := cars.map(func(car: RigidBody3D) -> RefCounted:
		var d: RefCounted = SlideDriver.new(car, _keys)
		d.late = maxf(late, _lag)
		for key: String in _seat:
			d.set(key, _seat[key])
		for key: String in seat:
			d.set(key, seat[key])
		return d)
	var rows := cars.map(func(_c): return {"held": 0.0, "longest": 0.0, "run": 0.0, "widest": 0.0, "wrong": 0.0, "off": 0.0, "n": 0, "spun": false, "out_at": INF, "radius": 0.0, "speed": 0.0, "m": 0})
	for tick in int(seconds * TPS):
		var t := float(tick) / TPS
		for i in cars.size():
			var car: RigidBody3D = cars[i]
			var row: Dictionary = rows[i]
			var out: float = SlideDriver.tail_out(car)
			var want: float = plan.call(t)
			drivers[i].drive(want, 1.0 / TPS, speed * KMH)
			if _trace and tick % 12 == 0:
				var put: PackedFloat32Array = car.get_driver_input()
				print("%-9s %5.1f s  out %5.1f  yaw %5.1f deg/s  %5.1f km/h  steer %5.2f  gas %4.2f  hb %d  rear slip %5.2f %5.2f  rpm %4.0f gear %d" % [_name(_styles[i]), t, out, rad_to_deg(-car.angular_velocity.y), car.linear_velocity.length() / KMH, put[2], put[0], put[3], car.get_wheel_slip(2).x, car.get_wheel_slip(3).x, car.get_engine_rpm(), car.get_gear()])
			if row.spun:
				continue
			row.widest = maxf(row.widest, out)
			row.wrong = maxf(row.wrong, -out)
			if absf(out) > 100.0:
				row.spun = true
				continue
			var speed_now := car.linear_velocity.length()
			if want > 0.0 and t > 1.5:
				var sliding: bool = out > 15.0 and out < 60.0 and speed_now > 5.0
				row.run = row.run + 1.0 / TPS if sliding else 0.0
				row.held += 1.0 / TPS if sliding else 0.0
				row.longest = maxf(row.longest, row.run)
				row.off += absf(out - want)
				row.n += 1
				if sliding and absf(car.angular_velocity.y) > 0.05:
					row.radius += speed_now / absf(car.angular_velocity.y)
					row.speed += speed_now
					row.m += 1
			elif want <= 0.0 and t > 1.5:
				if absf(out) < 5.0 and speed_now > 3.0:
					row.out_at = minf(row.out_at, t)
				elif row.out_at < INF and absf(out) > 8.0:
					row.out_at = INF  # it came back
		await physics_frame
	for i in cars.size():
		rows[i].end = SlideDriver.tail_out(cars[i])
		rows[i].end_speed = cars[i].linear_velocity.length() / KMH
	_free(cars)
	return rows


## A 30 degree slide for as long as it can be held, up to 12 s.
func _hold(speed: float) -> void:
	print("\nhold 30 deg from %.0f km/h, 12 s: s in a slide (15-60 deg) / longest stretch / mean error deg / radius m / km/h in it / how it ended" % speed)
	var rows := await _drive(speed, func(_t: float) -> float: return 30.0, 13.5)
	for i in _styles.size():
		var r: Dictionary = rows[i]
		print("%-10s %5.1f %5.1f %5.1f %5.0f %4.0f  %s" % [_name(_styles[i]), r.held, r.longest, r.off / maxf(r.n, 1), r.radius / maxf(r.m, 1), r.speed / maxf(r.m, 1) / KMH, "spun" if r.spun else "%.0f deg at %.0f km/h" % [r.end, r.end_speed]])


## 20 degrees, then 40, then 20 again, 3 s each.
func _angles(speed: float) -> void:
	print("\n20 -> 40 -> 20 deg from %.0f km/h: mean slide in the last 1.5 s of each / spun" % speed)
	var cars_mean := {}
	var plan := func(t: float) -> float: return 20.0 if t < 4.5 or t >= 7.5 else 40.0
	# Three runs that stop at the end of each stage would cost three times as
	# much; instead one run, sampled through a wrapped plan.
	var marks := [[3.0, 4.5], [6.0, 7.5], [9.0, 10.5]]
	var cars := await _rolling(speed)
	var drivers := cars.map(func(car: RigidBody3D) -> RefCounted: return SlideDriver.new(car, _keys))
	var sums := cars.map(func(_c): return [0.0, 0.0, 0.0])
	var spun := cars.map(func(_c): return false)
	for tick in int(10.5 * TPS):
		var t := float(tick) / TPS
		for i in cars.size():
			drivers[i].drive(plan.call(t), 1.0 / TPS, speed * KMH)
			var out: float = SlideDriver.tail_out(cars[i])
			spun[i] = spun[i] or absf(out) > 100.0
			for m in 3:
				if t >= marks[m][0] and t < marks[m][1]:
					sums[i][m] += out / (1.5 * TPS)
		await physics_frame
	_free(cars)
	for i in _styles.size():
		print("%-10s %4.0f %4.0f %4.0f  %s" % [_name(_styles[i]), sums[i][0], sums[i][1], sums[i][2], "spun" if spun[i] else ""])
	cars_mean.clear()


## Hold 30 degrees for 3 s, then drive out of it.
func _exit(speed: float) -> void:
	print("\nexit from 30 deg, from %.0f km/h: s to under 5 deg for good / widest deg / swung the other way deg / spun" % speed)
	var rows := await _drive(speed, func(t: float) -> float: return 30.0 if t < 4.5 else 0.0, 10.0)
	for i in _styles.size():
		var r: Dictionary = rows[i]
		print("%-10s %5s %4.0f %4.0f  %s" % [_name(_styles[i]), ("%.1f" % (r.out_at - 4.5)) if r.out_at < INF else "-", r.widest, r.wrong, "spun" if r.spun else ""])


## The same hold with a driver who sees everything late.
func _late(speed: float) -> void:
	print("\nhold 30 deg from %.0f km/h with a driver 0.05 / 0.25 / 0.35 s late: longest stretch s, * = spun" % speed)
	var line := {}
	for late: float in [0.05, 0.25, 0.35]:
		var rows := await _drive(speed, func(_t: float) -> float: return 30.0, 13.5, late)
		for i in _styles.size():
			line[i] = line.get(i, "") + " %5.1f%s" % [rows[i].longest, "*" if rows[i].spun else " "]
	for i in _styles.size():
		print("%-10s%s" % [_name(_styles[i]), line[i]])
