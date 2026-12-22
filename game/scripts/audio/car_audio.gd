# SPDX-License-Identifier: GPL-3.0-or-later
# Engine, tyre and crash sounds for one vehicle. Works for simulated cars
# and for network clients' kinematic copies (rpm is estimated from speed
# when the vehicle isn't simulating).
class_name CarAudio
extends Node3D

## Pitch multiplier for this vehicle (the truck sounds deeper).
@export var pitch := 1.0
## Volume trim in dB.
@export var volume_db := 0.0

var _vehicle: DHVehicle
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _crash: AudioStreamPlayer3D
var _crash_index := 0


func _ready() -> void:
	_vehicle = get_parent() as DHVehicle
	_engine = _player(SoundBank.engine(), volume_db - 4.0)
	_engine.play()
	_skid = _player(SoundBank.skid(), -80.0)
	_skid.play()
	_crash = _player(SoundBank.crash(0), volume_db)
	_vehicle.impacted.connect(_on_impacted)


func _process(delta: float) -> void:
	if not _vehicle.is_alive():
		_engine.volume_db = move_toward(_engine.volume_db, -80.0, 60.0 * delta)
	else:
		var rpm := _vehicle.get_engine_rpm()
		if _vehicle.freeze:
			rpm = 900.0 + absf(_vehicle.get_forward_speed()) * 140.0
		var throttle: float = _vehicle.get_driver_input()[0] if not _vehicle.freeze else 0.5
		_engine.pitch_scale = clampf(rpm / SoundBank.ENGINE_BASE_RPM * pitch, 0.4, 4.0)
		_engine.volume_db = volume_db - 10.0 + 8.0 * throttle
	var slip := 0.0
	for i in 4:
		var s := _vehicle.get_wheel_slip(i)
		slip = maxf(slip, maxf(absf(s.x) * 0.6, absf(s.y) * 1.5))
	var target := linear_to_db(clampf((slip - 0.2) * 1.5, 0.0, 1.0)) + volume_db - 6.0
	_skid.volume_db = move_toward(_skid.volume_db, maxf(target, -80.0), 90.0 * delta)
	_skid.pitch_scale = clampf(0.8 + absf(_vehicle.get_forward_speed()) * 0.02, 0.8, 1.3)


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	_crash_index += 1
	_crash.stream = SoundBank.crash(_crash_index)
	_crash.volume_db = volume_db + linear_to_db(clampf(impulse / 15000.0, 0.15, 1.0)) + 4.0
	_crash.pitch_scale = randf_range(0.85, 1.15)
	_crash.play()


func _player(stream: AudioStream, db: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.volume_db = db
	player.unit_size = 8.0
	player.max_distance = 120.0
	player.attenuation_filter_cutoff_hz = 6000.0
	add_child(player)
	return player
