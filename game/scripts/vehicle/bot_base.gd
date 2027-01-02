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

## Seconds of not budging until it backs up a little and has another go.
const ROCK_AFTER := 1.6
const ROCK_FOR := 0.9

## Emitted when the bot is stuck (flipped, high-centred, wedged).
signal stuck

## Steering (share of full lock) per rad/s of unwanted turning.
const SPIN_DAMPING := 0.7
## Slip angle (radians) of the front tires at which they grip about best, by
## what the track is made of (RaceTrack.Paving), and on wet pavement.
const BEST_SLIP := [0.26, 0.14, 0.26]
const BEST_SLIP_WET := 0.11
## Sliding this far (radians between nose and travel) is losing it.
const LOSING_IT := 0.22
## Metres before a turn to be out wide, and after it to drift back.
const LINE_UP := 60.0
const RUN_OUT := 30.0
## Turning in starts this long before the bend does, and ends as long after.
const EARLY := 12.0
## Bends longer than this are taken nearly in the middle: swinging in and out
## of a long one loses more than it gains.
const LONG_BEND := 70.0
const LONG_BEND_SWING := 0.4
## Metres either way the line is evened out over.
const LINE_SMOOTH := 8
## Metres from the wall the middle of the car stays, on the line.
const EDGE_ROOM := 2.5
## How fast a driver gains confidence in a turn, and loses it, per second.
const TRUST_GAIN := 0.08
const TRUST_LOSS := 0.3
## The most one slide can cost, however long it takes to catch.
const SLIDE_COST := 0.2
const U_TURN_SPEED := 4.0  # m/s
const U_TURN_BANK := 0.05  # about 3 degrees

var _since_thought := 0.0
var _think_turn := -1
var track: RaceTrack
## Whose hands it's in (see take_on); null drives like anybody.
var mood: BotMood
## Share of the usual cornering speed it goes for.
var pace := 1.0
## The line round the track this bot likes, metres from the centreline.
var favourite_lane := 0.0
## Current decision, for debugging and tests.
var state := ""
var _stuck_for := 0.0
## Seconds left of backing out of a hole its own wheels dug.
var _rock_left := 0.0
var _rocked := false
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
## How hard this driver leans on the tires, against a guess for the track:
## learned from the car as it goes, so it fits the car, the tires, the weather
## and whatever has been bent since.
var trust := 1.0
var _turns := []  # [start m, length m, how far to swing out: + = to the right, for a left turn]
var _line := PackedFloat32Array()
var _best_slip := 0.0
var _slide_cost := 0.0
## Cornering (g) the driver last reckoned on.
var _grip_asked := 0.4
var _steer_limit := 1.0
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


## Drives like `who` from now on, the same way every time for the same seed.
func take_on(who: BotPersonality, seed_value: int) -> void:
	mood = BotMood.new(_car, who, seed_value)


## For the horn: whether this driver would be leaning on it just now.
func wants_horn() -> bool:
	return mood != null and mood.wants_horn()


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
		_rock_left = 0.0
		stuck.emit()
		return false
	if _traffic == null and track != null:
		_traffic = Traffic.new(_car, track, _trailer())
		_groove = (track.groove().x - 0.5) * track.track_width
		if mood != null:
			_traffic.room = mood.who.room
	if mood != null:
		mood.update(delta)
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
	_feel_for_grip()
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	steer = clampf(steer + _spin_damping(target), -1.0, 1.0)
	# More lock than the front tires can use only makes them plough. Into a
	# slide is another matter: that takes all there is.
	if steer * _car.get_wheel_slip(0).y > 0.0:
		steer = clampf(steer, -_steer_limit, _steer_limit)
	if _traffic != null and _barging_left <= 0.0:
		desired = _traffic.limit_speed(desired)
		steer = _traffic.guard_steer(steer)
	if mood != null:
		desired = mood.dares(desired)
		steer = mood.turns_wheel(steer)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	var throttle := minf(pedals[0], DrivingUtil.heading_throttle_cap(_car, target))
	# Feather both pedals like a driver who can feel the tyres let go.
	var delta := get_physics_process_delta_time()
	if _rocks_free(delta) or (mood != null and mood.acts_up()):
		return
	_throttle_limit = DrivingUtil.ease_throttle(_car, _throttle_limit, delta)
	_brake_limit = DrivingUtil.ease_brake(_car, _brake_limit, delta)
	_car.set_driver_input(minf(throttle, _throttle_limit), minf(pedals[1], _brake_limit), steer, false)


## Dug in on soft ground, more throttle only digs deeper: roll back out of the
## hole and take a run at its edge.
func _rocks_free(delta: float) -> bool:
	if _stuck_for == 0.0 and _rock_left <= 0.0:
		_rocked = false
	elif _stuck_for > ROCK_AFTER and not _rocked and track != null and track.ruts != null:
		_rocked = true
		_rock_left = ROCK_FOR
	if _rock_left <= 0.0:
		return false
	_rock_left -= delta
	_car.set_driver_input(0.0, 0.7, 0.0, false)
	return true


## Feels for the limit in the turns: a little faster while the tires hold,
## much slower once they slide.
func _feel_for_grip() -> void:
	var speed := _car.get_forward_speed()
	if speed < 7.0:
		_steer_limit = 1.0
		return
	if _best_slip == 0.0:
		var wet := track != null and track.paving == RaceTrack.Paving.PAVED and track.weather == Conditions.Weather.RAIN
		_best_slip = BEST_SLIP_WET if wet else BEST_SLIP[track.paving if track != null else 0]
	var delta := get_physics_process_delta_time() * 2.0  # they think every other tick
	var slip := maxf(absf(_car.get_wheel_slip(0).y), absf(_car.get_wheel_slip(1).y))
	var ploughing := slip > _best_slip * 1.15
	var loose := mood.who.slide if mood != null else 1.0
	_steer_limit = clampf(absf(_car.get_driver_input()[2]) - 2.5 * delta if ploughing else _steer_limit + 2.0 * delta, 0.12, 1.0)
	var sideways := absf(atan2(_car.linear_velocity.dot(_car.global_basis.x), speed))
	# Steering for the inside and still running out of good track.
	var wide := track != null and slip > _best_slip * 0.6 and _good_track_left(-signf(_car.get_driver_input()[2])) < 0.0
	if slip > _best_slip * 1.25 * loose or sideways > LOSING_IT * loose or wide:
		var loss := minf(TRUST_LOSS * delta, SLIDE_COST - _slide_cost)
		_slide_cost += loss
		trust -= loss
	elif slip < _best_slip * 0.85 and not wide:
		_slide_cost = maxf(_slide_cost - TRUST_LOSS * delta, 0.0)
		# Only a turn taken about as fast as it dares says there's more to have.
		if absf(_car.angular_velocity.y) * speed > _grip_asked * 9.81 * 0.55:
			trust += TRUST_GAIN * delta
	trust = clampf(trust, 0.55, 1.6)


## Metres to the edge of the grippy part on our right (1) or left (-1): the
## loose dirt past the groove, or the wall.
func _good_track_left(side: float) -> float:
	var edge := track.track_width * 0.5 - 3.5
	if track.paving != RaceTrack.Paving.PAVED:
		edge = minf(edge, track.groove().y * track.track_width * 0.5 + _groove * side + 1.5)
	return edge - track.where(_car).y * side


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
## the loose dirt than in the packed groove. `curve`: the lane that bends as
## much as the line we're on, if that isn't `lane`.
func _corner_limit(here: float, lane: float, curve := NAN) -> float:
	var lateral := track.where(_car).y
	var off_groove := maxf(absf(lateral - _groove), absf(lane - _groove))
	var grip := lerpf(0.5, 0.39, smoothstep(3.4, 6.7, off_groove))
	if _tire_gain == 0.0:
		_tire_gain = Tires.gain(_car.tires, track.paving, track.weather)
	_grip_asked = grip * _tire_gain * trust
	var braking := 3.8 * _tire_gain * minf(trust, 1.15) * (mood.who.braking if mood != null else 1.0)
	return track.corner_speed_limit(here, lane if is_nan(curve) else curve, _grip_asked, braking) * pace


## The fast way round, metres from the centreline: on dirt within the packed
## groove, on pavement most of the width. Everyone takes it a little their own
## way (favourite_lane).
func racing_line(here: float) -> float:
	if _line.is_empty():
		_draw_line()
	if _turns.is_empty():
		return favourite_lane
	var middle := _groove_middle()
	var at := fposmod(here, track.lap_length())
	var metre := int(at)
	var line := lerpf(_line[metre % _line.size()], _line[(metre + 1) % _line.size()], at - metre)
	var most := track.track_width * 0.5 - EDGE_ROOM
	if mood != null:
		line *= mood.who.line
		middle += mood.strays()
	return clampf(middle + line * _swing() + (favourite_lane - middle) * 0.3, -most, most)


## Works the line out, metre by metre: how far out (1: all of the swing to the
## right, -1: to the left) to be there.
func _draw_line() -> void:
	for stretch: Array in track.stretches():
		if stretch[2] != 0.0:
			_turns.append([stretch[0] - EARLY, stretch[1] + 2.0 * EARLY, signf(stretch[2]) * (LONG_BEND_SWING if stretch[1] > LONG_BEND else 1.0)])
	var raw := PackedFloat32Array()
	for metre in ceili(track.lap_length()):
		raw.append(_wanted_line(float(metre)))
	# Turns close together ask for opposite sides: go from one to the other.
	for again in 2:
		raw = _smoothed(raw)
	_line = raw


func _smoothed(line: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var count := line.size()
	for metre in count:
		var sum := 0.0
		for near in range(-LINE_SMOOTH, LINE_SMOOTH + 1):
			sum += line[posmod(metre + near, count)]
		out.append(sum / (2.0 * LINE_SMOOTH + 1.0))
	return out


func _wanted_line(here: float) -> float:
	var lap := track.lap_length()
	var line := 0.0
	var weight := 0.0
	for turn: Array in _turns:
		var into := fposmod(here - turn[0] + LINE_UP, lap) - LINE_UP
		if into < 0.0:
			# Out wide in good time for the turn.
			var near := 1.0 + into / LINE_UP
			line += turn[2] * near * near
			weight += near * near
		elif into < turn[1]:
			var part: float = into / turn[1]
			return turn[2] * (1.0 - 2.0 * sin(PI * part))
		elif into < turn[1] + RUN_OUT:
			var left: float = 1.0 - (into - turn[1]) / RUN_OUT
			line += turn[2] * left * left
			weight += left * left
	return line / maxf(weight, 1.0)


## In the mood for it, and somebody's in reach: goes and runs into them.
func _picks_a_fight() -> bool:
	var prey := mood.quarry(_traffic) if mood != null and track != null else null
	if prey == null:
		return false
	state = "lean on"
	_barging_left = 0.1  # no minding the traffic
	var here := track.where(_car).x
	# The back corner nearest to us, where they'll be in a moment.
	var side := signf(_car.to_local(prey.global_position).x)
	var aim := prey.global_position + prey.linear_velocity * 0.35 + prey.global_basis.z * 1.2 - _car.global_basis.x * side * 0.4
	_drive_to(aim, minf(prey.linear_velocity.length() + 6.0, _corner_limit(here, track.where(_car).y) * 1.08))
	return true


func _groove_middle() -> float:
	return 0.0 if track.paving == RaceTrack.Paving.PAVED else _groove


## Metres to either side of the middle the line may use.
func _swing() -> float:
	var room := track.track_width * 0.5 - 3.4
	if track.paving == RaceTrack.Paving.PAVED:
		return room
	return minf(room - absf(_groove), track.groove().y * track.track_width * 0.45)


## The lane whose curve our way through the next bend is as fast as: cutting
## in to the inside doesn't make it any tighter.
func _open_line(here: float, lane: float) -> float:
	var lap := track.lap_length()
	for turn: Array in _turns:
		var into := fposmod(here - turn[0] + LINE_UP, lap) - LINE_UP
		if into < turn[1] and absf(lane - racing_line(here + _car.get_forward_speed() * 0.7)) < 1.6:
			return _groove_middle()
	return lane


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
