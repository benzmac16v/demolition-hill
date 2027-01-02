# SPDX-License-Identifier: GPL-3.0-or-later
# Who of the bots leans on the horn, and when: one that's trying to get going
# behind a car that stands in its way, or one in the mood for it (BotMood: a
# showman in a slide, a hothead that's been hit). One at a time, and then a good
# while nobody, or fifteen of them would never stop. On the host (or offline)
# only; others hear of it with the snapshots.
class_name BotHorns
extends Node

const LOOK_EVERY := 0.25
## Seconds of it, and of quiet after.
const TOOT := [0.25, 0.9]
const QUIET := [7.0, 16.0]
## Metres from middle to middle, and how near to straight ahead (cosine).
const IN_THE_WAY := 7.0
const AHEAD := 0.8
## Slower than this, m/s, is standing.
const STANDING := 1.5

var cars: Array = []
var _bots: Array[Car] = []
var _next := 0
var _wait := 5.0
var _honking: Car
var _rng := RandomNumberGenerator.new()


static func install(round_node: Node) -> void:
	var horns := BotHorns.new()
	horns.name = "BotHorns"
	horns.cars = round_node.cars
	for i in round_node.cars.size():
		if round_node.car_specs[i].kind == "bot":
			horns._bots.append(round_node.cars[i])
	round_node.add_child(horns)


func _physics_process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or _bots.is_empty():
		return
	if _honking != null:
		_honking.horn = false
		_honking = null
		_wait = _rng.randf_range(QUIET[0], QUIET[1])
		return
	_wait = LOOK_EVERY
	_next = (_next + 1) % _bots.size()
	if wants_to(_bots[_next], cars):
		_honking = _bots[_next]
		_honking.horn = true
		_wait = _rng.randf_range(TOOT[0], TOOT[1])


## Whether this one has reason to honk: its driver feels like it, or there's
## somebody in the way.
static func wants_to(car: Car, others: Array) -> bool:
	if not car.is_alive():
		return false
	if car.get_children().any(func(child): return child.has_method(&"wants_horn") and child.wants_horn()):
		return true
	if car.linear_velocity.length() > STANDING or car.get_driver_input()[0] < 0.3:
		return false
	return others.any(func(other: Car) -> bool:
		var off := other.global_position - car.global_position
		return other != car and other.linear_velocity.length() < STANDING and off.length() < IN_THE_WAY \
			and off.normalized().dot(-car.global_basis.z) > AHEAD)
