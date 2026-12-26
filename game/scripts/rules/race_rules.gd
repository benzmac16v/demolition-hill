# SPDX-License-Identifier: GPL-3.0-or-later
# A plain race: first over the line after `laps` laps. The rest have a while
# to finish once somebody has; a wreck keeps its place in the running order
# but can't finish.
class_name RaceRules
extends RefCounted

const LAPS := 5
## About how far a race goes on a long track, in metres: even in falling snow
## the field gets home before RoundClock.LIMIT.
const LONG_RACE := 3500.0
## Seconds the others get to finish after the winner.
const GRACE_SECONDS := 45.0

var laps := LAPS
## Who has finished, in order.
var finishers := PackedInt32Array()
var _totals := PackedFloat64Array()
var _finished := false
var _grace := GRACE_SECONDS


static func laps_for(lap: float, metres := LONG_RACE) -> int:
	return LAPS if lap < TrackCatalog.LONG_LAP else clampi(roundi(metres / lap), 2, LAPS)


## `totals`: continuous laps since the start line, per car.
func update(delta: float, alive: PackedInt32Array, totals: PackedFloat64Array) -> void:
	if _finished:
		return
	_totals = totals.duplicate()
	var crossed := []
	for id in totals.size():
		if alive[id] != 0 and totals[id] >= laps and not finishers.has(id):
			crossed.append(id)
	# Over the line on the same tick: whoever got further.
	crossed.sort_custom(func(a, b): return totals[a] > totals[b])
	finishers.append_array(PackedInt32Array(crossed))
	if not finishers.is_empty():
		_grace -= delta
	var still_racing := false
	for id in totals.size():
		still_racing = still_racing or (alive[id] != 0 and not finishers.has(id))
	_finished = not still_racing or _grace <= 0.0


## Time's up: everyone places by how far they got.
func call_time() -> void:
	_finished = true


func is_finished() -> bool:
	return _finished


func has_finished(id: int) -> bool:
	return finishers.has(id)


## Seconds left to finish in; the full grace until somebody has.
func time_left() -> float:
	return maxf(_grace, 0.0)


## Fraction of the race done (0-1).
func progress(id: int) -> float:
	return clampf(_totals[id] / laps, 0.0, 1.0) if id < _totals.size() else 0.0


## Every car, first place first: finishers, then by distance covered.
func order() -> Array[int]:
	var rest: Array[int] = []
	for id in _totals.size():
		if not finishers.has(id):
			rest.append(id)
	rest.sort_custom(func(a, b): return _totals[a] > _totals[b] if _totals[a] != _totals[b] else a < b)
	var all: Array[int] = []
	for id in finishers:
		all.append(id)
	all.append_array(rest)
	return all
