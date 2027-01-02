# SPDX-License-Identifier: GPL-3.0-or-later
# The recorded sound effects (CC0, credited in ASSETS.md and cut by
# scripts/build-sounds.py), loaded once and shared by every vehicle.
class_name SoundBank
extends RefCounted

const DIR := "res://assets/audio/"
## How many takes of each one-shot there are.
const TAKES := {
	"crash_heavy": 6, "crash_medium": 7, "crash_light": 6, "glass": 3, "debris": 3,
	"clunk": 3, "creak": 3,
	"crowd_cheer": 4, "crowd_gasp": 2,
}
const OGG := ["crowd_cheer", "crowd_murmur", "crowd_excited"]

static var _streams := {}
static var _last_take := {}


## One take of a one-shot, counted from 0 (wraps round).
static func take(kind: String, index: int) -> AudioStream:
	return _load("%s_%d" % [kind, posmod(index, TAKES[kind]) + 1], kind, false)


## A random take, never the same one twice running.
static func any(kind: String) -> AudioStream:
	var count: int = TAKES[kind]
	var index := randi() % count
	if index == _last_take.get(kind, -1):
		index = (index + 1) % count
	_last_take[kind] = index
	return take(kind, index)


## A seamless loop: roll_dirt, roll_asphalt, roll_snow, roll_steel,
## slide_dirt, gravel_spray, squeal_1 to 3, scrape_metal, rattle, steam, wind, rain,
## crowd_murmur, crowd_excited.
static func loop(kind: String) -> AudioStream:
	return _load(kind, kind, true)


static func single(kind: String) -> AudioStream:
	return _load(kind, kind, false)


## Loads every one-shot now, so the first crash doesn't wait for the disk.
static func preload_all() -> void:
	for kind: String in TAKES:
		for index in TAKES[kind]:
			take(kind, index)


static func _load(file: String, kind: String, looped: bool) -> AudioStream:
	var key := "%s %s" % [file, looped]
	if _streams.has(key):
		return _streams[key]
	var stream := load(DIR + file + (".ogg" if kind in OGG else ".wav")) as AudioStream
	# load() hands everyone the same one: squeal_1 is a loop under a car and a
	# one-shot when something is hooked, and each needs its own.
	if _streams.has("%s %s" % [file, not looped]):
		stream = stream.duplicate()
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if looped else AudioStreamWAV.LOOP_DISABLED
		wav.loop_begin = 0
		wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = looped
	_streams[key] = stream
	return stream
