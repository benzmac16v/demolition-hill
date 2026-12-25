# SPDX-License-Identifier: GPL-3.0-or-later
# What every bot can do whatever the event: hold a line and a speed without
# overdriving the tyres, back out of a wall, turn round after a spin, and say
# so when it's stuck for good. Drivers build on this (ChaserDriver for the
# hill, RacerDriver, DerbyDriver).
extends Node

@export var steer_gain := 1.4

## Seconds nearly stationary before asking for a respawn.
@export var stuck_seconds := 4.0

## Seconds without getting anywhere along the track (a three-point turn that
## never comes out) before asking for a respawn.
@export var no_progress_seconds := 8.0

## Emitted when the bot is stuck (flipped, high-centred, wedged).
signal stuck

## Steering (share of full lock) per rad/s of unwanted turning.
const SPIN_DAMPING := 0.7
const U_TURN_SPEED := 4.0  # m/s
const U_TURN_BANK := 0.05  # about 3 degrees

var _since_thought := 0.0
var _think_turn := -1
var track: RaceTrack
## The line round the track this bot likes, metres from the centreline.
var favourite_lane := 0.0
## Current decision, for debugging and tests.
var state := ""
var _stuck_for := 0.0
## Seconds pushing on the throttle without getting anywhere (nose in a wall).
var _blocked_for := 0.0
var _reverse_left := 0.0
var _reverse_steer := 0.0
var _last_forward_speed := 0.0
## Steer held through a U-turn when spun round (0: not turning).
var _turn_side := 0.0
## Lap distance at the last real progress, and how long since.
var _progress_at := 0.0
var _no_progress_for := 0.0
var _traffic: Traffic
## Middle of the packed groove, metres from the centreline.
var _groove := 0.0
## What this car's tires do for it on this track (0: not worked out yet).
var _tire_gain := 0.0
var _throttle_limit := 1.0
var _brake_limit := 1.0
## Seconds left of shoving through instead of following.
var _barging_left := 0.0

@onready var _car: DHVehicle = get_parent()


## Bots think every other physics tick, half of them on each: the car keeps
## the last inputs in between. Returns the time since the last thought, or 0
## when it's not this bot's turn.
func _time_to_think(delta: float) -> float:
	if _think_turn < 0:
		_think_turn = hash(_car.name) % 2  # by name, so a seeded round replays
	_since_thought += delta
	_think_turn = 1 - _think_turn
	if _think_turn == 1:
		return 0.0
	var step := _since_thought
	_since_thought = 0.0
	return step


## Call first every tick. False when there's nothing to drive: wrecked, or
## stuck and waiting to be put back on the track.
func _fit_to_drive(delta: float) -> bool:
	if not _car.is_alive():
		state = "dead"
		_car.set_driver_input(0.0, 0.0, 0.0, false)
		return false
	var moving := _car.linear_velocity.length() > 0.7 or _car.get_ground_relative_speed() > 0.7
	_stuck_for = 0.0 if moving or _is_parked() else _stuck_for + delta
	if _stuck_for >= stuck_seconds or _going_nowhere(delta):
		_stuck_for = 0.0
		_no_progress_for = 0.0
		_progress_at = -1.0  # measure afresh from wherever we respawn
		_turn_side = 0.0
		_reverse_left = 0.0
		stuck.emit()
		return false
	if _traffic == null and track != null:
		_traffic = Traffic.new(_car, track, _trailer())
		_groove = (track.groove().x - 0.5) * track.track_width
	_barging_left = maxf(_barging_left - delta, 0.0)
	return true


## The trailer to keep an eye on, if there is one.
func _trailer() -> Trailer:
	return null


## Standing still on purpose.
func _is_parked() -> bool:
	return false


## Not getting anywhere is fine just now.
func _may_dawdle() -> bool:
	return false


## Steers for `target` at `desired` m/s, minding the traffic and the grip.
func _drive_to(target: Vector3, desired: float) -> void:
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	steer = clampf(steer + _spin_damping(target), -1.0, 1.0)
	if _traffic != null and _barging_left <= 0.0:
		desired = _traffic.limit_speed(desired)
		steer = _traffic.guard_steer(steer)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	var throttle := minf(pedals[0], DrivingUtil.heading_throttle_cap(_car, target))
	# Feather both pedals like a driver who can feel the tyres let go.
	var delta := get_physics_process_delta_time()
	_throttle_limit = DrivingUtil.ease_throttle(_car, _throttle_limit, delta)
	_brake_limit = DrivingUtil.ease_brake(_car, _brake_limit, delta)
	_car.set_driver_input(minf(throttle, _throttle_limit), minf(pedals[1], _brake_limit), steer, false)


## Steering against swinging round faster than the way to `target` asks for.
## Without it a bot that leaves a turn sideways corrects late, swings the
## other way and fishtails down the straight.
func _spin_damping(target: Vector3) -> float:
	var speed := _car.get_forward_speed()
	if speed < 6.0:
		return 0.0
	var local := _car.global_transform.affine_inverse() * target
	var wanted := 2.0 * local.x * speed / maxf(local.x * local.x + local.z * local.z, 1.0)
	var turning := -_car.angular_velocity.dot(_car.global_basis.y)
	return (wanted - turning) * SPIN_DAMPING


## Nose against a wall or a wreck: back out with the wheels turned the other
## way, like a driver would, before the slower respawn kicks in.
func _unstick(delta: float) -> bool:
	var wrong_way := _wrong_way()
	if _reverse_left > 0.0:
		_reverse_left -= delta
		state = "reverse"
		_car.set_driver_input(0.0, 1.0, -_reverse_steer, false)
		return true
	var input := _car.get_driver_input()
	var speed := _car.get_forward_speed()
	var gaining := (speed - _last_forward_speed) / delta > 0.5
	_last_forward_speed = speed
	# Pushing without picking up speed. A car still rolling back out of a
	# reverse is speeding up, not blocked: counting it would loop forever.
	if input[0] <= 0.25 or speed >= 1.0:
		_blocked_for = 0.0
	else:
		# Counted down, not cleared: held against a wall, a car trembles enough
		# to seem to gain speed for a tick now and then.
		_blocked_for = maxf(_blocked_for + (-delta if gaining else delta), 0.0)
	if _blocked_for > 1.2:
		_blocked_for = 0.0
		# Turning round on a bank means backing uphill: a short go gains nothing.
		_reverse_left = 1.6 if absf(wrong_way) < 45.0 else 2.8
		_reverse_steer = signf(input[2]) if absf(input[2]) > 0.2 else 1.0
		return false
	if _turn_side == 0.0 and absf(wrong_way) > 110.0 and absf(speed) < 4.0:
		_turn_side = _u_turn_side()
	if _turn_side != 0.0:
		if absf(wrong_way) < 60.0:
			_turn_side = 0.0
		else:
			# Spun round. Chasing a point just up the track at full lock can
			# orbit it forever, so commit to one slow U-turn across the
			# width (backing off whatever wall stops it, above).
			state = "turn round"
			# Slowly: at speed the front tires slide wide and it won't fit.
			_car.set_driver_input(0.5 if speed < U_TURN_SPEED else 0.0, 0.0, _turn_side, false)
			return true
	return false


## Which way (steer sign) to U-turn so the circle sweeps over the wider part
## of the track rather than into the near wall.
func _u_turn_side() -> float:
	var here := track.lap_fraction(_car.global_position, _car) * track.lap_length()
	var across := track.transform_at(here).basis.x
	var lateral := (_car.global_position - track.point_at(here)).dot(across)
	var toward := _car.global_transform.basis.x.dot(across)  # steering right moves us this way
	# On a bank, turn up it: the car then backs downhill, where even one driven
	# wheel on dirt can move it.
	if absf(across.y) > U_TURN_BANK:
		return signf(across.y * toward) if toward != 0.0 else 1.0
	var side := -signf(lateral * toward)
	return side if side != 0.0 else 1.0


## Speed that leaves some grip in hand through the turns: less of it out on
## the loose dirt than in the packed groove.
func _corner_limit(here: float, lane: float) -> float:
	var lateral := track.where(_car).y
	var off_groove := maxf(absf(lateral - _groove), absf(lane - _groove))
	var grip := lerpf(0.5, 0.39, smoothstep(3.4, 6.7, off_groove))
	if _tire_gain == 0.0:
		_tire_gain = Tires.gain(_car.tires, track.paving, track.weather)
	return track.corner_speed_limit(here, lane, grip * _tire_gain, 3.4 * _tire_gain)


## Where to aim to run along `lane`: a second or so ahead, and past the lane
## when we've drifted off it, since the tyres slip wide in the turns.
func _lane_point(here: float, lane: float) -> Vector3:
	var off := track.where(_car).y - lane
	return track.point_at(here + maxf(12.0, _car.get_forward_speed()), lane - clampf(off * 0.6, -2.5, 2.5))


## Degrees from our nose round to the racing direction (positive: turn right).
func _wrong_way() -> float:
	if track == null:
		return 0.0
	var here := track.lap_fraction(_car.global_position, _car) * track.lap_length()
	var ahead := track.point_at(here + 3.0) - track.point_at(here)
	var local := _car.global_transform.basis.inverse() * ahead
	return rad_to_deg(atan2(local.x, -local.z))


## Moving (so not caught by the stuck timer) but not along the track: wedged
## against a wall, or shuffling back and forth.
func _going_nowhere(delta: float) -> bool:
	if track == null:
		return false
	var lap := track.lap_length()
	var here := track.lap_fraction(_car.global_position, _car) * lap
	var gained := fposmod(here - _progress_at + lap * 0.5, lap) - lap * 0.5
	# Only forward progress counts: reversing down the track is going nowhere.
	if _progress_at < 0.0 or gained > 8.0 or _may_dawdle():
		_progress_at = here
		_no_progress_for = 0.0
		return false
	_no_progress_for += delta
	return _no_progress_for >= no_progress_seconds
