# SPDX-License-Identifier: GPL-3.0-or-later
# Monster trucks: 5.4 t on four tires 1.68 m tall and 1.09 m wide, solid axles on
# four links, 66 cm of travel on nitrogen shocks, a blown V8 on methanol, four
# driven wheels, all of which steer.
#
# One is a car recipe (CarCatalog) with "monster": true, so size, weight and
# engine speeds come from there like any other car's. What a car on ordinary
# wheels hasn't got is here. Ours are in assets/monster; they're admitted the
# first time somebody asks, and never turn up among the ordinary cars.
class_name MonsterTruck
extends RefCounted

const OURS := ["iron_mule", "marsh_hornet", "grandpas_hammer"]
const FOLDER := "res://assets/monster/%s.json"

## The springs and tires, for SPRUNG_FOR kg.
const SPRUNG_FOR := 5400.0
## Metres: an axle from hanging to the bump stop, and how far below the wheel
## mount it hangs.
const TRAVEL := 0.66
const REST := 1.05
const MOUNT := -0.55
## A tire at 1.5 bar: our own estimate, no measurements turned up. It gives
## 4 cm under a parked truck and bounces, as there's next to nothing in it to
## damp that.
const TIRE_RATE := 330000.0
const TIRE_DAMPING := 2200.0
const SPRING := 42000.0
const GAS_RISE := 1.2
const BUMP := 6500.0
const REBOUND := 11000.0
const ANTI_ROLL := 26000.0
## Centre of mass, metres above the ground. Axles and tires are over a third
## of the weight and sit low; engine and cage don't.
const TOP_HEAVY := 1.55
## About the centre of mass: pitch, yaw, roll.
const INERTIA := Vector3(14500.0, 16500.0, 6800.0)
## Wheel, tire, planetary hub and its half of an axle shaft.
const WHEEL_INERTIA := 125.0
## Torque at DHVehicle's curve points, idle to redline, N*m: 1,540 hp at 7,000 rpm.
const TORQUE := [750.0, 1250.0, 1600.0, 1700.0, 1560.0, 1300.0]
const FRONT_BRAKE := 9000.0
const REAR_BRAKE := 7500.0
## Soft carcass, 12 cm blocks: more than a street tire gets out of the same ground.
const GRIP := 1.12
const FRONT_LOCK := 32.0
const REAR_LOCK := 25.0
## How high the sedan's origin stands on its 0.36 m wheels.
const SEDAN_STANDS := 0.73

static var _ours: Array[int] = []


## Our trucks' car numbers. There are always some.
static func ours() -> Array[int]:
	if _ours.is_empty():
		for id: String in OURS:
			var problems := PackedStringArray()
			var style := CarCatalog.admit(id, FileAccess.get_file_as_string(FOLDER % id), problems)
			if style < 0:
				push_error("%s: %s" % [id, ", ".join(problems)])
			else:
				_ours.append(style)
	return _ours


## How high the origin is when it's parked, metres.
static func stands() -> float:
	return REST - _sag() - MOUNT + 0.84 - 0.04


static func _sag() -> float:
	# Where the shock holds a quarter of the truck.
	var low := 0.0
	var high := TRAVEL
	for i in 24:
		var at := (low + high) * 0.5
		if SPRING * at * (1.0 + GAS_RISE * pow(at / TRAVEL, 2.0)) < SPRUNG_FOR * 9.81 / 4.0:
			low = at
		else:
			high = at
	return low


## Instead of the rigid core that the crushable metal of a car leaves: the
## chassis under the floor, and the shell with its cage all the way out.
static func fit(car: DHVehicle) -> void:
	car.crumple_zones = false
	var half := car.body_size.y * 0.5
	for side: float in [-1.0, 1.0]:
		var end := car.get_node_or_null(^"FrontCollider" if side < 0.0 else ^"RearCollider") as CollisionShape3D
		if end != null:
			_set_box(end, Vector3(car.body_size.x - 0.1, 0.62, half - 0.9), Vector3(0.0, 0.02, side * (half + 0.9) * 0.5))
	var lower := car.get_node_or_null(^"LowerCollider") as CollisionShape3D
	if lower != null:
		_set_box(lower, Vector3(1.1, 0.75, car.body_size.y * 0.72), Vector3(0.0, -0.45, 0.0))


static func _set_box(node: CollisionShape3D, size: Vector3, at: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	node.shape = box
	node.position = at


## The last word on how it drives, after CarSpecs.apply().
static func tune(car: DHVehicle, size: Dictionary) -> void:
	var share := car.mass / SPRUNG_FOR
	car.solid_axles = true
	car.front_locked = true
	car.locked_differential = true
	car.limited_slip = false
	car.rest_length = REST
	car.travel = TRAVEL
	car.mount_height = MOUNT
	car.spring_rate = SPRING * share
	car.gas_rise = GAS_RISE
	car.bump_damping = BUMP * share
	car.rebound_damping = REBOUND * share
	car.bump_stop_rate = 450000.0
	car.front_anti_roll = ANTI_ROLL * share
	car.rear_anti_roll = ANTI_ROLL * share
	car.front_roll_center = 0.0
	car.rear_roll_center = 0.0
	car.front_roll_steer = 0.0
	car.rear_roll_steer = 0.0
	car.front_weight = 0.5
	car.tread_width = size.get("wheel_width", 1.0) * 0.92
	car.tire_rate = TIRE_RATE
	car.tire_damping = TIRE_DAMPING
	car.nominal_load = car.mass * 9.81 / 2.5
	car.relaxation_length = 0.9
	car.wheel_inertia = WHEEL_INERTIA
	car.center_of_mass = Vector3(0.0, TOP_HEAVY - stands(), 0.0)
	car.inertia = INERTIA * share
	car.grip_scale = GRIP
	car.engine_torque_scale = 1.0
	car.engine_brake_torque = 260.0
	car.set_engine(1200.0, 8000.0, PackedFloat32Array(TORQUE))
	car.brake_torque_front = FRONT_BRAKE
	car.brake_torque_rear = REAR_BRAKE
	car.handbrake_torque = 11000.0
	car.max_steer_deg = FRONT_LOCK
	car.rear_steer_deg = REAR_LOCK
