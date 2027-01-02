# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for a player who slides a car on purpose, for measuring and
# testing only: it turns in, pulls the handbrake until the tail is out, then
# holds a slide with the steering and the throttle, the way a person does it,
# by looking at how far out the tail is and how fast it's getting there.
# Nothing in the game uses it.
extends RefCounted

const TURN_IN := 0.15     # s of steering before the handbrake
const LONGEST_PULL := 1.0  # s
const FOOT_SPEED := 4.0     # pedal travels a second
const KEY_SLACK := 0.05    # rad the front wheels may be off before a key is tapped
const PlayerDriver := preload("res://scripts/vehicle/player_driver.gd")

## Steering for each radian the tail is out further than wanted, and each
## radian a second it's swinging out, in shares of full lock.
var steer_gain := 1.1
var steer_damping := 0.3
## Throttle for each radian it's short of what's wanted.
var throttle_gain := 0.8
var throttle_damping := 0.35
var throttle_base := 0.55
var throttle_learning := 1.0
## Seconds behind the car the driver's eyes are.
var late := 0.15
## Seconds ahead it judges where the tail will be when letting the handbrake go.
var look_ahead := 0.35
## The keyboard's throttle, as PlayerDriver moves it.
var key_rise: float = PlayerDriver.THROTTLE_RISE
var key_fall: float = PlayerDriver.THROTTLE_FALL
## 1 turns right.
var side := 1.0

var _car: RigidBody3D
var _keys := false
var _time := 0.0
var _pulling := true
var _seen: Array[Vector2] = []  # slide in rad, and its rate
var _throttle := 0.0
var _was := 0.0
var _learned := 0.0
var _foot := 0.0


func _init(car: RigidBody3D, keys := false) -> void:
	_car = car
	_keys = keys


## Degrees the tail hangs out in a right turn.
static func tail_out(car: RigidBody3D) -> float:
	var along := car.global_basis.inverse() * car.linear_velocity
	if along.length() < 1.0:
		return 0.0
	return -rad_to_deg(atan2(along.x, -along.z))


## Radians the front wheels are turned, to the right.
static func wheel_angle(car: RigidBody3D) -> float:
	var sum := 0.0
	for wheel in 2:
		var across: Vector3 = car.get_wheel_transform(wheel).basis.x
		sum += atan2(across.z, across.x)
	return 0.5 * sum


## Throttle that holds `speed` (m/s) in a straight line.
static func cruise(car: RigidBody3D, speed: float) -> float:
	return clampf((speed - car.linear_velocity.length()) * 0.5 + 0.15, 0.0, 1.0)


## One tick at the wheel. `want`: degrees of slide to hold, 0 to drive out of it.
func drive(want: float, delta: float, cruising: float) -> void:
	_time += delta
	var now := deg_to_rad(tail_out(_car)) * side
	_seen.append(Vector2(now, (now - _was) / delta))
	_was = now
	var seen: Vector2 = _seen[maxi(_seen.size() - 1 - roundi(late / delta), 0)]
	# Eyes are late, so a driver reckons with where the tail has got to since.
	seen.x += seen.y * late
	var wanted := deg_to_rad(want)
	# Point the wheels where the car is going, then a little more or less: it
	# unwinds the wheel as the tail comes round, before the slide is there.
	var lock := deg_to_rad(_car.max_steer_deg)
	var steer_wanted := -seen.x / lock - steer_gain * (seen.x - wanted) - steer_damping * seen.y + (0.25 if want > 0.0 else 0.0)
	var steer := clampf(steer_wanted, -1.0, 1.0)
	var throttle := 0.0
	var throttle_wanted := 0.0
	var handbrake := false
	if _time < TURN_IN:
		steer = 1.0
		throttle = cruise(_car, cruising)
	elif _pulling and want > 0.0:
		# Foot off, handbrake on, until the tail is on its way there: it goes
		# on swinging after the wheels turn again.
		handbrake = true
		if seen.x + look_ahead * seen.y > wanted or _time > TURN_IN + LONGEST_PULL:
			_pulling = false
			handbrake = false
	elif want > 0.0:
		# The foot learns what holds it, and moves no faster than a foot does.
		_learned = clampf(_learned + throttle_learning * (wanted - seen.x) * delta, -0.4, 0.4)
		var foot := clampf(throttle_base + _learned + throttle_gain * (wanted - seen.x) - throttle_damping * seen.y, 0.0, 1.0)
		_foot = move_toward(_foot, foot, FOOT_SPEED * delta)
		throttle = _foot
		throttle_wanted = foot
	else:
		_pulling = false
		# Out of it: ease off while it swings back, then pick the speed up.
		throttle = clampf(0.3 - absf(seen.x), 0.0, 0.3) if absf(seen.x) > 0.09 else cruise(_car, cruising)
	if _keys:
		# A key is all or nothing, so it's tapped: toward where the wheels should
		# point, when they're more than a little off, and let go of otherwise.
		var off := steer_wanted * lock - wheel_angle(_car) * side
		steer = signf(off) if absf(off) > KEY_SLACK or _time < TURN_IN else 0.0
		_throttle = PlayerDriver.pedal(_throttle, 1.0 if throttle_wanted > _throttle else 0.0, key_rise, key_fall, delta)
		throttle = _throttle
	_car.set_driver_input(throttle, 0.0, steer * side, handbrake)
