# SPDX-License-Identifier: GPL-3.0-or-later
# Where a head that isn't following anything looks, as the shaders work it out
# (shaders/include/glance.gdshaderinc): a look somewhere and a while there,
# then another. This is the same sum again so that it can be tested; a shader
# can't be. Keep the two alike.
class_name Glance
extends RefCounted

## Seconds someone looks one way, the least and the most patient.
const STAYS := [2.4, 6.5]
## A turn takes this long, and this much longer for every radian.
const TURN_SECONDS := 0.35
const SECONDS_A_RADIAN := 0.45


static func _pick(person: float, n: float) -> float:
	return fposmod(sin(person * 91.7 + n * 17.3) * 4375.85, 1.0)


## Where `person` looks on their `turn`th look: -1 to 1, oftener near the middle.
static func to(person: float, turn: float, what: float) -> float:
	var far := _pick(person + fposmod(turn, 977.0) * 0.00113, 18.0 + what) * 2.0 - 1.0
	return far * absf(far)


## Radians off straight ahead at `time`, `most` either way. `person` tells one
## from another, `what` one thing that's looked with from another.
static func at(time: float, person: float, what: float, most: float) -> float:
	var pace := lerpf(STAYS[0], STAYS[1], _pick(person, 17.0 + what))
	var when := time / pace + _pick(person, 19.0 + what) * 64.0
	var from := to(person, floorf(when), what) * most
	var next := to(person, floorf(when) + 1.0, what) * most
	var f := clampf(fposmod(when, 1.0) * pace / (TURN_SECONDS + SECONDS_A_RADIAN * absf(next - from)), 0.0, 1.0)
	return lerpf(from, next, f * f * f * (f * (f * 6.0 - 15.0) + 10.0))
