# SPDX-License-Identifier: GPL-3.0-or-later
# Runs a round of nothing but bots and keeps book on how each one drives: laps,
# who ran into whom, spins, and how long it lasted. For tests, and for
# measuring a change to the drivers.
extends RefCounted

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const TICKS_PER_SECOND := 120
## Nearer than this, centre to centre, the other car is the one that was hit.
const REACH := 6.5
## The same two cars again within this time are still the same crunch.
const ONE_CRUNCH := 1.0
## Nudges below this (N s) don't count.
const NUDGE := 400.0

var round_node: Node
var track: RaceTrack
## By bot, the first one being 0.
var made := PackedInt32Array()
var received := PackedInt32Array()
var spins := PackedInt32Array()
var metres := PackedFloat64Array()
## Seconds the quickest full lap took, or INF.
var best_lap := PackedFloat64Array()
var lasted := PackedFloat64Array()
var boarded := PackedFloat64Array()
var stuck := PackedInt32Array()
## Seconds spent going sideways at speed.
var sideways := PackedFloat64Array()
var seconds := 0.0
var _was := PackedFloat64Array()
var _speeds: Array[Vector3] = []
var _spun := PackedByteArray()
var _fast := PackedFloat64Array()
var _lap_from := PackedFloat64Array()
var _laps := PackedInt32Array()
var _pairs := {}
var _clock := 0.0


## `drivers`: a BotPersonality number for each bot, or -1 for none.
func start(tree: SceneTree, contest: int, drivers: Array, seed_value: int, config := {}) -> void:
	var specs: Array = [{"kind": "human", "peer": 1, "name": "Nobody", "paint": Color.GRAY, "style": 0, "number": 99}]
	for i in drivers.size():
		var spec := {"kind": "bot", "peer": 0, "name": "B%d" % i, "paint": Color.RED, "style": 0, "number": i + 1}
		if drivers[i] >= 0:
			spec.driver = drivers[i]
		specs.append(spec)
	round_node = HILL_ROUND.instantiate()
	Game.round_config = {"contest": contest, "seed": seed_value, "cars": specs}.merged(config)
	tree.root.add_child(round_node)
	Game.round_config = {}
	track = round_node.get_node("Track")
	# The player's car isn't in it.
	var nobody: Car = round_node.cars[0]
	nobody.remove_from_group(Traffic.GROUP)
	nobody.process_mode = Node.PROCESS_MODE_DISABLED
	nobody.global_position.y -= 50.0
	var state := nobody.get_damage_state()
	state[Car.Zone.ENGINE] = 0
	nobody.set_damage_state(state)
	round_node.countdown = 0.1
	for i in drivers.size():
		for list in [made, received, spins, stuck, _spun, _laps]:
			list.append(0)
		for list in [metres, lasted, boarded, sideways, _fast]:
			list.append(0.0)
		best_lap.append(INF)
		_lap_from.append(-1.0)
		_was.append(track.where(car(i)).x)
		_speeds.append(Vector3.ZERO)
		car(i).impacted.connect(_on_impacted.bind(i))
		driver(i).stuck.connect(func() -> void: stuck[i] += 1)


func car(bot: int) -> Car:
	return round_node.cars[bot + 1]


func driver(bot: int) -> Node:
	for name in ["Racer", "Derby", "Chaser"]:
		var found := car(bot).get_node_or_null(name)
		if found != null:
			return found
	return null


## Until the round is over, or `most` seconds.
func run(tree: SceneTree, most: float) -> void:
	for tick in int(most * TICKS_PER_SECOND):
		await tree.physics_frame
		_note()
		if round_node.is_finished():
			break


func stop() -> void:
	round_node.free()


func _note() -> void:
	const STEP := 1.0 / TICKS_PER_SECOND
	_clock += STEP
	if round_node.phase != round_node.Phase.RACING:
		return
	seconds += STEP
	var lap := track.lap_length()
	for i in made.size():
		var it := car(i)
		_speeds[i] = it.linear_velocity
		if not it.is_alive():
			continue
		lasted[i] = seconds
		if round_node.contest == round_node.Contest.DERBY:
			continue
		if round_node.rig != null and round_node.rig.trailer.carries(it):
			boarded[i] += STEP
		if it.linear_velocity.length() > 8.0 and absf(it.linear_velocity.normalized().dot(it.global_basis.x)) > 0.25:
			sideways[i] += STEP
		var now := track.where(it).x
		metres[i] += fposmod(now - _was[i] + lap * 0.5, lap) - lap * 0.5
		_was[i] = now
		var laps := floori(metres[i] / lap)
		if laps > _laps[i]:
			_laps[i] = laps
			if _lap_from[i] >= 0.0:
				best_lap[i] = minf(best_lap[i], seconds - _lap_from[i])
			_lap_from[i] = seconds
		# Round the wrong way, having been going at a fair speed a moment ago.
		_fast[i] = 1.5 if it.linear_velocity.length() > 6.0 else _fast[i] - STEP
		var ahead := -track.transform_at(now).basis.z
		var off := (-it.global_basis.z).dot(ahead)
		if off < -0.1 and _spun[i] == 0 and _fast[i] > 0.0:
			_spun[i] = 1
			spins[i] += 1
		elif off > 0.5:
			_spun[i] = 0


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float, id: int) -> void:
	if impulse < NUDGE:
		return
	var other := -1
	var nearest := REACH
	for i in made.size():
		var far := car(i).global_position.distance_to(car(id).global_position)
		if i != id and far < nearest:
			nearest = far
			other = i
	if other < 0:
		return
	var pair := Vector2i(mini(id, other), maxi(id, other))
	var again: bool = _clock - _pairs.get(pair, -INF) < ONE_CRUNCH
	_pairs[pair] = _clock
	if again:
		return
	# Whoever was going at the other faster did it.
	var way := (car(other).global_position - car(id).global_position).normalized()
	var mine := _speeds[id].dot(way)
	var theirs := _speeds[other].dot(-way)
	made[id if mine >= theirs else other] += 1
	received[other if mine >= theirs else id] += 1
