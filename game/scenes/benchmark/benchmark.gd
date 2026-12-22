# SPDX-License-Identifier: GPL-3.0-or-later
# Crash benchmark: spawns N real cars (full vehicle sim) in a ring with bot
# drivers that chase wandering targets, so they drive, slide and collide.
# Records frame time, whole-physics-frame time and vehicle-sim time per tick.
# Used for the 120 fps gate and CI regression checks.
#
# Usage (args after "--"):
#   godot --path game res://scenes/benchmark/benchmark.tscn -- \
#       --cars=16 --seconds=20 --out=/path/result.json
# Add --headless before --path to measure physics/CPU only (CI).
extends Node3D

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const BOT_DRIVER := preload("res://scripts/vehicle/bot_driver.gd")
const RING_RADIUS := 40.0
const WARMUP_SECONDS := 1.0

var _cars := 16
var _seconds := 20.0
var _out_path := ""
var _elapsed := 0.0
var _frame_ms: PackedFloat32Array = []
var _physics_ms: PackedFloat32Array = []
var _vehicle_ms: PackedFloat32Array = []


func _ready() -> void:
	_parse_args(OS.get_cmdline_user_args())
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_spawn_cars()


func _physics_process(_delta: float) -> void:
	var usec := DHVehicle.consume_sim_time_usec()
	if _elapsed >= WARMUP_SECONDS:
		_vehicle_ms.append(usec / 1000.0)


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
	for i in _cars:
		var angle := TAU * i / _cars
		var car: DHVehicle = SEDAN.instantiate()
		car.name = "Car%d" % i
		var pos := Vector3(cos(angle), 0.0, sin(angle)) * RING_RADIUS + Vector3.UP * 0.8
		car.transform = Transform3D.IDENTITY.looking_at(-pos * Vector3(1, 0, 1), Vector3.UP).translated(pos)
		car.can_sleep = false
		var bot := Node.new()
		bot.set_script(BOT_DRIVER)
		car.add_child(bot)
		add_child(car)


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
		# Whole physics frame (Jolt step + all physics callbacks), per rendered frame.
		"physics_frame_ms": _stats(_physics_ms),
		# Our C++ vehicle code only (all cars), per 120 Hz tick.
		"vehicle_sim_ms_per_tick": _stats(_vehicle_ms),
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
