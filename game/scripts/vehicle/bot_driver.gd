# SPDX-License-Identifier: GPL-3.0-or-later
# Placeholder bot for benchmarks: chases a target point that wanders around
# the arena, so cars drive, slide and collide. Real derby AI comes later.
extends Node

@export var throttle := 0.75
@export var arena_radius := 30.0

var _target := Vector3.ZERO
var _retarget_in := 0.0
var _rng := RandomNumberGenerator.new()

@onready var _car: DHVehicle = get_parent()


func _ready() -> void:
	_rng.seed = hash(get_parent().name)


func _physics_process(delta: float) -> void:
	_retarget_in -= delta
	if _retarget_in <= 0.0:
		var angle := _rng.randf() * TAU
		_target = Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(0.0, arena_radius)
		_retarget_in = _rng.randf_range(2.0, 5.0)
	var to_target := _car.global_transform.affine_inverse() * _target
	# Local space: forward is -Z, right is +X.
	var steer := clampf(atan2(to_target.x, -to_target.z) * 1.5, -1.0, 1.0)
	_car.set_driver_input(throttle, 0.0, steer, false)
