# SPDX-License-Identifier: GPL-3.0-or-later
# Feeds local player input into the parent DHVehicle every physics tick.
extends Node

signal reset_requested

## How fast the throttle can open, per second. Keyboard input is all-or-nothing,
## so this stops it from instantly lighting up the tires; analog triggers are
## rarely faster than this anyway. Closing is instant.
@export var throttle_rise_rate := 3.0

var _throttle := 0.0
## Last input applied (read by RoundNet to send to the host).
var last_throttle := 0.0
var last_brake := 0.0
var last_steer := 0.0
var last_handbrake := false
## Manual gearbox: the gear picked, -1 (reverse) to 3.
var gear := 1

var _autopilot := "--autopilot" in OS.get_cmdline_user_args()
var _time := 0.0

@onready var _car: DHVehicle = get_parent()


func _ready() -> void:
	_car.impacted.connect(_feel)


## A crash in the player's hands.
func _feel(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	var hard := clampf(impulse / 14000.0, 0.0, 1.0) * Settings.vibration
	if InputSetup.using_pad and hard > 0.03:
		for pad in Input.get_connected_joypads():
			Input.start_joy_vibration(pad, hard * 0.6, hard, 0.15 + 0.3 * hard)


## The stick's middle can be made finer. Keys are all or nothing either way.
static func eased(steer: float, curve: float) -> float:
	return signf(steer) * pow(absf(steer), curve)


func _physics_process(delta: float) -> void:
	if not _car.is_alive():
		_car.set_driver_input(0.0, 0.0, 0.0, false)  # wrecked: coast to a stop
		return
	_time += delta
	if _autopilot:
		# Test driver for headless network runs: gentle throttle, slow weave.
		last_throttle = 0.45
		last_brake = 0.0
		last_steer = sin(_time * 0.7) * 0.15
		last_handbrake = false
		_car.set_driver_input(last_throttle, last_brake, last_steer, false)
		return
	var target := Input.get_action_strength("throttle")
	_throttle = minf(target, _throttle + throttle_rise_rate * delta)
	last_throttle = _throttle
	last_brake = Input.get_action_strength("brake")
	last_steer = eased(Input.get_axis("steer_left", "steer_right"), Settings.steering_curve)
	last_handbrake = Input.is_action_pressed("handbrake")
	_car.set_driver_input(last_throttle, last_brake, last_steer, last_handbrake)
	_car.set_driving_help(Settings.driving_help)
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


## One gear up or down. A shift that would over-rev the engine, or that swaps
## forward and reverse at speed, does nothing.
func _shift(step: int) -> void:
	if _car.can_engage(gear + step):
		gear += step


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_car") and _car.is_alive():
		gear = 1
		reset_requested.emit()
