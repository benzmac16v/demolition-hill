# SPDX-License-Identifier: GPL-3.0-or-later
# Draws everything in a round once at its start: what's behind the camera or
# too far off to be drawn yet, and, unseen, what only turns up later: the
# running gear under a hurt car, mud, sparks, glass, smoke and the arcade
# things.
# A graphics driver builds what it needs to draw something the first time it
# has to, which stops the game for up to a second; here that's part of the
# loading, not of the first crash.
class_name FirstLook
extends Node3D

## The first frames can come before the camera has settled on the car.
const FRAMES := 4
const EVERYWHERE := 16000.0
const AHEAD := 3.0
const TINY := 0.0005

var _round: Node
var _car: Car
## [node, property, what it was, what it is meanwhile]
var _changed: Array[Array] = []
var _gear: RunningGear
var _bay: EngineBay
## Every particle effect on the car, and how full each was.
var _bits := {}
var _frames := FRAMES


## `samples`: more to draw, as nodes; they're freed with this one.
static func begin(round_scene: Node, car: Car, samples: Array[Node3D] = []) -> FirstLook:
	var look := FirstLook.new()
	look.name = "FirstLook"
	look._round = round_scene
	look._car = car
	look.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for sample in samples:
		look.add_child(sample)
	round_scene.add_child(look)
	return look


func _ready() -> void:
	_follow_camera()
	for thing: GeometryInstance3D in _round.find_children("*", "GeometryInstance3D", true, false):
		_change(thing, &"extra_cull_margin", EVERYWHERE)
		for limit in [&"visibility_range_begin", &"visibility_range_end"]:
			if thing.get(limit) > 0.0:
				_change(thing, limit, 0.0)
	_gear = _car.get_node_or_null(^"Details/RunningGear") as RunningGear
	if _gear != null:
		_gear.visible = true  # inside the body, where it can't be seen
	_bay = _car.get_node_or_null(^"Details/EngineBay") as EngineBay
	if _bay != null:
		_bay.set_process(false)  # it would hide itself again
		_bay.visible = true
	for bits: GPUParticles3D in _car.find_children("*", "GPUParticles3D", true, false):
		_bits[bits] = bits.amount_ratio
	_draw_bits()


func _change(thing: GeometryInstance3D, property: StringName, value: float) -> void:
	_changed.append([thing, property, thing.get(property), value])
	thing.set(property, value)


func _process(_delta: float) -> void:
	_follow_camera()
	_frames -= 1
	if _frames < 0:
		_finish()
	else:
		_draw_bits()


## Drawn, with nothing in them.
func _draw_bits() -> void:
	for bits: GPUParticles3D in _bits:
		bits.amount_ratio = 0.0
		bits.emitting = true


func _follow_camera() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var view := camera.global_transform
		global_transform = Transform3D(view.basis.orthonormalized().scaled(Vector3.ONE * TINY), view.origin - view.basis.z * AHEAD)


func _finish() -> void:
	for change in _changed:
		# Unless it's gone, or somebody has set it since.
		if is_instance_valid(change[0]) and change[0].get(change[1]) == change[3]:
			change[0].set(change[1], change[2])
	if _gear != null:
		_gear.visible = RunningGear.exposed(_car)
	if _bay != null:
		_bay.set_process(true)
	for bits: GPUParticles3D in _bits:
		bits.emitting = false
		bits.amount_ratio = _bits[bits]
	queue_free()
