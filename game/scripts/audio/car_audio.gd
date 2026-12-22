# SPDX-License-Identifier: GPL-3.0-or-later
# Engine, tyre and crash sounds for one vehicle. The engine is synthesized
# live (DHEngineSound): exhaust pulses at the firing times of the car's
# engine, through its own pipe and muffler, so every car sounds different
# and the exhaust note stays put as the revs climb. Works for simulated cars
# and for network clients' kinematic copies (rpm is estimated from speed
# when the vehicle isn't simulating).
class_name CarAudio
extends Node3D

## Volume trim in dB.
@export var volume_db := 0.0

## Engine sound; set before _ready to choose the voice (see voice_for).
var engine_sound: DHEngineSound

var _vehicle: DHVehicle
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _crash: AudioStreamPlayer3D
var _crash_index := 0


## A plausible engine for a body style: mostly V8s with tired stock mufflers,
## some sixes, four-cylinder hatches, loud muscle cars and a big, mellow V8
## in the tow truck. The same seed always gives the same engine.
static func voice_for(style: int, truck: bool, seed_value: int) -> DHEngineSound:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sound := DHEngineSound.new()
	sound.voice_seed = rng.randi() & 0x7fffffff
	sound.cylinders = 8
	sound.muffler_hz = rng.randf_range(650.0, 1100.0)
	sound.rasp = rng.randf_range(0.1, 0.45)
	sound.pipe_length = rng.randf_range(2.4, 3.2)
	sound.bank_offset_ms = rng.randf_range(0.5, 1.3)
	if truck:
		sound.muffler_hz = 600.0
		sound.rasp = 0.1
		sound.pipe_length = 3.4
		sound.idle_rpm = 650.0
		return sound
	match style:
		CarBodyBuilder.Style.HATCH:
			sound.cylinders = 4
			sound.muffler_hz = rng.randf_range(900.0, 1300.0)
			sound.rasp = rng.randf_range(0.3, 0.6)
			sound.pipe_length = rng.randf_range(1.8, 2.3)
		CarBodyBuilder.Style.MUSCLE:
			sound.muffler_hz = rng.randf_range(1000.0, 1400.0)
			sound.rasp = rng.randf_range(0.5, 0.8)
			sound.pipe_length = rng.randf_range(2.0, 2.5)
			sound.bank_offset_ms = rng.randf_range(1.0, 1.5)
		CarBodyBuilder.Style.VAN:
			sound.cylinders = 6 if rng.randf() < 0.5 else 8
			sound.muffler_hz = rng.randf_range(600.0, 850.0)
		_:
			if rng.randf() < 0.3:
				sound.cylinders = 6
	return sound


func _ready() -> void:
	_vehicle = get_parent() as DHVehicle
	if engine_sound == null:
		engine_sound = voice_for(CarBodyBuilder.Style.SEDAN, false, hash(get_parent().name))
	_engine = _player(engine_sound, volume_db)
	_engine.play()
	_skid = _player(SoundBank.skid(), -80.0)
	_skid.play()
	_crash = _player(SoundBank.crash(0), volume_db)
	_vehicle.impacted.connect(_on_impacted)


func _process(delta: float) -> void:
	if not _vehicle.is_alive():
		engine_sound.set_rpm(0.0)
		_engine.volume_db = move_toward(_engine.volume_db, -80.0, 30.0 * delta)
	else:
		var rpm := _vehicle.get_engine_rpm()
		var throttle: float = _vehicle.get_driver_input()[0]
		if _vehicle.freeze:
			rpm = 800.0 + absf(_vehicle.get_forward_speed()) * 140.0
			throttle = 0.5
		engine_sound.set_rpm(rpm)
		engine_sound.set_throttle(throttle)
		# A battered engine misfires and runs lumpy.
		engine_sound.set_roughness(1.0 - clampf(_vehicle.get_zone_health(4) / 100.0, 0.0, 1.0))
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
