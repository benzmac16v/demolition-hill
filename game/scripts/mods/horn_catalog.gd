# SPDX-License-Identifier: GPL-3.0-or-later
# Every horn the game knows, by number: our own (OURS) first, then those from
# mods. Numbers, ids and what's sent to others work as for accessories
# (AccessoryCatalog). -1 is whatever the car came with: see default_for().
#
# A horn is a .wav and a recipe beside it that says which part of it repeats
# while the button's held. Only the recipe is ever sent to others: whoever
# hasn't the mod hears the car's own horn instead. docs/MODDING.md describes it.
class_name HornCatalog
extends RefCounted

const FOLDER := "res://assets/horns"
const OURS := ["two_tone", "land_yacht", "import_beep", "air_horn", "ahooga", "dying", "trumpets"]

const MAX_RECIPE := 8192
const MAX_HORNS := 1024
const KEYS := ["name", "about", "file", "loop", "once", "release", "sag", "suits", "comment"]
## What a sound file may be.
const MAX_BYTES := 2 << 20
const MAX_SECONDS := 8.0
## One that plays to its end whatever the button does can't go on for long.
const MAX_ONCE := 3.0
const MIN_SECONDS := 0.05
const RATES := [8000, 48000]
## A repeating part any shorter would be a buzz of its own.
const MIN_LOOP := 0.02
## How loud ours are where they're held (root mean square), and how much a
## mod's is turned up or down to match, dB.
const LEVEL_DB := -16.0
const TURNED := [-20.0, 12.0]

static var _all: Array[Dictionary] = []
static var _numbers := {}
static var _streams := {}  # number -> AudioStreamWAV


static func count() -> int:
	_load_ours()
	return _all.size()


## {id, text, name, about, file, loop, once, release, sag, suits, listed}, or {}.
static func recipe(number: int) -> Dictionary:
	return _all[number] if number >= 0 and number < count() else {}


static func choices() -> Array[int]:
	var list: Array[int] = []
	for number in count():
		if _all[number].listed:
			list.append(number)
	return list


static func name_of(number: int) -> String:
	return recipe(number).get("name", "")


static func find(id: String) -> int:
	for number in choices():
		if _all[number].id == id:
			return number
	return -1


static func suits(number: int, style: int) -> bool:
	return _base_of(style) in recipe(number).get("suits", [])


static func _base_of(style: int) -> String:
	var made := CarCatalog.recipe(style)
	return CarCatalog.id_of(made.base if not made.is_empty() else style)


## The horn a car comes with. Always one of ours, so it's the same for everyone.
static func default_for(style: int) -> int:
	for number in OURS.size():
		if suits(number, style):
			return number
	return 0


## What's really heard from a car: its player's choice, or the car's own horn
## if there's none or its sound isn't on this computer.
static func heard(number: int, style: int) -> int:
	return number if stream(number) != null else default_for(style)


static func unlist() -> void:
	for number in range(OURS.size(), count()):
		_all[number].listed = false
		_streams.erase(number)  # its file may have changed, or gone


## Takes a recipe in. Returns its number, or -1 with the reasons in `problems`.
static func admit(id: String, text: String, problems := PackedStringArray(), listed := false) -> int:
	_load_ours()
	return _admit(id, text, problems, listed)


static func _load_ours() -> void:
	if not _all.is_empty():
		return
	for id: String in OURS:
		var problems := PackedStringArray()
		if _admit(id, FileAccess.get_file_as_string("%s/%s.json" % [FOLDER, id]), problems, true) < 0:
			push_error("horn %s: %s" % [id, "; ".join(problems)])


static func _admit(id: String, text: String, problems: PackedStringArray, listed: bool) -> int:
	var key := "%s\n%s" % [id, text.sha256_text()]
	if _numbers.has(key):
		if listed:
			_all[_numbers[key]].listed = true
		return _numbers[key]
	if text.length() > MAX_RECIPE:
		problems.append("the file is too long")
		return -1
	if _all.size() >= MAX_HORNS:
		problems.append("there are too many horns already")
		return -1
	var json := JSON.new()
	if json.parse(text) != OK:
		problems.append("line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		return -1
	var made := read(json.data, problems)
	if made.is_empty():
		return -1
	made.merge({"id": id, "text": text, "listed": listed})
	_all.append(made)
	_numbers[key] = _all.size() - 1
	return _all.size() - 1


static func clean(number) -> int:
	return number if typeof(number) == TYPE_INT and number >= 0 and number < count() else -1


## What a horn is like anywhere else: a name for ours, the recipe for a mod's.
static func pack(number: int) -> Variant:
	if clean(number) < 0:
		return ""
	return _all[number].id if number < OURS.size() else {"id": _all[number].id, "recipe": _all[number].text}


## The number here of a horn packed anywhere, from untrusted data.
static func unpack(raw) -> int:
	if typeof(raw) == TYPE_STRING:
		return OURS.find(raw)
	if typeof(raw) == TYPE_DICTIONARY and typeof(raw.get("id")) == TYPE_STRING and typeof(raw.get("recipe")) == TYPE_STRING \
			and raw.id.length() <= 80 and raw.recipe.length() <= MAX_RECIPE:
		return admit(raw.id, raw.recipe)
	return -1


# --- Reading a recipe -----------------------------------------------------------

static func read(raw, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		problems.append("the file must hold one { ... }")
		return {}
	for key in raw:
		if not KEYS.has(key):
			problems.append("\"%s\" isn't something a horn has" % str(key).left(40))
	var title := CarCatalog._text(raw.get("name", ""), CarCatalog.MAX_NAME)
	if title.is_empty():
		problems.append("the horn needs a \"name\"")
	if ModModels.tidy(raw.get("file"), ["wav"]) == "":
		problems.append("\"file\" must be the name of a .wav file beside this one")
	var once = raw.get("once", false)
	if typeof(once) != TYPE_BOOL:
		problems.append("\"once\" must be true or false")
	var loop = raw.get("loop", [])
	if typeof(loop) != TYPE_ARRAY or not (loop.is_empty() or loop.size() == 2 and loop.all(AccessoryCatalog._is_number.bind(0.0, MAX_SECONDS)) and loop[1] - loop[0] >= MIN_LOOP):
		problems.append("\"loop\" must be [from, to] in seconds, at least %.2f apart" % MIN_LOOP)
	elif typeof(once) == TYPE_BOOL and once and not loop.is_empty():
		problems.append("a horn that plays \"once\" can't have a \"loop\"")
	if not AccessoryCatalog._is_number(raw.get("release", 0.06), 0.01, 1.0):
		problems.append("\"release\" must be a number of seconds from 0.01 to 1")
	if not AccessoryCatalog._is_number(raw.get("sag", 0.0), 0.0, 0.6):
		problems.append("\"sag\" must be a number from 0 to 0.6")
	var ours := Array(CarBodyBuilder.STYLE_NAMES).map(func(n): return n.to_lower())
	var fits = raw.get("suits", [])
	if typeof(fits) != TYPE_ARRAY or not fits.all(func(style): return typeof(style) == TYPE_STRING and ours.has(style)):
		problems.append("\"suits\" must be a list out of: %s" % ", ".join(ours))
	if not problems.is_empty():
		return {}
	return {"name": title, "about": CarCatalog._text(raw.get("about", ""), CarCatalog.MAX_ABOUT), "file": raw.file, "once": once,
		"loop": loop, "release": float(raw.get("release", 0.06)), "sag": float(raw.get("sag", 0.0)), "suits": fits}


# --- The sound --------------------------------------------------------------------

## The sound behind a horn, set up to repeat where it should, or null if it
## isn't on this computer. `gain_db` in its metadata is what evens it out.
static func stream(number: int) -> AudioStreamWAV:
	var made := recipe(number)
	if made.is_empty():
		return null
	if not _streams.has(number):
		var sound: AudioStreamWAV
		if number < OURS.size():
			sound = load("%s/%s" % [FOLDER, made.file]) as AudioStreamWAV
		else:
			sound = _stream_of(made, ModModels.sound(made.id, made.file), PackedStringArray())
		if sound != null:
			_set_loop(sound, made)
			if number >= OURS.size():
				sound.set_meta(&"gain_db", clampf(LEVEL_DB - _loudness(sound), TURNED[0], TURNED[1]))
		_streams[number] = sound
	return _streams[number]


static func _set_loop(sound: AudioStreamWAV, made: Dictionary) -> void:
	var frames := frames_of(sound)
	sound.loop_mode = AudioStreamWAV.LOOP_DISABLED if made.once else AudioStreamWAV.LOOP_FORWARD
	sound.loop_begin = roundi(made.loop[0] * sound.mix_rate) if not made.loop.is_empty() else 0
	sound.loop_end = mini(roundi(made.loop[1] * sound.mix_rate), frames) if not made.loop.is_empty() else frames


static func frames_of(sound: AudioStreamWAV) -> int:
	return sound.data.size() / (4 if sound.stereo else 2)


## What's wrong with a mod's sound, before it's let in.
static func check_sound(made: Dictionary, bytes: PackedByteArray, problems: PackedStringArray) -> bool:
	return _stream_of(made, bytes, problems) != null


static func _stream_of(made: Dictionary, bytes: PackedByteArray, problems: PackedStringArray) -> AudioStreamWAV:
	var sound := read_wav(bytes, problems)
	if sound == null:
		return null
	var seconds := float(frames_of(sound)) / sound.mix_rate
	if made.once and seconds > MAX_ONCE:
		problems.append("is %.1f seconds long; one that plays \"once\" may be %.0f" % [seconds, MAX_ONCE])
		return null
	# A frame's grace: times in the recipe are rounded.
	if not made.loop.is_empty() and made.loop[1] > seconds + 0.001:
		problems.append("is %.2f seconds long, but the \"loop\" ends at %.2f" % [seconds, made.loop[1]])
		return null
	return sound


## A .wav from somebody else's file, by what's in it and not by its name:
## 16-bit PCM, one or two channels, within the limits. Null with the reason in
## `problems` otherwise. Read here, so that no decoder is let loose on it.
static func read_wav(bytes: PackedByteArray, problems: PackedStringArray) -> AudioStreamWAV:
	if bytes.size() > MAX_BYTES:
		problems.append("is too big: at most %d MB" % (MAX_BYTES >> 20))
		return null
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		problems.append("isn't a .wav file")
		return null
	var channels := 0
	var rate := 0
	var at := 12
	while at + 8 <= bytes.size():
		var kind := bytes.slice(at, at + 4).get_string_from_ascii()
		var size := bytes.decode_u32(at + 4)
		at += 8
		if kind == "fmt ":
			if size < 16 or at + size > bytes.size():
				break
			var coding := bytes.decode_u16(at)
			if coding == 0xFFFE and size >= 26:
				coding = bytes.decode_u16(at + 24)  # "extensible": said further on
			channels = bytes.decode_u16(at + 2)
			rate = bytes.decode_u32(at + 4)
			if coding != 1 or bytes.decode_u16(at + 14) != 16:
				problems.append("must be 16-bit PCM")
				return null
			if channels < 1 or channels > 2:
				problems.append("must be mono or stereo")
				return null
			if rate < RATES[0] or rate > RATES[1]:
				problems.append("must have %d to %d samples a second" % RATES)
				return null
		elif kind == "data" and rate > 0:
			var frame := channels * 2
			# Cut short, or written by something that didn't know how long it'd be.
			var end := mini(at + size, bytes.size())
			end -= (end - at) % frame
			var seconds := float(end - at) / frame / rate
			if seconds < MIN_SECONDS or seconds > MAX_SECONDS:
				problems.append("is %.2f seconds long; it may be %.2f to %.0f" % [seconds, MIN_SECONDS, MAX_SECONDS])
				return null
			var sound := AudioStreamWAV.new()
			sound.format = AudioStreamWAV.FORMAT_16_BITS
			sound.mix_rate = rate
			sound.stereo = channels == 2
			sound.data = bytes.slice(at, end)
			return sound
		at += size + size % 2
	problems.append("is a broken .wav file")
	return null


## Root mean square of the part that repeats, dB. A thousand or two samples
## spread over it are plenty.
static func _loudness(sound: AudioStreamWAV) -> float:
	var frame := 4 if sound.stereo else 2
	var frames := frames_of(sound)
	var from := sound.loop_begin
	var to := sound.loop_end if sound.loop_end > from else frames
	var step := maxi(1, (to - from) / 4000)
	var sum := 0.0
	var many := 0
	for i in range(from, mini(to, frames), step):
		var value := sound.data.decode_s16(i * frame) / 32768.0
		sum += value * value
		many += 1
	return 10.0 * log(maxf(sum / maxi(many, 1), 1e-9)) / log(10.0)
