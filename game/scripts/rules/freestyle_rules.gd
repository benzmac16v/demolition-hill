# SPDX-License-Identifier: GPL-3.0-or-later
# Monster truck freestyle: two minutes, most points wins. Points come from
# time in the air, metal pressed flat, standing on the back wheels, and
# getting a truck that's going over back on its tires.
class_name FreestyleRules
extends RefCounted

const LIMIT := 120.0
## Shorter hops than this (s) are only bumps.
const HOP := 0.35
const AIR_POINTS := 120.0      # a second beyond that
const CRUSH_POINTS := 400.0    # a cubic metre of car: a sedan has about one to give
const WHEELIE_AFTER := 0.5
const WHEELIE_POINTS := 40.0   # a second
const SAVE_POINTS := 150.0
## Leaning past this (the up axis' height) is going over; past that it's back.
const GOING_OVER := 0.72
const BACK_UP := 0.94
const SAVE_WITHIN := 4.0
const CALL_SECONDS := 2.0

var elapsed := 0.0
## Who competes: the junk doesn't.
var drivers: Array[int] = []
var points := {}
## The last thing each one did, for the screen: [text, when].
var calls := {}
var _air := {}
var _rear := {}
var _over := {}
var _finished := false


func setup(who: Array) -> void:
	for id: int in who:
		drivers.append(id)
		points[id] = 0.0
		_air[id] = 0.0
		_rear[id] = 0.0
		_over[id] = -1.0


## Cubic metres of somebody's car that `id` has just driven flat.
func crushed(id: int, volume: float) -> void:
	if _finished or not points.has(id) or not volume > 0.0:
		return
	points[id] += volume * CRUSH_POINTS
	calls[id] = ["CRUSH", elapsed]


## `grounded`: per driver, which wheels touch something, FL FR RL RR as bits.
## `upright`: how high the truck's up axis points. `alive`: still runs.
func update(delta: float, grounded: Dictionary, upright: Dictionary, alive: Dictionary) -> void:
	if _finished:
		return
	elapsed += delta
	for id in drivers:
		if not alive[id]:
			continue
		_count_air(id, grounded[id], upright[id], delta)
		_count_wheelie(id, grounded[id], upright[id], delta)
		_count_save(id, grounded[id], upright[id])
	_finished = elapsed >= LIMIT or not drivers.any(func(id): return alive[id])


func _count_air(id: int, wheels: int, up: float, delta: float) -> void:
	if wheels == 0 and up > 0.0:
		_air[id] += delta
		return
	if wheels == 0:
		return  # on its roof
	if _air[id] > HOP and up > 0.5:
		points[id] += (_air[id] - HOP) * AIR_POINTS
		calls[id] = ["AIR %.1f s" % _air[id], elapsed]
	_air[id] = 0.0


func _count_wheelie(id: int, wheels: int, up: float, delta: float) -> void:
	if wheels & 3 == 0 and wheels & 12 != 0 and up > 0.3:
		_rear[id] += delta
		if _rear[id] > WHEELIE_AFTER:
			points[id] += delta * WHEELIE_POINTS
			calls[id] = ["WHEELIE", elapsed]
	else:
		_rear[id] = 0.0


func _count_save(id: int, wheels: int, up: float) -> void:
	if up < GOING_OVER and up > 0.0 and wheels != 0:
		_over[id] = elapsed
	elif up <= 0.0:
		_over[id] = -1.0
	elif up > BACK_UP and wheels == 15 and _over[id] >= 0.0:
		if elapsed - _over[id] < SAVE_WITHIN:
			points[id] += SAVE_POINTS
			calls[id] = ["SAVE!", elapsed]
		_over[id] = -1.0


## Somebody put it back on its wheels: that's no save, and no flight.
func righted(id: int) -> void:
	if points.has(id):
		_over[id] = -1.0
		_air[id] = 0.0


## What to shout about `id` now, or "".
func call_for(id: int) -> String:
	var last: Array = calls.get(id, [])
	return last[0] if not last.is_empty() and elapsed - last[1] < CALL_SECONDS else ""


func call_time() -> void:
	_finished = true


func is_finished() -> bool:
	return _finished


## Everyone, best first.
func order() -> Array:
	var all := drivers.duplicate()
	all.sort_custom(func(a, b): return points[a] > points[b] if points[a] != points[b] else a < b)
	return all


## Of the leader's points.
func progress(id: int) -> float:
	var most: float = points.values().max() if not points.is_empty() else 0.0
	return points.get(id, 0.0) / most if most > 0.0 else 0.0
