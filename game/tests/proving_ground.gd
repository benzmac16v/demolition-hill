# SPDX-License-Identifier: GPL-3.0-or-later
# Road tests for every body style, printed as a table to hold against figures
# for real cars (docs/VEHICLE_PHYSICS.md, "Road tests"). Not a test suite:
# godot --headless --fixed-fps 120 --path game --script res://tests/proving_ground.gd
#     [-- --surface=7 --tests=stand,accel,brake,skid,corner,step,coast,stop,gears,swerve,trip,climb,humps --styles=0,1]
# --help-driver turns driving help on; --sets compares tires, not cars.
extends SceneTree

const TPS := 120
const MPH := 0.44704
const G := 9.81
const RADIUS := 45.0  # m, the skidpad
const LANE := 130.0

var _surface := 7
var _help := false  # the driver does the work
var _styles := []
var _names := []
var _sets := false  # six sedans, one on each set of tires
var _results := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var tests := ["stand", "accel", "brake", "skid", "step", "coast"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--surface="):
			_surface = int(arg.get_slice("=", 1))
		elif arg == "--sets":
			_sets = true
		elif arg == "--help-driver":
			_help = true
		elif arg.begins_with("--tests="):
			tests = Array(arg.get_slice("=", 1).split(","))
		elif arg.begins_with("--styles="):
			_styles = Array(arg.get_slice("=", 1).split(",")).map(func(s): return int(s))
	var builder: GDScript = load("res://scripts/vehicle/car_body_builder.gd")
	_names = builder.STYLE_NAMES
	if _sets:
		_names = load("res://scripts/rules/tires.gd").NAMES
	if _styles.is_empty():
		_styles = range(_names.size())
	for style in _styles:
		_results[style] = {}
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", _surface)
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()  # Jolt's endless plane ends a kilometre out
	slab.size = Vector3(9000.0, 4.0, 9000.0)
	collider.shape = slab
	collider.position.y = -2.0
	ground.add_child(collider)
	root.add_child(ground)
	for test: String in tests:
		var cars := _line_up()
		for i in TPS:
			await physics_frame
		await call("_" + test, cars)
		for car in cars:
			car.free()
	_report()
	quit()


func _line_up() -> Array:
	var cars := []
	for i in _styles.size():
		var car: Node3D = load("res://scenes/vehicles/sedan.tscn").instantiate()
		car.body_style = 0 if _sets else _styles[i]
		car.tires = _styles[i] if _sets else 0
		car.audio_enabled = false
		car.damage_enabled = false
		car.crumple_zones = false
		car.position = Vector3((i - _styles.size() * 0.5) * LANE, 0.75, 0.0)
		root.add_child(car)
		car.can_sleep = false
		car.set_driving_help(_help)
		cars.append(car)
	return cars


## Height of the centre of mass, share of the weight on the front wheels, and
## how far the body tips nose-down at rest.
func _stand(cars: Array) -> void:
	for i in cars.size():
		var front: float = cars[i].get_wheel_load(0) + cars[i].get_wheel_load(1)
		var rear: float = cars[i].get_wheel_load(2) + cars[i].get_wheel_load(3)
		_put(i, "CoM m", (cars[i].global_transform * cars[i].center_of_mass).y)
		_put(i, "front %", 100.0 * front / (front + rear))
		_put(i, "nose down deg", -rad_to_deg(cars[i].rotation.x))
		_put(i, "rear brake %", 100.0 * cars[i].brake_torque_rear / (cars[i].brake_torque_rear + cars[i].brake_torque_front))


func _put(i: int, key: String, value: float) -> void:
	_results[_styles[i]][key] = value


## Rolling at `speed` with the wheels turning.
func _launch(cars: Array, speed: float) -> void:
	for car in cars:
		car.linear_velocity = -car.global_basis.z * speed
	for i in TPS / 2:
		for car in cars:
			car.set_driver_input(0.25, 0.0, 0.0, false)
		await physics_frame


## The driver holds it straight: a live axle pulls to the right under power.
func _accel(cars: Array) -> void:
	var from: Array = cars.map(func(car): return car.global_position)
	for t in 45 * TPS:
		for i in cars.size():
			var turned: float = atan2(-cars[i].linear_velocity.x, maxf(-cars[i].linear_velocity.z, 3.0)) + cars[i].rotation.y
			cars[i].set_driver_input(1.0, 0.0, clampf(turned * 2.0 + cars[i].angular_velocity.y * 0.4, -1.0, 1.0), false)
		await physics_frame
		for i in cars.size():
			var done: Dictionary = _results[_styles[i]]
			var v: float = cars[i].get_forward_speed()
			if v > 30 * MPH and not done.has("0-30"):
				_put(i, "0-30", (t + 1.0) / TPS)
			if v > 60 * MPH and not done.has("0-60"):
				_put(i, "0-60", (t + 1.0) / TPS)
			if from[i].distance_to(cars[i].global_position) > 402.3 and not done.has("1/4 s"):
				_put(i, "1/4 s", (t + 1.0) / TPS)
				_put(i, "1/4 mph", v / MPH)
			done["top mph"] = v / MPH


## 60-0 mph with the pedal to the floor, and with the best the pedal can do.
func _brake(cars: Array) -> void:
	for pedal in [1.0, 0.85, 0.7, 0.55]:
		for car in cars:
			car.global_transform = Transform3D(Basis.IDENTITY, Vector3(car.global_position.x, car.global_position.y, 0.0))
			car.angular_velocity = Vector3.ZERO
		await _launch(cars, 61.0 * MPH)
		var from: Array = cars.map(func(car): return car.global_position)
		var speed: Array = cars.map(func(car): return car.linear_velocity.length())
		var going := range(cars.size())
		for t in 12 * TPS:
			for i in cars.size():
				cars[i].set_driver_input(0.0, pedal if i in going else 0.0, 0.0, i not in going)
			await physics_frame
			for i: int in going.duplicate():
				if cars[i].get_forward_speed() < 0.4:
					going.erase(i)
					var ft: float = from[i].distance_to(cars[i].global_position) * pow(60.0 * MPH / speed[i], 2.0) / 0.3048
					if pedal == 1.0:
						_put(i, "60-0 locked ft", ft)
					_put(i, "60-0 best ft", minf(ft, _results[_styles[i]].get("60-0 best ft", INF)))
			if going.is_empty():
				break


## From 40 km/h, in metres.
func _stop(cars: Array) -> void:
	await _launch(cars, 40.0 / 3.6)
	var from: Array = cars.map(func(car): return car.global_position)
	var speed: Array = cars.map(func(car): return car.linear_velocity.length())
	var going := range(cars.size())
	for t in 20 * TPS:
		for i in cars.size():
			cars[i].set_driver_input(0.0, 1.0 if i in going else 0.0, 0.0, i not in going)
		await physics_frame
		for i: int in going.duplicate():
			if cars[i].get_forward_speed() < 0.4:
				going.erase(i)
				_put(i, "stop m", from[i].distance_to(cars[i].global_position) * pow(40.0 / 3.6 / speed[i], 2.0))


## The hardest it turns at 40 km/h as the lock is slowly wound on, over half a
## second. Suits loose ground, where the skidpad's careful driver gives up early.
func _corner(cars: Array) -> void:
	await _launch(cars, 40.0 / 3.6)
	var was: Array = cars.map(func(car): return car.linear_velocity)
	var side: Array = cars.map(func(_car): return 0.0)
	var best: Array = cars.map(func(_car): return 0.0)
	for t in 14 * TPS:
		for i in cars.size():
			var v: Vector3 = cars[i].linear_velocity
			var turned := Vector2(was[i].x, was[i].z).angle_to(Vector2(v.x, v.z))
			side[i] += (absf(turned) * TPS * v.length() / G - side[i]) * 2.0 / TPS
			best[i] = maxf(best[i], side[i])
			was[i] = v
			cars[i].set_driver_input(clampf((40.0 / 3.6 - v.length()) * 0.5 + 0.1, 0.0, 1.0), 0.0, t / (12.0 * TPS), false)
		await physics_frame
	for i in cars.size():
		_put(i, "corner g", best[i])


## A steady circle, gaining speed until it runs wide. The steering needed at
## each g gives the understeer gradient; the body's lean the roll gradient.
func _skid(cars: Array) -> void:
	var centre: Array = cars.map(func(car): return car.global_position + Vector3(RADIUS, 0, 0))
	await _launch(cars, 6.0)
	var g := []
	var steer := []
	var trace := []
	var trim := []
	for car in cars:
		g.append(0.0)
		steer.append(0.0)
		trace.append([])
		trim.append(0.0)
	for t in 55 * TPS:
		var aim := 6.0 + t * 0.26 / TPS
		for i in cars.size():
			var car = cars[i]
			var out: Vector3 = car.global_position - centre[i]
			out.y = 0.0
			var wide := out.length() - RADIUS
			var v: Vector3 = car.linear_velocity
			var drift := v.dot(out.normalized())
			trim[i] = clampf(trim[i] + (wide * 0.03 + drift * 0.10) / TPS, 0.0, 1.0)
			var turn := clampf(trim[i] + wide * 0.03 + drift * 0.08, -1.0, 1.0)
			var behind: float = aim - v.length()
			car.set_driver_input(clampf(behind * 0.8 + 0.12, 0.0, 1.0), 0.0, turn, false)
			var lateral: float = v.length() * car.angular_velocity.length() / G
			g[i] += (lateral - g[i]) * 2.0 / TPS
			steer[i] += (_steer_angle(car) - steer[i]) * 2.0 / TPS
			if absf(wide) < 1.5 and t > 3 * TPS and t % 12 == 0:
				trace[i].append([v.length_squared() / out.length() / G, rad_to_deg(steer[i]), _lean(car), rad_to_deg(atan2(drift, absf(v.dot(car.global_basis.z))))])
		await physics_frame
	for i in cars.size():
		var best := 0.0
		for row in trace[i]:
			best = maxf(best, row[0])
		_put(i, "skidpad g", best)
		# Slopes between 0.2 and 0.5 g (or two thirds of what it has).
		var top := minf(0.5, best * 0.66)
		var low := _near(trace[i], top * 0.4)
		var high := _near(trace[i], top)
		_put(i, "understeer deg/g", (high[1] - low[1]) / (high[0] - low[0]))
		_put(i, "roll deg/g", (high[2] - low[2]) / (high[0] - low[0]))
		_put(i, "steer at limit", _near(trace[i], best * 0.97)[1] - rad_to_deg(3.0 / RADIUS))


static func _near(rows: Array, g: float) -> Array:
	var sum := [0.0, 0.0, 0.0]
	var n := 0
	for row in rows:
		if absf(row[0] - g) < 0.02:
			n += 1
			for k in 3:
				sum[k] += row[k]
	return sum.map(func(x): return x / maxi(n, 1))


## What the driver asks for at the wheel, in degrees at the road. The wheels
## themselves give a little under load, which is part of the understeer.
static func _steer_angle(car) -> float:
	return car.get_driver_input()[2] * deg_to_rad(car.max_steer_deg) / (1.0 + absf(car.get_forward_speed()) / 16.0)


static func _lean(car) -> float:
	return rad_to_deg(absf(asin(clampf(car.global_basis.x.y, -1.0, 1.0))))


## 50 mph, then the wheel turned at once: how soon it answers, and by how much
## it overshoots.
func _step(cars: Array) -> void:
	await _launch(cars, 50.0 * MPH)
	var rates := []
	for car in cars:
		rates.append(PackedFloat32Array())
	for t in 3 * TPS:
		for i in cars.size():
			cars[i].set_driver_input(0.2, 0.0, 0.18, false)
			rates[i].append(absf(cars[i].angular_velocity.y))
		await physics_frame
	for i in cars.size():
		var settled := 0.0
		var peak := 0.0
		for t in range(2 * TPS, 3 * TPS):
			settled += rates[i][t] / TPS
		var at := -1
		for t in 3 * TPS:
			peak = maxf(peak, rates[i][t])
			if at < 0 and rates[i][t] > settled * 0.9:
				at = t
		_put(i, "yaw 90% s", at / float(TPS))
		_put(i, "overshoot %", (peak / settled - 1.0) * 100.0)


## Two sudden lane changes, there and back, at 45 mph: the wheel thrown over,
## back past the middle and straight again, half lock and then all of it. "up":
## the most wheels off the ground at once; a car that ends on its side has a
## lean past 60.
func _swerve(cars: Array) -> void:
	for lock in [0.5, 1.0]:
		for car in cars:
			car.global_transform = Transform3D(Basis.IDENTITY, Vector3(car.global_position.x, 0.75, 0.0))
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
		await _launch(cars, 45.0 * MPH)
		var title := "half" if lock < 1.0 else "full"
		var lean: Array = cars.map(func(_car): return 0.0)
		var up: Array = cars.map(func(_car): return 0)
		for t in 6 * TPS:
			var beat := int(t / (0.7 * TPS))
			var turn: float = [1.0, -1.0, -1.0, 1.0][beat] * lock if beat < 4 else 0.0
			for i in cars.size():
				cars[i].set_driver_input(0.2, 0.0, turn, false)
			await physics_frame
			for i in cars.size():
				lean[i] = maxf(lean[i], rad_to_deg(cars[i].global_basis.y.angle_to(Vector3.UP)))
				up[i] = maxi(up[i], range(4).filter(func(w): return cars[i].get_wheel_load(w) <= 0.0).size())
		for i in cars.size():
			_put(i, "%s lock lean" % title, lean[i])
			_put(i, "up, %s" % title, up[i])


## Sliding sideways into a 15 cm kerb: the speed that puts it over.
func _trip(cars: Array) -> void:
	var kerb := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(0.4, 0.3, 12.0)
	collider.shape = slab
	for i in cars.size():
		var one := collider.duplicate()
		one.position.x = (i - cars.size() * 0.5) * LANE + 4.0
		kerb.add_child(one)
	collider.free()
	root.add_child(kerb)
	for mph in range(10, 61, 5):
		for i in cars.size():
			cars[i].global_transform = Transform3D(Basis.IDENTITY, Vector3((i - cars.size() * 0.5) * LANE, 0.75, 0.0))
			cars[i].linear_velocity = Vector3(mph * MPH, 0.0, 0.0)
			cars[i].angular_velocity = Vector3.ZERO
		for t in 4 * TPS:
			for car in cars:
				car.set_driver_input(0.0, 0.0, 0.0, false)
			await physics_frame
		for i in cars.size():
			if cars[i].global_basis.y.y < 0.5 and not _results[_styles[i]].has("trips mph"):
				_put(i, "trips mph", mph)
	kerb.free()


## The steepest hill it gets up from walking pace, in first, in percent.
func _climb(cars: Array) -> void:
	for car in cars:
		_put(cars.find(car), "climbs %", 0.0)
	for grade in range(20, 101, 10):
		var slope := atan(grade / 100.0)
		var hill := StaticBody3D.new()
		hill.set_meta("dh_surface", _surface)
		var collider := CollisionShape3D.new()
		var slab := BoxShape3D.new()
		slab.size = Vector3(4000.0, 2.0, 200.0)
		collider.shape = slab
		hill.add_child(collider)
		hill.transform = Transform3D(Basis(Vector3.RIGHT, slope), Vector3(0, 300, 0))
		root.add_child(hill)
		var along := -hill.global_basis.z
		for i in cars.size():
			cars[i].global_transform = Transform3D(hill.global_basis, hill.global_position + hill.global_basis.y * 1.75 + Vector3.RIGHT * (i - cars.size() * 0.5) * 20.0)
			cars[i].linear_velocity = along * 2.0
			cars[i].angular_velocity = Vector3.ZERO
			cars[i].set_gear_request(1)
		var from: Array = cars.map(func(car): return car.global_position)
		for t in 6 * TPS:
			for car in cars:
				car.set_driver_input(0.8, 0.0, 0.0, false)
			await physics_frame
		for i in cars.size():
			if (cars[i].global_position - from[i]).dot(along) > 4.0 and cars[i].linear_velocity.dot(along) > 0.5:
				_put(i, "climbs %", grade)
		hill.free()


## Humps under one side and then the other, so that the body is twisted from
## corner to corner: how high they can be for it to get over them in 12 s from a
## standstill, and the most it leans and the most wheels hang on the last of these.
func _humps(cars: Array) -> void:
	for height: float in [0.1, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45]:
		var ground := StaticBody3D.new()
		ground.set_meta("dh_surface", _surface)
		for i in cars.size():
			for k in 6:
				var collider := CollisionShape3D.new()
				var log_ := CylinderShape3D.new()
				log_.radius = (0.75 * 0.75 + height * height) / (2.0 * height)  # a round back a metre and a half long
				log_.height = 1.2
				collider.shape = log_
				collider.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3((i - cars.size() * 0.5) * LANE + (0.75 if k % 2 else -0.75), height - log_.radius, -6.0 - k * 1.9))
				ground.add_child(collider)
		root.add_child(ground)
		var lean: Array = cars.map(func(_car): return 0.0)
		var up: Array = cars.map(func(_car): return 0)
		for i in cars.size():
			cars[i].global_transform = Transform3D(Basis.IDENTITY, Vector3((i - cars.size() * 0.5) * LANE, 0.75, 0.0))
			cars[i].linear_velocity = Vector3.ZERO
			cars[i].angular_velocity = Vector3.ZERO
			cars[i].set_gear_request(1)
		for t in 12 * TPS:
			for i in cars.size():
				var behind: float = 2.0 - cars[i].get_forward_speed()
				cars[i].set_driver_input(clampf(behind * 0.5 + 0.1, 0.0, 0.9), 0.0, clampf(cars[i].rotation.y * 2.0, -1.0, 1.0), false)
			await physics_frame
			for i in cars.size():
				lean[i] = maxf(lean[i], _lean(cars[i]))
				if t > TPS:
					up[i] = maxi(up[i], range(4).filter(func(w): return cars[i].get_wheel_load(w) <= 0.0).size())
		for i in cars.size():
			if cars[i].global_position.z < -19.0 and cars[i].global_basis.y.y > 0.5:
				_put(i, "humps m", height)
				_put(i, "humps lean", lean[i])
				_put(i, "humps up", up[i])
		ground.free()


## Out of gear from 60 mph.
func _coast(cars: Array) -> void:
	await _launch(cars, 61.0 * MPH)
	var speed: Array = cars.map(func(car): return car.linear_velocity.length())
	for t in 5 * TPS:
		for car in cars:
			car.set_gear_request(0)
			car.set_driver_input(0.0, 0.0, 0.0, false)
		await physics_frame
	for i in cars.size():
		_put(i, "coast g", (speed[i] - cars[i].linear_velocity.length()) / 5.0 / G)


## Where the automatic changes up, floored, and the revs at a steady cruise in
## the gear it settles in. "off %": the most the speed that follows from the
## revs, gear and wheel then differs from the real one.
func _gears(cars: Array) -> void:
	var was: Array = cars.map(func(car): return car.get_gear())
	var pedal: Array = cars.map(func(_car): return 0.0)
	for car in cars:
		car.position.z = 4000.0  # the ground ends 4.5 km out
		car.set_driving_help(true)
	for t in 45 * TPS:
		_hold_straight(cars, cars.map(func(_car): return 1.0))
		await physics_frame
		for i in cars.size():
			if cars[i].get_gear() != was[i]:
				was[i] = cars[i].get_gear()
				_put(i, "into %d mph" % was[i], cars[i].get_forward_speed() / MPH)
	for mph: int in [70, 50, 30]:
		for car in cars:
			car.position.z = 4000.0
		for t in 60 * TPS:
			for i in cars.size():
				var behind: float = mph * MPH - cars[i].get_forward_speed()
				pedal[i] = clampf(pedal[i] + behind * 0.02 / TPS, 0.0, 0.6)
			_hold_straight(cars, range(cars.size()).map(func(i): return clampf(pedal[i] + (mph * MPH - cars[i].get_forward_speed()) * 0.15, 0.0, 0.7)))
			await physics_frame
		for i in cars.size():
			var car = cars[i]
			var turns: float = car.get_engine_rpm() / 60.0 / (car.gear_ratios[car.get_gear() - 1] * car.final_drive)
			_put(i, "rpm at %d" % mph, car.get_engine_rpm())
			_put(i, "off %%, %d" % mph, (turns * TAU * car.wheel_radius / car.get_forward_speed() - 1.0) * 100.0)


func _hold_straight(cars: Array, throttle: Array) -> void:
	for i in cars.size():
		var turned: float = atan2(-cars[i].linear_velocity.x, maxf(-cars[i].linear_velocity.z, 3.0)) + cars[i].rotation.y
		cars[i].set_driver_input(throttle[i], 0.0, clampf(turned * 2.0 + cars[i].angular_velocity.y * 0.4, -1.0, 1.0), false)


func _report() -> void:
	var keys: Array = _results[_styles[0]].keys()
	for style in _styles:
		for key in _results[style]:
			if key not in keys:
				keys.append(key)
	print("| Car | ", " | ".join(PackedStringArray(keys)), " |")
	for style in _styles:
		var cells := PackedStringArray()
		for key in keys:
			cells.append("%.2f" % _results[style][key] if _results[style].has(key) else "-")
		print("| ", _names[style], " | ", " | ".join(cells), " |")
