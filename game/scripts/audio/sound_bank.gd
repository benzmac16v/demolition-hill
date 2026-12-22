# SPDX-License-Identifier: GPL-3.0-or-later
# Procedurally synthesized sounds, generated once and shared: an engine loop
# (pitched by rpm at play time), a tyre skid loop and a few crash variants.
# Everything is made here from sines and noise, so there are no audio
# assets to license.
class_name SoundBank
extends RefCounted

const MIX_RATE := 22050
## The engine loop is recorded at this rpm; play it at pitch rpm / ENGINE_BASE_RPM.
const ENGINE_BASE_RPM := 1000.0
const CYLINDERS := 8

static var _engine: AudioStreamWAV
static var _skid: AudioStreamWAV
static var _crashes: Array[AudioStreamWAV] = []


static func engine() -> AudioStreamWAV:
	if _engine == null:
		_engine = _make_engine()
	return _engine


static func skid() -> AudioStreamWAV:
	if _skid == null:
		_skid = _make_skid()
	return _skid


static func crash(index: int) -> AudioStreamWAV:
	if _crashes.is_empty():
		for i in 3:
			_crashes.append(_make_crash(1234 + i * 77, 0.45 + 0.2 * i))
	return _crashes[posmod(index, _crashes.size())]


## A rough V8 at idle: the firing frequency and its harmonics, with uneven
## cylinder pulses and some exhaust noise. The loop holds a whole number of
## firing cycles so it repeats without a click.
static func _make_engine() -> AudioStreamWAV:
	var firing := ENGINE_BASE_RPM / 60.0 * CYLINDERS * 0.5  # Hz
	var cycles := 40
	var count := int(round(cycles * MIX_RATE / firing))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var pulse_gain := PackedFloat32Array()
	for i in CYLINDERS:
		pulse_gain.append(rng.randf_range(0.75, 1.0))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var noise := 0.0
	for i in count:
		var t := float(i) / count * cycles  # firing cycles elapsed
		var phase := fmod(t, 1.0)
		var cylinder := int(t) % CYLINDERS
		# Each firing is a sharp pulse that decays; shaped noise rides on it.
		var pulse := exp(-phase * 6.0) * pulse_gain[cylinder]
		noise = lerpf(noise, rng.randf_range(-1.0, 1.0), 0.25)
		var tone := 0.0
		for h in [1, 2, 3, 4, 6]:
			tone += sin(TAU * t * h * 0.5) / h
		samples[i] = 0.55 * pulse * (0.6 + 0.4 * tone) + 0.18 * noise * pulse + 0.12 * sin(TAU * t * 0.5)
	return _to_wav(samples, true)


## Filtered noise with a slow wobble, for sliding tyres.
static func _make_skid() -> AudioStreamWAV:
	var count := MIX_RATE  # one second
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var samples := PackedFloat32Array()
	samples.resize(count)
	var low := 0.0
	var band := 0.0
	for i in count:
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.35)
		band = lerpf(band, low, 0.5)
		var wobble := 0.75 + 0.25 * sin(TAU * 6.0 * float(i) / count)
		samples[i] = (low - band) * 2.2 * wobble
	# Cross-fade the ends so the loop seam is silent.
	var fade := 600
	for i in fade:
		var k := float(i) / fade
		samples[i] = samples[i] * k + samples[count - fade + i] * (1.0 - k)
	return _to_wav(samples.slice(0, count - fade), true)


## A crunch: a low thump, a burst of noise that darkens as it decays, and a
## few inharmonic metal rings.
static func _make_crash(seed_value: int, length: float) -> AudioStreamWAV:
	var count := int(MIX_RATE * length)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var rings: Array = []
	for i in 4:
		rings.append([rng.randf_range(300.0, 1900.0), rng.randf_range(6.0, 14.0), rng.randf_range(0.05, 0.15)])
	var samples := PackedFloat32Array()
	samples.resize(count)
	var low := 0.0
	for i in count:
		var t := float(i) / MIX_RATE
		var env := exp(-t * 9.0)
		low = lerpf(low, rng.randf_range(-1.0, 1.0), clampf(0.9 - t * 1.6, 0.08, 0.9))
		var thump := sin(TAU * 55.0 * t) * exp(-t * 18.0)
		var ring := 0.0
		for r in rings:
			ring += sin(TAU * r[0] * t) * exp(-t * r[1]) * r[2]
		samples[i] = 0.7 * low * env + 0.8 * thump + ring
	return _to_wav(samples, false)


static func _to_wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var peak := 0.001
	for s in samples:
		peak = maxf(peak, absf(s))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, clampi(int(samples[i] / peak * 30000.0), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav
