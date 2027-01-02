# SPDX-License-Identifier: GPL-3.0-or-later
# What everybody in the photorealistic crowd is up to: mostly nothing much,
# now and then a sip or another way to sit, and when something happens they get
# up, clap or hold their heads, each in their own time, the nearest first.
#
# It puts moves end to end (scripts/photoreal/crowd_moves.py). Loops are what
# someone does for a while; takes lead there from a rest, sitting or standing,
# and run backwards on the way out; gestures are done once. Each begins where
# the one before it ends, so nobody is ever half one thing and half another.
# The shaders read two moves for everybody from a texture, the one they're at
# and the next, and go by TIME: nothing here runs for someone until they're
# through with one.
class_name CrowdMind
extends Node

const SIT := "sit_lap"
const STAND := "stand"
## How often somebody sits or stands like that.
const WAYS_TO_SIT := [["sit_knees", 0.19], ["sit_lap", 0.17], ["sit_drink", 0.15], ["sit_folded", 0.15], ["sit_talk", 0.1], ["sit_phone", 0.05], ["sit_chin", 0.07], ["sit_back", 0.05], ["sit_ankle", 0.06], ["sit_film", 0.01]]
const WAYS_TO_STAND := [["stand", 0.3], ["stand_folded", 0.24], ["stand_drink", 0.22], ["stand_hips", 0.21], ["stand_film", 0.03]]
## What they do in their seats and on their feet when something happens.
const IN_THEIR_SEATS := [["sit_clap", 0.74], ["sit_fist", 0.16], ["sit_gasp", 0.1]]
const ON_THEIR_FEET := [["stand", 0.34], ["cheer_clap", 0.28], ["cheer_arms", 0.11], ["cheer_fist", 0.08], ["cheer_yell", 0.05], ["cheer_point", 0.06], ["cheer_head", 0.05]]
## Done once, out of which loop.
const GESTURES := {"sit_drink": ["sip"], "stand_drink": ["sip_up"], "sit_talk": ["show"], "sit_lap": ["point", "face", "shift", "shift"]}
## Seconds someone sits or stands one way before anything.
const STAYS := [7.0, 21.0]
## Seconds to go from any moment of a loop to its first frame: no further off
## than their weight on the other foot.
const SETTLES := 0.6
## Seconds ahead of time a move has to be in the texture.
const AHEAD := 0.06
## Everyone is looked at once in so many frames.
const SHIFTS := 6
## And so many a frame hear what happened, or it would take a whole frame.
const HEAR_AT_ONCE := 20
## Here and there in the stand: a number no crowd is a multiple of.
const STRIDE := 2053
## A start runs along the stand this fast, metres a second, on top of the time
## it takes anyone to see what happened.
const SPREADS := 45.0
const SEES := [0.1, 1.1]
## Nobody is this easily roused again for so many seconds.
const HAS_SEEN := [4.0, 11.0]
## Unless this is so many times as big.
const WORSE := 1.35
## Rows of the texture; row 0 is for those who have no mind, who just stand.
const ROOM := 2048


## One move as somebody does it.
class Step:
	extends RefCounted
	var title := ""
	var backward := false
	var start := 0.0
	var seconds := 0.0
	## How long the one before takes to fade into it.
	var fade := 0.0
	## Parts of the move a second; under 0 it goes round.
	var rate := 1.0

	func end() -> float:
		return start + seconds

	func is_loop() -> bool:
		return rate < 0.0


class Someone:
	extends RefCounted
	var row := 0
	var at := Vector3.ZERO
	## Came to stand.
	var stands := false
	## 0-1: how little it takes to rouse them.
	var keen := 0.5
	var tempo := 1.0
	var usual := ""
	var now: Step
	var next: Step
	var later: Array[Step] = []
	## How big the last thing was that roused them.
	var stirred := 0.0
	var calm_until := 0.0


static var _image: Image
static var _texture: ImageTexture
static var _taken := 1

var people: Array[Someone] = []
## 0-1: how much there is to shout about, by the race and not by what just happened.
var tension := 0.0

var _moves := {}
var _rng := RandomNumberGenerator.new()
var _turn := 0
var _changed := false
## What happened, [strength, where, when, how many have heard].
var _news: Array[Array] = []


## `moves`: PhotorealCrowd.moves(). `time`: what ShaderClock says.
func _init(moves: Dictionary = {}, random_seed := 1) -> void:
	_moves = moves
	_rng.seed = random_seed
	name = "CrowdMind"
	# TIME goes on in the pause menu, and so must they.
	process_mode = Node.PROCESS_MODE_ALWAYS


## The texture the shaders read, one for everybody everywhere.
static func texture() -> ImageTexture:
	if _texture == null:
		_image = Image.create_empty(3, ROOM, false, Image.FORMAT_RGBAF)
		_texture = ImageTexture.create_from_image(_image)
	return _texture


## Somebody new, at `at` in the world. Gives the row of the texture that's theirs.
func add(at: Vector3, stands: bool, time: float) -> int:
	texture()
	var one := Someone.new()
	# An old race's crowd may still be there while the next one's is seated.
	one.row = _taken
	_taken = _taken + 1 if _taken + 1 < ROOM else 1
	one.at = at
	one.stands = stands
	one.keen = _rng.randf()
	one.tempo = _rng.randf_range(0.86, 1.18)
	one.usual = _way(stands)
	# Half way through something already, each at their own point.
	one.now = _loop(one, one.usual, _rng.randf_range(4.0, 40.0))
	one.now.start = time - _rng.randf() * one.now.seconds
	_think(one)
	_line_up(one)
	people.append(one)
	return one.row


func _process(_delta: float) -> void:
	step(ShaderClock.now())


## Moves on whoever is through with what they were at.
func step(time: float) -> void:
	for i in range(_turn, people.size(), SHIFTS):
		var one := people[i]
		while time > one.next.start + one.next.fade + 0.01:
			_move_on(one)
	_turn = (_turn + 1) % SHIFTS
	if not _news.is_empty():
		_spread(time)
	if _changed:
		_changed = false
		_texture.update(_image)


func _move_on(one: Someone) -> void:
	one.now = one.next
	if one.later.is_empty():
		_think(one)
	_line_up(one)


## What comes after what they're at.
func _line_up(one: Someone) -> void:
	one.next = one.later.pop_front()
	one.next.start = one.now.end()
	# A cheer goes round a whole number of times and ends on its first frame.
	one.next.fade = SETTLES if one.now.is_loop() and not is_cheer(one.now.title) else 0.0
	_write(one)


## Something happened at `where`. `strength`, 0-1: how big it was.
func react(strength: float, where: Vector3, time: float) -> void:
	_news.append([strength, where, time, 0])


func _spread(time: float) -> void:
	var news: Array = _news[0]
	var heard: int = news[3]
	for i in range(heard, mini(heard + HEAR_AT_ONCE, people.size())):
		var one := people[i * STRIDE % people.size()]
		# The far end of the stand is less taken with it.
		var away: float = one.at.distance_to(news[1])
		var moved: float = news[0] * lerpf(1.0, 0.55, smoothstep(15.0, 60.0, away))
		# Someone who has just cheered at a knock still gets up for a wreck.
		if (time < one.calm_until and moved < one.stirred * WORSE) or _rng.randf() > moved * lerpf(0.35, 1.15, one.keen):
			continue
		_rouse(one, moved, news[2] + away / SPREADS + lerpf(SEES[0], SEES[1], _rng.randf() * _rng.randf()), time)
	news[3] = heard + HEAR_AT_ONCE
	if news[3] >= people.size():
		_news.pop_front()


func _rouse(one: Someone, strength: float, when: float, time: float) -> void:
	var from: Step
	var drops := time < one.next.start - AHEAD
	if drops:
		# They drop what they're at, unless they're half way through a move.
		from = one.now
		if from.is_loop():
			from.seconds = minf(from.end(), maxf(when, time + AHEAD)) - from.start
	else:
		from = one.next
		if from.is_loop():
			from.seconds = maxf(when - from.start, from.fade + 0.3)
	one.later.clear()
	var pose := _leads_to(from)
	var up := one.stands or _rng.randf() < 0.25 + 0.4 * strength * one.keen
	var to: String = _pick(ON_THEIR_FEET if up else IN_THEIR_SEATS)
	if is_cheer(pose):
		to = pose
	else:
		_go(one, pose, to)
	_stay(one, to, strength)
	var back := _way(one.stands) if _rng.randf() < 0.3 else one.usual
	_go(one, to, back)
	one.later.append(_loop(one, back, _stays()))
	one.stirred = strength
	one.calm_until = from.end() + lerpf(HAS_SEEN[0], HAS_SEEN[1], _rng.randf())
	for step_: Step in one.later.slice(0, -1):
		one.calm_until += step_.seconds
	if drops:
		_line_up(one)
	else:
		_write(one)


## What they do next of their own accord: nothing, as a rule.
func _think(one: Someone) -> void:
	var pose := _leads_to(one.now)
	if is_cheer(pose):
		_go(one, pose, one.usual)
		one.later.append(_loop(one, one.usual, _stays()))
		return
	var roll := _rng.randf()
	if roll < 0.1 * tension * lerpf(0.4, 1.6, one.keen):
		# It's getting close: some clap, or get up to see.
		var to: String = _pick(ON_THEIR_FEET if one.stands or _rng.randf() < 0.3 else IN_THEIR_SEATS)
		_go(one, pose, to)
		_stay(one, to, 0.3 + 0.5 * tension)
		_go(one, to, one.usual)
		one.later.append(_loop(one, one.usual, _stays()))
	elif roll < 0.62 and GESTURES.has(pose):
		var some: Array = GESTURES[pose]
		one.later.append(_once(one, some[_rng.randi() % some.size()]))
		one.later.append(_loop(one, pose, _stays()))
	elif roll < 0.8:
		var to := one.usual if pose != one.usual else _way(one.stands)
		if to == pose:
			to = STAND if one.stands else SIT
		_go(one, pose, to)
		one.later.append(_loop(one, to, _stays()))
	if one.later.is_empty():
		one.now.seconds += _stays()
		_think(one)


## The moves from one pose to another, by way of the rests.
func _go(one: Someone, from: String, to: String) -> void:
	if from == to:
		return
	var rest := SIT if not one.stands else STAND
	if from == STAND and not one.stands:
		one.later.append(_take(one, SIT + ">" + STAND, true))
	elif from != rest:
		one.later.append(_take(one, rest + ">" + from, true))
	if to != rest:
		one.later.append(_take(one, rest + ">" + to, false))


func _stay(one: Someone, pose: String, strength: float) -> void:
	# Whole rounds: a cheer's first frame is where its way out begins.
	var made := _loop(one, pose, 1.0)
	if is_cheer(pose):
		made.seconds = _rng.randi_range(1, 1 + roundi(2.4 * strength)) / -made.rate
	else:
		made.seconds = lerpf(2.5, 9.0, _rng.randf() * strength)
	one.later.append(made)


func _loop(one: Someone, title: String, seconds: float) -> Step:
	var made := Step.new()
	made.title = title
	made.seconds = seconds
	made.rate = -one.tempo / float(_moves[title].seconds)
	return made


func _once(one: Someone, title: String) -> Step:
	var made := Step.new()
	made.title = title
	made.rate = one.tempo * _rng.randf_range(0.9, 1.1) / float(_moves[title].seconds)
	made.seconds = 1.0 / made.rate
	return made


func _take(one: Someone, title: String, backward: bool) -> Step:
	var made := _once(one, title)
	made.backward = backward
	if backward:
		# Nobody sits down in such a hurry as they got up.
		made.seconds *= 1.15
		made.rate /= 1.15
	return made


## Where a move leaves them.
func _leads_to(step_: Step) -> String:
	if step_.title.contains(">"):
		return step_.title.get_slice(">", 0 if step_.backward else 1)
	for pose: String in GESTURES:
		if step_.title in GESTURES[pose]:
			return pose
	return step_.title


static func is_cheer(pose: String) -> bool:
	return pose.begins_with("cheer") or pose in ["sit_clap", "sit_fist", "sit_gasp"]


func _stays() -> float:
	return _rng.randf_range(STAYS[0], STAYS[1])


func _way(stands: bool) -> String:
	return _pick(WAYS_TO_STAND if stands else WAYS_TO_SIT)


func _pick(from: Array) -> String:
	return from[PhotorealCrowd.by_odds(_rng, from)][0]


func _write(one: Someone) -> void:
	_image.set_pixel(0, one.row, _dot(one.now))
	_image.set_pixel(1, one.row, _dot(one.next))
	_image.set_pixel(2, one.row, Color(fposmod(one.next.start, ShaderClock.rollover()), one.next.fade, _lit(one.now), _lit(one.next)))
	_changed = true


func _dot(step_: Step) -> Color:
	var move: Dictionary = _moves[step_.title]
	var first := float(move.first)
	var last: float = first + move.rows - 1.0
	return Color(last if step_.backward else first, first if step_.backward else last, fposmod(step_.start, ShaderClock.rollover()), step_.rate)


## Whose light it has at its start and its end, in one number.
func _lit(step_: Step) -> float:
	var clips: Array = _moves[step_.title].lit
	return clips[1] + 32.0 * clips[0] if step_.backward else clips[0] + 32.0 * clips[1]
