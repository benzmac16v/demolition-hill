# SPDX-License-Identifier: GPL-3.0-or-later
# A classic demolition derby: the last car running wins. As at a real one,
# hiding is not allowed: a car that goes too long without hitting anybody
# (or being hit) is out, and late on the wait gets shorter (see RoundClock).
class_name DerbyRules
extends RefCounted

## The last part of that, when the driver gets a warning.
const WARNING_SECONDS := 20.0

## How long a car may go without a hit.
var hit_seconds := RoundClock.HIT_SECONDS
## Who is out, first out first.
var out: Array[int] = []
var _since_hit := PackedFloat64Array()
var _finished := false


func setup(cars: int) -> void:
	_since_hit.resize(cars)


## Two cars came together hard enough to dent something.
func note_hit(id: int) -> void:
	if id < _since_hit.size():
		_since_hit[id] = 0.0


## `health`: anything that says who's in better shape, for two cars that die
## in the same crash. Returns the cars that ran out of time: they're out, and
## the caller should stop them.
func update(delta: float, alive: PackedInt32Array, health: PackedFloat64Array) -> PackedInt32Array:
	var timed_out := PackedInt32Array()
	if _finished:
		return timed_out
	var gone: Array[int] = []
	for id in alive.size():
		if out.has(id):
			continue
		_since_hit[id] += delta
		if alive[id] != 0 and _since_hit[id] >= hit_seconds:
			timed_out.append(id)
		if alive[id] == 0 or _since_hit[id] >= hit_seconds:
			gone.append(id)
	gone.sort_custom(func(a, b): return health[a] < health[b])
	out.append_array(gone)
	# Alone in the ring there's nobody to beat: drive until it dies.
	_finished = alive.size() - out.size() <= (1 if alive.size() > 1 else 0)
	return timed_out


## Time's up: the car in the best shape wins, and the rest place by theirs.
func call_time(health: PackedFloat64Array) -> void:
	if _finished:
		return
	var running := range(_since_hit.size()).filter(func(id): return not out.has(id))
	running.sort_custom(func(a, b): return health[a] < health[b] if health[a] != health[b] else a > b)
	out.append_array(running.slice(0, -1))
	_finished = true


func is_finished() -> bool:
	return _finished


func is_out(id: int) -> bool:
	return out.has(id)


## Share of the time to the next hit that's left (0-1).
func progress(id: int) -> float:
	return clampf(1.0 - _since_hit[id] / hit_seconds, 0.0, 1.0) if id < _since_hit.size() else 1.0


func is_warned(id: int) -> bool:
	return not is_out(id) and progress(id) * hit_seconds <= WARNING_SECONDS


## Every car, best first: those still running, then last out to first out.
func order() -> Array[int]:
	var all: Array[int] = []
	for id in _since_hit.size():
		if not out.has(id):
			all.append(id)
	for i in range(out.size() - 1, -1, -1):
		all.append(out[i])
	return all
