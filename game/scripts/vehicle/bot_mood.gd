# SPDX-License-Identifier: GPL-3.0-or-later
# What a bot's personality makes of the moment: the slips and the showing off,
# grudges and nerves, picking a fight. The driver asks at a few points and
# does the driving itself. Random, but from the round's seed.
class_name BotMood
extends RefCounted

enum Act { NONE, SPIN, LIFT, FLICK }
const ACT_SECONDS := [0.0, 0.9, 0.8, 0.6]
## Showing off, it lets go of the handbrake once the car hangs out this far
## (the sine of it).
const SHOWY := 0.32
## Only in a turn taken at a fair speed is there anything to overdo.
const CORNERING := 0.25  # rad/s
const ACT_SPEED := 8.0
## A knock (N s) worth taking personally.
const KNOCK := 1500.0
const HUNT_SECONDS := 3.0
const HUNT_AHEAD := 15.0
const GRUDGE_AHEAD := 35.0
const TOOT_SECONDS := 1.2

var who: BotPersonality
## The car that last hit this one, while it's still held against it.
var enemy: DHVehicle
var _car: DHVehicle
var _rng := RandomNumberGenerator.new()
var _phase := 0.0
var _step := 0.0
var _clock := 0.0
var _act := Act.NONE
var _act_left := 0.0
var _act_steer := 0.0
var _enemy_left := 0.0
var _shaken_left := 0.0
var _hunt_left := 0.0
var _hunt_rest := 0.0
var _quarry: DHVehicle
var _hand := 0.0
var _toot_left := 0.0
var _velocity := Vector3.ZERO


func _init(car: DHVehicle, personality: BotPersonality, seed_value: int) -> void:
	_car = car
	who = personality
	_rng.seed = seed_value
	_phase = _rng.randf() * TAU
	_hunt_rest = _rng.randf_range(0.5, 1.0) * who.hunts
	if who.grudge > 0.0 or who.shaken > 0.0:
		car.impacted.connect(_on_impacted)


## Every thought, `delta` seconds after the last.
func update(delta: float) -> void:
	_step = delta
	_clock += delta
	_velocity = _car.linear_velocity
	_shaken_left -= delta
	_toot_left -= delta
	_hunt_rest -= delta
	_hunt_left -= delta
	_enemy_left -= delta
	if _enemy_left <= 0.0:
		enemy = null
	if _act_left > 0.0:
		_act_left -= delta
		if _act == Act.FLICK and absf(_velocity.normalized().dot(_car.global_basis.x)) > SHOWY:
			_act_left = 0.0
		return
	_act = Act.NONE
	var odds := who.spins + who.lifts + who.flicks
	if odds <= 0.0 or absf(_car.angular_velocity.y) < CORNERING or _car.get_forward_speed() < ACT_SPEED:
		return
	var draw := _rng.randf() * 60.0 / delta
	if draw >= odds:
		return
	_act = Act.SPIN if draw < who.spins else (Act.LIFT if draw < who.spins + who.lifts else Act.FLICK)
	_act_left = ACT_SECONDS[_act] * _rng.randf_range(0.8, 1.2)
	_act_steer = -signf(_car.angular_velocity.y)
	if _act == Act.FLICK:
		_toot_left = TOOT_SECONDS


## Drives the car through a slip or a bit of showing off. False: nothing going
## on, so the driver drives.
func acts_up() -> bool:
	if _act_left <= 0.0:
		return false
	match _act:
		Act.SPIN:
			# Off the gas with the back wheels locked: round it goes.
			_car.set_driver_input(0.0, 0.0, _act_steer, true)
		Act.LIFT:
			_car.set_driver_input(0.0, 0.35, _hand, false)
		Act.FLICK:
			_car.set_driver_input(0.0, 0.0, _act_steer * 0.7, true)
	return true


## How fast it dares to go, of `desired`.
func dares(desired: float) -> float:
	return desired * 0.85 if _shaken_left > 0.0 else desired


## Where its hands have got to on the way to `steer`.
func turns_wheel(steer: float) -> float:
	_hand = move_toward(_hand, steer, who.hands * _step) if who.hands > 0.0 else steer
	return _hand


## Metres off the line it meant to take.
func strays() -> float:
	return sin(_clock * 0.55 + _phase) * who.wander if who.wander > 0.0 else 0.0


## `line`, moved over in front of whoever is trying to get by.
func covers(line: float, traffic: Traffic, track: RaceTrack) -> float:
	if who.blocks <= 0.0:
		return line
	for seen in traffic.near():
		if seen[1] < -3.0 and absf(seen[2]) < 5.0 and seen[3] > 4.0:
			return lerpf(line, track.where(seen[0]).y, who.blocks)
	return line


## Who it means to run into just now, or null.
func quarry(traffic: Traffic) -> DHVehicle:
	if who.hunts <= 0.0 and enemy == null:
		return null
	if _quarry != null:
		if _hunt_left > 0.0 and is_instance_valid(_quarry) and _quarry.is_alive():
			return _quarry
		_quarry = null
		_hunt_rest = maxf(who.hunts, 4.0) * _rng.randf_range(0.7, 1.3)
	if _hunt_rest > 0.0:
		return null
	var worst := INF
	for seen in traffic.near():
		var other: DHVehicle = seen[0]
		var far: float = GRUDGE_AHEAD if other == enemy else (HUNT_AHEAD if who.hunts > 0.0 else 0.0)
		# A parked or wrecked one is no sport.
		if seen[1] < -2.0 or seen[1] > far or absf(seen[2]) > 7.0 or seen[3] < 4.0 or not other.is_alive():
			continue
		var shape := -1.0 if other == enemy else other.get_zone_health(Car.Zone.ENGINE) + float(seen[1]) * 2.0
		if shape < worst:
			worst = shape
			_quarry = other
	_hunt_left = HUNT_SECONDS
	if _quarry == null:
		_hunt_rest = 0.3  # look again shortly
	return _quarry


## For the horn: this one would like to be heard right now.
func wants_horn() -> bool:
	return _toot_left > 0.0


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	if impulse < KNOCK or not _car.is_inside_tree():
		return
	if _quarry != null and _hunt_left > 0.0:
		_hunt_left = 0.0  # got them
		return
	var other := Traffic.nearest_to(_car)
	if other == null:
		return
	var way := (other.global_position - _car.global_position).normalized()
	if _velocity.dot(way) > other.linear_velocity.dot(-way) + 2.0:
		return  # its own doing
	_shaken_left = who.shaken
	if who.grudge > 0.0:
		enemy = other
		_enemy_left = who.grudge
		_hunt_rest = minf(_hunt_rest, 0.5)
		_toot_left = TOOT_SECONDS
