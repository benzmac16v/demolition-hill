# SPDX-License-Identifier: GPL-3.0-or-later
# The grandstand, heard from the far side of the engines: a low roar that
# swells as the race heats up, with no voices to pick out, and reactions
# to big hits, cars boarding or being knocked off the trailer, wrecks and
# the win. It only reads the round's public state, so it works the same for
# a host, a client and an offline game. The people you see cheer with it.
class_name CrowdAudio
extends Node3D

## Seconds between reactions, so a pile-up isn't a wall of cheers.
const REACTION_GAP := 2.5
## Excitement (0..1) fades back to the race's own tension over this long.
const CALM_SECONDS := 9.0
const BIG_HIT := 9000.0
## A rider this far round (0..1) gets a gasp, not a shrug, when it falls off.
const GASP_PROGRESS := 0.15
## Nobody jumps up in an instant: seconds for the people you see to get as
## excited as they sound.
const STIRS := 1.1

var excitement := 0.0

var _round: Node
var _murmur: Array[AudioStreamPlayer3D] = []
var _excited: Array[AudioStreamPlayer3D] = []
var _voices: Array[AudioStreamPlayer3D] = []
var _next_voice := 0
var _horn: AudioStreamPlayer3D
var _since_reaction := REACTION_GAP
var _was_holding := {}
var _progress := {}
var _raced := false
## The middle of the cars nearest the stand, and how fast they are (0..1).
var _watched := Vector3.ZERO
var _watched_late := Vector3.ZERO
var _stirred := 0.0
var _rush := 0.0
var _middle := Vector3.ZERO
var _finished := false


## `seats` are points along the stand the sound comes from.
func setup(round_ref: Node, seats: Array[Vector3]) -> void:
	_round = round_ref
	for i in seats.size():
		_murmur.append(_player(SoundBank.loop("crowd_murmur"), seats[i]))
		_excited.append(_player(SoundBank.loop("crowd_excited"), seats[i]))
		_voices.append(_player(null, seats[i]))
	for i in seats.size():
		# Each stretch starts elsewhere in the loop so it isn't one voice.
		_murmur[i].play(_murmur[i].stream.get_length() * i / seats.size())
		_excited[i].play(_excited[i].stream.get_length() * i / seats.size())
	_middle = seats[seats.size() / 2]
	_watched = _middle
	_watched_late = _middle
	_horn = _player(SoundBank.single("horn"), seats[seats.size() / 2])
	for car: Car in _round.cars:
		car.impacted.connect(_on_impacted.bind(car))
		car.destroyed.connect(func() -> void: react("crowd_cheer", 0.8, false, car.global_position))


func _process(delta: float) -> void:
	if _round == null:
		return
	_since_reaction += delta
	_watch_race()
	excitement = move_toward(excitement, _tension(), delta / CALM_SECONDS)
	_stirred = move_toward(_stirred, excitement, delta / STIRS)
	Spectators.set_excitement(_stirred)
	_watch_cars(delta)
	for i in _murmur.size():
		_murmur[i].volume_db = lerpf(-4.0, -8.0, excitement)
		_excited[i].volume_db = linear_to_db(maxf(excitement, 0.001)) - 1.0


## Heads turn after the cars, those near the stand above all.
func _watch_cars(delta: float) -> void:
	var where := Vector3.ZERO
	var fast := 0.0
	var total := 0.0
	for car: Car in _round.cars:
		var weight := 1.0 / pow(12.0 + car.position.distance_to(_middle), 3.0)
		where += car.position * weight
		fast += car.linear_velocity.length() * weight
		total += weight
	if total == 0.0:
		return
	var follow := 1.0 - exp(-delta * 5.0)
	_watched = _watched.lerp(where / total, follow)
	_rush = lerpf(_rush, clampf(fast / total / 14.0, 0.0, 1.0), follow)
	_watched_late = _watched_late.lerp(_watched, 1.0 - exp(-delta * 1.6))
	Spectators.watch(_watched, _rush, _watched_late)


## How much there is to shout about right now, reactions aside.
func _tension() -> float:
	var best := 0.0
	if _round.contest in [_round.Contest.RACE, _round.Contest.ARCADE] and not _round.order().is_empty():
		# It builds toward the flag.
		return lerpf(0.15, 0.75, _round.hold_progress(_round.order()[0]))
	if _round.contest == _round.Contest.DERBY:
		return lerpf(0.3, 0.8, _round.cars.filter(func(car): return not car.is_alive()).size() / float(_round.cars.size()))
	for id in _round.cars.size():
		if _round.is_holding(id):
			best = maxf(best, 0.25 + 0.65 * _round.hold_progress(id))
	return best


func _watch_race() -> void:
	if not _raced and _round.phase == _round.Phase.RACING:
		_raced = true
		_horn.volume_db = 6.0
		_horn.play()
		react("crowd_cheer", 0.6)
	if not _finished and _round.is_finished():
		_finished = true
		_horn.play()
		_since_reaction = REACTION_GAP
		react("crowd_cheer", 1.0)
		react("crowd_cheer", 1.0, true)
	for id in _round.cars.size():
		var holding: bool = _round.is_holding(id)
		if holding and not _was_holding.get(id, false):
			react("crowd_cheer", 0.55)
		elif not holding and _was_holding.get(id, false) and not _finished:
			react("crowd_gasp" if _progress.get(id, 0.0) > GASP_PROGRESS else "crowd_cheer", 0.6)
		_was_holding[id] = holding
		if holding:
			_progress[id] = _round.hold_progress(id)


func _on_impacted(local_point: Vector3, _normal: Vector3, impulse: float, _damage: float, car: Car) -> void:
	if impulse < BIG_HIT:
		return
	var size := clampf(impulse / (BIG_HIT * 2.5), 0.4, 1.0)
	react("crowd_gasp" if randf() < 0.4 else "crowd_cheer", size, false, car.to_global(local_point))


## Plays a reaction of `strength` 0..1 and lifts the mood. Reactions closer
## together than REACTION_GAP only lift the mood, unless forced. `where` it
## happened in the world; without that, where the cars are.
func react(kind: String, strength: float, force := false, where := Vector3.INF) -> void:
	excitement = maxf(excitement, strength)
	if _voices.is_empty() or (_since_reaction < REACTION_GAP and not force):
		return
	_since_reaction = 0.0
	Spectators.react(strength, where if where.is_finite() else _watched)
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = SoundBank.any(kind)
	voice.volume_db = lerpf(-3.0, 4.0, strength)
	voice.pitch_scale = randf_range(0.94, 1.05)
	voice.play()


func _player(stream: AudioStream, at: Vector3) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = &"Crowd"
	# A stand full of people carries right across the infield.
	player.unit_size = 22.0
	player.max_distance = 600.0
	player.max_db = 12.0
	player.attenuation_filter_cutoff_hz = 3500.0
	player.attenuation_filter_db = -10.0
	add_child(player)
	player.global_position = at
	return player
