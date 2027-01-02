# SPDX-License-Identifier: GPL-3.0-or-later
# Bot for monster truck freestyle. It picks a lane of the StuntCourse that
# starts at its end of the arena, drives to the start, turns round with both
# axles, and goes for it.
extends "res://scripts/vehicle/bot_base.gd"

const LINE_UP_SPEED := 6.0
const TURN_SPEED := 3.5
## Metres from the start of a run that will do, and how nearly it must point
## along it, radians.
const THERE := 5.0
const AIMED := 0.45
## Off the line by more than this at the course's edge, it backs up
## for another go.
const OFF_LINE := 1.6
const LOOK_AHEAD := 9.0
## How far from the middle runs begin and end, and how far out it's safe to
## pass beside the course.
const END := 27.0
const DONE := 22.0
const BESIDE := 18.0
const COURSE := 19.0
## The middle of the truck stays inside this, arena space.
const ROOM := Vector3(20.0, 0.0, 31.0)
const PATIENCE := 1.3
const BACK_OFF := 1.6
## A run takes no longer than this, line-up included, or it's given up.
const LONGEST := 16.0

## 0..1: how fast it takes the ramps.
var aggression := 0.5
var rng := RandomNumberGenerator.new()
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _speed := 0.0
var _running := false
var _picked := false
var _since_pick := 0.0
var _not_moving := 0.0
var _backing := 0.0


func _physics_process(tick: float) -> void:
	var delta := _time_to_think(tick)
	if delta <= 0.0 or track == null or not _fit_to_drive(delta):
		return
	_since_pick += delta
	if not _picked or _since_pick > LONGEST:
		_pick()
	if _backing > 0.0:
		_backing -= delta
		state = "back off"
		_car.set_driver_input(0.0, 0.8, 0.0 if absf(_here().z) > COURSE - 2.0 else 0.5, false)
		return
	if _running:
		_run()
	else:
		_line_up()
	_not_moving = _not_moving + delta if _car.linear_velocity.length() < 0.8 else 0.0
	if _not_moving > PATIENCE:
		_not_moving = 0.0
		_backing = BACK_OFF
		_picked = false


func _here() -> Vector3:
	return track.to_local(_car.global_position)


## The next run: one that begins at the end of the arena where it is now, so
## that each run ends where others begin.
func _pick() -> void:
	_picked = true
	_running = false
	_since_pick = 0.0
	var here := _here()
	var end := 1.0 if here.z > 0.0 else -1.0
	var lane := 0 if end > 0.0 else 1
	if rng.randf() < 0.6:
		_from = StuntCourse.lane_start(lane)
		_speed = lerpf(7.0, 13.0, rng.randf() * 0.5 + aggression * 0.5)
	else:
		_from = Vector3.ZERO  # the row on the flat
		_speed = lerpf(5.0, 8.0, aggression)
	_to = Vector3(_from.x, 0.0, -DONE * end)
	_from.z = END * end


func _line_up() -> void:
	var here := _here()
	var way := (_to - _from).normalized()
	var nose := track.global_basis.inverse() * -_car.global_basis.z
	var off := Vector2(nose.x, nose.z).angle_to(Vector2(way.x, way.z))
	var away := Vector2(here.x - _from.x, here.z - _from.z).length()
	if away < THERE and absf(off) < AIMED:
		_running = true
		return
	if away < THERE:
		state = "turn"
		_drive(TURN_SPEED, signf(off))
		return
	state = "line up"
	var next := _from
	if absf(here.z) < COURSE:  # not up the side of a ramp
		next = Vector3(BESIDE if here.x > 0.0 else -BESIDE, 0.0, signf(_from.z) * (COURSE + 4.0))
	var target := track.to_global(next)
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var behind := _car.to_local(target).z > 0.0
	_drive(TURN_SPEED if behind else clampf(away * 0.9, TURN_SPEED, LINE_UP_SPEED), steer)


func _run() -> void:
	state = "run"
	var here := _here()
	var way := (_to - _from).normalized()
	var along := (here - _from).dot(way)
	var length := (_to - _from).length()
	if along > length or absf(here.x) > ROOM.x + 3.0 or absf(here.z) > ROOM.z + 3.0:
		_picked = false
		return
	if absf(along - (END - COURSE)) < 0.5 and absf(here.x - _from.x) > OFF_LINE:
		_running = false
		_backing = BACK_OFF * 1.6
		return
	var aim := _from + way * (along + LOOK_AHEAD)
	# Off the throttle once it's over, with the wall coming up.
	var left := length - along
	_drive(_speed if left > 12.0 else minf(_speed, 4.0), DrivingUtil.steer_toward(_car, track.to_global(aim), steer_gain))


func _drive(speed: float, steer: float) -> void:
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), speed)
	_car.set_rear_steer(0.0, true)
	_car.set_driver_input(pedals[0], pedals[1], steer, false)


func _may_dawdle() -> bool:
	return true
