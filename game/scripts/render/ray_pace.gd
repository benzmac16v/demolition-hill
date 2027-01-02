# SPDX-License-Identifier: GPL-3.0-or-later
# Keeps ray traced lighting on Ultra at 60 frames a second: when the graphics
# card's frames get long (many cars close by), it sends fewer rays, a step at a
# time, and goes back to more once there has been room for a while.
#
# It goes by the card's own time rather than the time between frames: that one
# is never shorter than the monitor's, and a wait for the processor isn't
# something fewer rays would help.
class_name RayPace
extends RefCounted

## Steps, each on top of the last (common.gdshaderinc does them): FULL is
## Ultra's own half the rays, then a quarter for dull mirrors and what matt
## pixels are made of, then one smoothing run, then an eighth for bounced light.
const FULL := 1
const FEWEST := 4

## Milliseconds of the card's time a frame that are too long, and that leave room.
## Further apart than any one step saves, or it would go to and fro.
const LONG := 12.5
const ROOMY := 11.5
## One bad frame says little: the time is averaged over about this many seconds,
## and counts for no more than this many milliseconds.
const SMOOTHING := 0.15
const WORST := 25.0
## Seconds between steps down, and of room before a step up.
const DOWN_AFTER := 0.25
const UP_AFTER := 2.0

var step := FULL

var _average := 0.0
var _since_step := 0.0
var _roomy_for := 0.0


## Takes a frame's time on the card (milliseconds) and the seconds since the last
## one; returns the step to draw the next one with.
func next(card_time: float, seconds: float) -> int:
	if card_time <= 0.0 or seconds <= 0.0:
		return step  # not measured yet
	var time := minf(card_time, WORST)
	_average = time if _average == 0.0 else lerpf(_average, time, 1.0 - exp(-seconds / SMOOTHING))
	_since_step += seconds
	_roomy_for = _roomy_for + seconds if _average < ROOMY else 0.0
	if _average > LONG and _since_step >= DOWN_AFTER:
		_go(step + 1)
	elif _roomy_for >= UP_AFTER and _since_step >= UP_AFTER:
		_go(step - 1)
	return step


func _go(to: int) -> void:
	step = clampi(to, FULL, FEWEST)
	_since_step = 0.0
	_roomy_for = 0.0
