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
	last_steer = Input.get_axis("steer_left", "steer_right")
	last_handbrake = Input.is_action_pressed("handbrake")
	_car.set_driver_input(last_throttle, last_brake, last_steer, last_handbrake)
	if not Settings.manual_gearbox:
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
