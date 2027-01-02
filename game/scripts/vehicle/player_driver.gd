# SPDX-License-Identifier: GPL-3.0-or-later
# Feeds local player input into the parent DHVehicle every physics tick.
extends Node

signal reset_requested

## How fast the throttle opens and closes, per second. A key is all or
## nothing, so this is the foot a keyboard hasn't got: it stops a press from
## instantly lighting up the tires, and lets taps hold the pedal part-way, as a
## slide on the throttle needs. Closing fully takes a sixth of a second, about
## what lifting a foot does; triggers are rarely faster than either.
const THROTTLE_RISE := 3.0
const THROTTLE_FALL := 6.0
@export var throttle_rise_rate := THROTTLE_RISE
@export var throttle_fall_rate := THROTTLE_FALL

const TILT_EVENING := 25.0

var _throttle := 0.0
## Last input applied (read by RoundNet to send to the host).
var last_throttle := 0.0
var last_brake := 0.0
var last_steer := 0.0
var last_handbrake := false
## Manual gearbox: the gear picked, -1 (reverse) to the top one.
var gear := 1

var _autopilot := "--autopilot" in OS.get_cmdline_user_args()
var _time := 0.0
var _pad := PadFeel.new()
var _tilt := 0.0

@onready var _car: DHVehicle = get_parent()


func _ready() -> void:
	_car.impacted.connect(_feel)


func _exit_tree() -> void:
	_pad.stop()


## Not only while driving: the engine is running on the grid as well.
func _process(delta: float) -> void:
	_pad.update(_car.get_engine_rpm() if _car.is_alive() else 0.0, last_throttle, delta, _car.get_redline_rpm())
	_car.set(&"horn", Input.is_action_pressed("horn"))


## The tires and the ground, through the gamepad. The front ones tell most: the
## steering goes light in a real car's hands as they let go.
func _feel_road(delta: float) -> void:
	var slide := 0.0
	var squashed := 0.0
	if absf(_car.get_ground_relative_speed()) > 2.0:
		for wheel in 4:
			slide = maxf(slide, _car.get_wheel_slide(wheel) * (1.0 if wheel < 2 else 0.7))
			squashed = maxf(squashed, _car.get_wheel_bump(wheel))
	_pad.feel_road(slide, squashed, delta)


## The stick, plus the tilt of the gamepad if that's switched on.
func _steering(delta: float) -> float:
	var stick := eased(Input.get_axis("steer_left", "steer_right"), Settings.steering_curve)
	if InputSetup.tilts_stick and InputSetup.using_pad:
		_tilt = lerpf(_tilt, stick, 1.0 - exp(-TILT_EVENING * delta))
		return _tilt
	if not Settings.gyro_steering or not InputSetup.using_pad:
		_tilt = 0.0
		return stick
	# Evened out a little, or shaking hands and crashes get into the steering.
	_tilt = lerpf(_tilt, PadFeel.tilt(PadFeel.gravity()), 1.0 - exp(-TILT_EVENING * delta))
	return clampf(stick + PadFeel.tilt_steer(_tilt, Settings.gyro_degrees), -1.0, 1.0)


## A crash in the player's hands.
func _feel(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	var hard := clampf(impulse / 14000.0, 0.0, 1.0)
	if hard > 0.03:
		_pad.hit(hard)


## Where a pedal has got to on its way to `target`.
static func pedal(now: float, target: float, rise: float, fall: float, delta: float) -> float:
	return minf(target, now + rise * delta) if target >= now else maxf(target, now - fall * delta)


## The stick's middle can be made finer. Keys are all or nothing either way.
static func eased(steer: float, curve: float) -> float:
	return signf(steer) * pow(absf(steer), curve)


func _physics_process(delta: float) -> void:
	if not _car.is_alive():
		_car.set_driver_input(0.0, 0.0, 0.0, false)  # wrecked: coast to a stop
		return
	_time += delta
	_feel_road(delta)
	if _autopilot:
		# Test driver for headless network runs: gentle throttle, slow weave.
		last_throttle = 0.45
		last_brake = 0.0
		last_steer = sin(_time * 0.7) * 0.15
		last_handbrake = false
		_car.set_driver_input(last_throttle, last_brake, last_steer, false)
		_car.set_rear_steer(0.0, true)
		return
	var target := Input.get_action_strength("throttle")
	_throttle = pedal(_throttle, target, throttle_rise_rate, throttle_fall_rate, delta)
	last_throttle = _throttle
	last_brake = Input.get_action_strength("brake")
	last_steer = _steering(delta)
	last_handbrake = Input.is_action_pressed("handbrake")
	_car.set_driver_input(last_throttle, last_brake, last_steer, last_handbrake)
	_car.set_driving_help(Settings.driving_help)
	_steer_rear()
	if Input.is_action_just_pressed("gearbox"):
		Settings.manual_gearbox = not Settings.manual_gearbox
		if DisplayServer.get_name() != "headless":
			Settings.save()
	if not Settings.manual_gearbox:
		gear = _car.get_gear() if _car.get_gear() != 0 else 1  # carry on in this one
		_car.set_gear_request(DHVehicle.GEAR_AUTOMATIC)
		return
	if Input.is_action_just_pressed("shift_up"):
		_shift(1)
	if Input.is_action_just_pressed("shift_down"):
		_shift(-1)
	_car.set_gear_request(gear)


## A monster truck's back wheels have a lever of their own. Left alone they
## follow the front ones round by themselves, unless that's switched off.
func _steer_rear() -> void:
	if _car.rear_steer_deg <= 0.0:
		return
	if Input.is_action_just_pressed("rear_auto"):
		Settings.auto_rear_steer = not Settings.auto_rear_steer
		if DisplayServer.get_name() != "headless":
			Settings.save()
	_car.set_rear_steer(Input.get_axis("rear_left", "rear_right"), Settings.auto_rear_steer)


## One gear up or down. A shift that would over-rev the engine, or that swaps
## forward and reverse at speed, does nothing.
func _shift(step: int) -> void:
	if _car.can_engage(gear + step):
		gear += step


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_car") and _car.is_alive():
		gear = 1
		reset_requested.emit()
