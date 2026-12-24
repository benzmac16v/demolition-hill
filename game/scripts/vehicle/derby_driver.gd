# SPDX-License-Identifier: GPL-3.0-or-later
# Bot for the demo derby: picks somebody, runs into them, backs off for
# another go. Given the choice it hits with the boot, like anyone who wants
# to keep a radiator.
extends "res://scripts/vehicle/bot_base.gd"

const CHOOSE_SECONDS := 2.5
## Impulse (N s) worth backing off for another run.
const GOOD_HIT := 3000.0
## Target this close to straight behind (radians) gets the boot.
const REVERSE_CONE := 0.6
const REVERSE_REACH := 24.0
## Close to the wall: stop backing away.
const WALL_MARGIN := 4.5

## 0..1: how hard it drives and how short its run-ups are.
var aggression := 0.5
var rng := RandomNumberGenerator.new()
var target: DHVehicle
var _choose_left := 0.0
var _backwards := false
## Seconds left getting clear after a hit, which way (-1: in reverse) and how.
var _clear_left := 0.0
var _clear_way := -1.0
var _clear_steer := 0.0
var _pushing_for := 0.0


func _ready() -> void:
	_car.impacted.connect(_on_impacted)


func _physics_process(tick: float) -> void:
	var delta := _time_to_think(tick)
	if delta <= 0.0:
		return
	if track == null or not _fit_to_drive(delta):
		return
	_choose_left -= delta
	if _clear_left > 0.0:
		_get_clear(delta)
		return
	if target == null or not target.is_alive() or _choose_left <= 0.0:
		_choose_target()
	if target == null:
		state = "alone"
		_car.set_driver_input(0.0, 0.0, 0.0, true)
		return
	_attack(delta)


func _attack(delta: float) -> void:
	# Where they'll be when we arrive.
	var gap := _car.global_position.distance_to(target.global_position)
	var arrive := clampf(gap / maxf(_car.linear_velocity.length(), 6.0), 0.0, 1.5)
	var aim := target.global_position + target.linear_velocity * arrive
	var local := _car.to_local(aim)
	var pedal := lerpf(0.75, 1.0, aggression)
	if _backwards:
		state = "reverse in"
		# Backing up, the tail goes the way the wheel is turned.
		_car.set_driver_input(0.0, pedal, clampf(atan2(local.x, local.z) * 1.8, -1.0, 1.0), false)
	else:
		state = "ram"
		_throttle_limit = DrivingUtil.ease_throttle(_car, _throttle_limit, delta)
		var throttle := minf(pedal, DrivingUtil.heading_throttle_cap(_car, aim))
		_car.set_driver_input(minf(throttle, maxf(_throttle_limit, 0.5)), 0.0, DrivingUtil.steer_toward(_car, aim, steer_gain), false)
	# Locked together or against the wall: enough of that.
	_pushing_for = _pushing_for + delta if _car.linear_velocity.length() < 1.5 else 0.0
	if _pushing_for > 1.3:
		_start_clearing()


func _get_clear(delta: float) -> void:
	state = "back off"
	_clear_left -= delta
	var heading := -_car.global_basis.z * _clear_way
	var ahead := track.track_coords(track.to_local(_car.global_position + heading * 3.5)).y
	if ahead > track.track_width * 0.5 - WALL_MARGIN + 3.0 and _car.linear_velocity.dot(heading) > 0.0:
		_clear_left = 0.0  # no room to go on
	if _clear_way < 0.0:
		_car.set_driver_input(0.0, 1.0, _clear_steer, false)
	else:
		_car.set_driver_input(0.8, 0.0, _clear_steer, false)
	if _clear_left <= 0.0:
		_choose_target()


func _start_clearing() -> void:
	_clear_way = 1.0 if _backwards else -1.0
	_clear_steer = rng.randf_range(-0.8, 0.8)
	_clear_left = rng.randf_range(1.6, 2.8) - aggression * 0.6
	_pushing_for = 0.0


## Somebody near, preferably side-on or already hurting; never the same
## choice for everyone, or the whole field would pile onto one car.
func _choose_target() -> void:
	_choose_left = CHOOSE_SECONDS
	var best := INF
	var before := target
	target = null
	for node in _car.get_tree().get_nodes_in_group(Traffic.GROUP):
		var other := node as DHVehicle
		if other == null or other == _car or not other.is_alive() or other.get_parent() != _car.get_parent():
			continue
		var to_them := other.global_position - _car.global_position
		var cost := to_them.length() * rng.randf_range(0.7, 1.4)
		var side_on := absf(to_them.normalized().dot(other.global_basis.x))
		cost -= side_on * 6.0
		cost -= 5.0 if other == before else 0.0
		if cost < best:
			best = cost
			target = other
	if target != null:
		var local := _car.to_local(target.global_position)
		_backwards = local.z > 0.0 and absf(atan2(local.x, local.z)) < REVERSE_CONE and local.length() < REVERSE_REACH


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	if impulse > GOOD_HIT and _clear_left <= 0.0:
		_start_clearing()


## Going round in circles is the whole idea.
func _may_dawdle() -> bool:
	return true
