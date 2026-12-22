# SPDX-License-Identifier: GPL-3.0-or-later
# Feeds local player input into the parent DHVehicle every physics tick.
extends Node

signal reset_requested

## How fast the throttle can open, per second. Keyboard input is all-or-nothing,
## so this stops it from instantly lighting up the tires; analog triggers are
## rarely faster than this anyway. Closing is instant.
@export var throttle_rise_rate := 3.0

var _throttle := 0.0

@onready var _car: DHVehicle = get_parent()


func _physics_process(delta: float) -> void:
	var target := Input.get_action_strength("throttle")
	_throttle = minf(target, _throttle + throttle_rise_rate * delta)
	_car.set_driver_input(
		_throttle,
		Input.get_action_strength("brake"),
		Input.get_axis("steer_left", "steer_right"),
		Input.is_action_pressed("handbrake"),
	)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_car"):
		reset_requested.emit()
