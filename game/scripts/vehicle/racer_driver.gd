# SPDX-License-Identifier: GPL-3.0-or-later
# Bot for a plain race: laps as fast as it dares, in wide, clipping the inside
# and out wide again, round the cars it catches.
# Stuck behind one for too long, it leans on them.
extends "res://scripts/vehicle/bot_base.gd"

const TOP_SPEED := 45.0
const COOL_DOWN_SPEED := 9.0

## Share of the usual cornering grip this driver uses: the difference between
## a quick one and a slow one.
var skill := 1.0
## 0..1: how soon it loses patience behind a slower car.
var aggression := 0.5
## Over the line: out of everyone's way at a gentle pace.
var finished := false
var _held_up_for := 0.0
## In an arcade race: the crates, and which car this is.
var arcade: ArcadeRace
var id := 0
const NITRO_SPEED := 58.0


func _physics_process(tick: float) -> void:
	var delta := _time_to_think(tick)
	if delta <= 0.0:
		return
	if track == null or not _fit_to_drive(delta):
		return
	_traffic.update(delta)
	if arcade != null and arcade.has(id, ArcadeRace.Effect.SPIN):
		state = "spun out"
		_car.set_driver_input(0.0, 0.0, 0.0, false)
		return
	if _unstick(delta) or (not finished and _picks_a_fight()):
		return
	var here := track.where(_car).x
	# Where the line will be by the time the car can get to it.
	var soon := here + _car.get_forward_speed() * 0.7
	var line := racing_line(soon)
	var top := TOP_SPEED
	if arcade != null:
		line = arcade.bot_lane(id, here, line)
		if arcade.has(id, ArcadeRace.Effect.NITRO):
			top = NITRO_SPEED
	if mood != null:
		line = mood.covers(line, _traffic, track)
	var lane := _traffic.pick_lane(line)
	var desired := minf(_corner_limit(here, lane, _open_line(here, lane)) * skill, top)
	state = "race"
	if finished:
		state = "cool down"
		desired = minf(desired, COOL_DOWN_SPEED)
	elif _barging_left <= 0.0 and _traffic.limit_speed(desired) < desired - 3.0 and _car.get_forward_speed() > 4.0:
		_held_up_for += delta
		if _held_up_for > lerpf(7.0, 2.0, aggression) * (mood.who.patience if mood != null else 1.0):
			_held_up_for = 0.0
			_barging_left = 1.5
	else:
		_held_up_for = maxf(_held_up_for - delta, 0.0)
	_drive_to(_lane_point(here, lane), desired)


func _may_dawdle() -> bool:
	return finished
