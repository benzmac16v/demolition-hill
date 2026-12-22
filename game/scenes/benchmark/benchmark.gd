# SPDX-License-Identifier: GPL-3.0-or-later
# Crash benchmark: spawns N car-sized rigid bodies in a ring, launches them at
# the center, and records frame/physics timings. Used for the 120 fps gate and
# CI regression checks. Car stand-ins get replaced by real vehicles in M1.
#
# Usage (args after "--"):
#   godot --path game res://scenes/benchmark/benchmark.tscn -- \
#       --cars=16 --seconds=20 --out=/path/result.json
# Add --headless before --path to measure physics/CPU only (CI).
extends Node3D

const CAR_SIZE := Vector3(2.0, 1.4, 5.2)  # width, height, length in metres
const CAR_MASS := 1800.0  # kg, a full-size 70s sedan
const RING_RADIUS := 40.0
const LAUNCH_SPEED := 18.0  # m/s, about 40 mph
const WARMUP_SECONDS := 1.0

var _cars := 16
var _seconds := 20.0
var _out_path := ""
var _elapsed := 0.0
var _frame_ms: PackedFloat32Array = []
var _physics_ms: PackedFloat32Array = []


func _ready() -> void:
	_parse_args(OS.get_cmdline_user_args())
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_spawn_cars()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < WARMUP_SECONDS:
		return
	_frame_ms.append(delta * 1000.0)
	_physics_ms.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	if _elapsed >= WARMUP_SECONDS + _seconds:
		_finish()


func _parse_args(args: PackedStringArray) -> void:
	for arg in args:
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2:
			continue
		match parts[0]:
			"cars":
				_cars = _parse_bounded_int(parts[1], 1, 64, _cars)
			"seconds":
				_seconds = float(_parse_bounded_int(parts[1], 1, 600, int(_seconds)))
			"out":
				_out_path = parts[1]


static func _parse_bounded_int(text: String, lo: int, hi: int, fallback: int) -> int:
	if not text.is_valid_int():
		push_error("benchmark: '%s' is not an integer, using %d" % [text, fallback])
		return fallback
	var value := text.to_int()
	if value < lo or value > hi:
		push_error("benchmark: %d is outside %d..%d, using %d" % [value, lo, hi, fallback])
		return fallback
	return value


func _spawn_cars() -> void:
	var shape := BoxShape3D.new()
	shape.size = CAR_SIZE
	var mesh := BoxMesh.new()
	mesh.size = CAR_SIZE
	for i in _cars:
		var angle := TAU * i / _cars
		var body := RigidBody3D.new()
		body.mass = CAR_MASS
		body.can_sleep = false
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		body.add_child(visual)
		var pos := Vector3(cos(angle), 0.0, sin(angle)) * RING_RADIUS + Vector3.UP * CAR_SIZE.y
		body.position = pos
		add_child(body)
		body.look_at(Vector3(0.0, pos.y, 0.0))
		# Slight offset so they don't all meet at a single point.
		var aim := (Vector3(0.0, pos.y, 0.0) - pos).normalized().rotated(Vector3.UP, 0.08)
		body.linear_velocity = aim * LAUNCH_SPEED


func _finish() -> void:
	set_process(false)
	var result := {
		"godot": Engine.get_version_info().string,
		"renderer": RenderingServer.get_video_adapter_name(),
		"headless": DisplayServer.get_name() == "headless",
		"cars": _cars,
		"seconds": _seconds,
		"frames": _frame_ms.size(),
		"frame_ms": _stats(_frame_ms),
		"physics_ms": _stats(_physics_ms),
	}
	var json := JSON.stringify(result, "  ")
	print(json)
	if not _out_path.is_empty():
		var file := FileAccess.open(_out_path, FileAccess.WRITE)
		if file == null:
			push_error("benchmark: cannot write %s" % _out_path)
		else:
			file.store_string(json)
	get_tree().quit()


static func _stats(samples: PackedFloat32Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for s in sorted:
		total += s
	return {
		"avg": total / sorted.size(),
		"p50": sorted[sorted.size() / 2],
		"p99": sorted[mini(sorted.size() - 1, int(sorted.size() * 0.99))],
		"max": sorted[-1],
	}
