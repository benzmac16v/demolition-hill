# SPDX-License-Identifier: GPL-3.0-or-later
# Whoever's on the horn puts their left arm out of the window and gives the
# nearest car the finger, if there's no glass in the way, until a moment after
# they let go. Every computer works it out for itself from the horn and where
# the cars are, so everyone sees the same. Costs nothing the rest of the time.
#
# The driver does the moving, if they know how:
#   func gesture_out_of_window(toward_local: Vector3, amount: float) -> void
# `toward_local` is the direction to the other car in this car's own axes (nose
# -Z, left -X, length 1) and `amount` how far the arm is out: 0 on the wheel, 1
# all the way, already eased.
class_name WindowGesture
extends Node

const METHOD := &"gesture_out_of_window"
const OUT_SECONDS := 0.28
const BACK_SECONDS := 0.4
## A short toot still gives time to see it.
const LEAST := 0.9
## It stays out this long after the horn.
const LINGER := 0.6
## Another car has to be this much nearer to draw attention from the one
## that's being told.
const DISTRACTION := 0.7
## How fast the arm follows that car, per second.
const FOLLOW := 7.0

var _car: Car
var _target: Car
var _stay := 0.0
var _out := 0.0
var _toward := Vector3.LEFT


static func install(car: Car) -> void:
	var gesture := WindowGesture.new()
	gesture.name = "WindowGesture"
	gesture._car = car
	car.add_child(gesture)


func _ready() -> void:
	set_process(false)
	_car.horn_pressed.connect(_on_horn)


func _on_horn(down: bool) -> void:
	if down and _car.is_honking() and _car.is_window_open() and driver() != null and not is_processing():
		_target = nearest(_car, _cars(), null)
		if _target != null:
			_toward = direction(_car, _target)
			_stay = LEAST
			set_process(true)


## Whoever's at the wheel, if they can do it.
func driver() -> Node:
	var cab := _car.get_node_or_null(^"Details/Cab") as CabInterior
	return cab.driver if cab != null and cab.driver != null and cab.driver.has_method(METHOD) else null


func _process(delta: float) -> void:
	var who := driver()
	if who == null:
		set_process(false)
		return
	_stay = maxf(_stay - delta, LINGER if _car.is_honking() else 0.0)
	_target = nearest(_car, _cars(), _target)
	if not _car.is_alive() or _target == null:
		_stay = 0.0
	else:
		_toward = _toward.slerp(direction(_car, _target), 1.0 - exp(-FOLLOW * delta)).normalized()
	_out = move_toward(_out, 1.0 if _stay > 0.0 else 0.0, delta / (OUT_SECONDS if _stay > 0.0 else BACK_SECONDS))
	who.call(METHOD, _toward, smoothstep(0.0, 1.0, _out))
	if _out <= 0.0:
		_target = null
		set_process(false)


func _cars() -> Array:
	return _car.get_tree().get_nodes_in_group(TrackWear.GROUP)


## The car nearest to `me` among `nodes`, staying with `now` unless another is
## a good deal nearer. Null if it's alone.
static func nearest(me: Car, nodes: Array, now: Car) -> Car:
	var best: Car
	var least := INF
	for node in nodes:
		var other := node as Car
		if other == null or other == me or other.truck_body or not other.is_inside_tree():
			continue
		var far := me.global_position.distance_to(other.global_position) * (DISTRACTION if other == now else 1.0)
		if far < least:
			least = far
			best = other
	return best


static func direction(me: Car, other: Car) -> Vector3:
	var off := me.global_basis.inverse() * (other.global_position - me.global_position)
	return off.normalized() if off.length() > 0.01 else Vector3.LEFT
