# SPDX-License-Identifier: GPL-3.0-or-later
# Host side: drives a remote player's car from the inputs that player sends.
# Inputs are validated by RoundNet before they get here. If the player goes
# quiet (lag spike, disconnect) the throttle is released after a moment so a
# dropped connection doesn't leave a car flooring it around the track.
extends Node

signal reset_requested
## Arcade races: the player uses what they carry, over the shoulder or not.
signal item_used(back: bool)

const STALE_SECONDS := 0.5

var peer := 0
## Highest input sequence applied, echoed back in snapshots for prediction.
var last_seq := -1
## The player's count of items used so far, 0-3 and round again.
var _uses := 0

var _throttle := 0.0
var _brake := 0.0
var _steer := 0.0
var _handbrake := false
var _gear := DHVehicle.GEAR_AUTOMATIC
var _help := true
var _horn := false
var _rear := 0.0
var _auto_rear := true
var _since_input := 0.0

@onready var _car: DHVehicle = get_parent()


## Called by RoundNet with already-validated values. Old or duplicate
## sequences (out-of-order packets) are ignored; sequence numbers wrap at 65536.
func receive(seq: int, throttle: float, brake: float, steer: float, handbrake: bool, reset: bool, gear := DHVehicle.GEAR_AUTOMATIC, help := true, uses := 0, back := false, horn := false, rear := 0.0, auto_rear := true) -> void:
	if last_seq >= 0 and not is_newer(seq, last_seq):
		return
	last_seq = seq
	_throttle = throttle
	_brake = brake
	_steer = steer
	_handbrake = handbrake
	_gear = gear
	_help = help
	_horn = horn
	_rear = rear
	_auto_rear = auto_rear
	_since_input = 0.0
	if reset:
		reset_requested.emit()
	if uses != _uses:
		_uses = uses
		item_used.emit(back)


func _physics_process(delta: float) -> void:
	_since_input += delta
	_car.set(&"horn", _horn and _since_input <= STALE_SECONDS)
	if not _car.is_alive() or _since_input > STALE_SECONDS:
		_car.set_driver_input(0.0, 0.0, 0.0, false)
		return
	_car.set_driver_input(_throttle, _brake, _steer, _handbrake)
	_car.set_gear_request(_gear)
	_car.set_driving_help(_help)
	_car.set_rear_steer(_rear, _auto_rear)


## True if sequence `seq` comes after `than` (16-bit, wrapping).
static func is_newer(seq: int, than: int) -> bool:
	var diff := (seq - than) & 0xFFFF
	return diff != 0 and diff < 0x8000
