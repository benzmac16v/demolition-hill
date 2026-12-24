# SPDX-License-Identifier: GPL-3.0-or-later
# Makes sure every event ends. Left alone, a hill nobody can hold or two
# survivors tapping each other could go on for ever, so late in a round the
# officials hurry it along: a shorter ride wins the hill, and derby cars have
# to hit more often. At the limit it's over, and whoever leads has won.
#
# Everything follows from how long the round has been running, so a network
# client can show it from its own clock.
class_name RoundClock
extends RefCounted

## Closing time begins, and is at its strictest a while later.
const CLOSING := 240.0
const STRICTEST := 390.0
const LIMIT := 480.0
## Laps on the trailer it takes to win: at first, and at its strictest.
const FULL_RIDE := 1.0
const SHORTEST_RIDE := 0.25
## Seconds a derby car has between hits: at first, and at its strictest.
const HIT_SECONDS := 60.0
const SHORTEST_HIT_SECONDS := 20.0


static func is_closing(elapsed: float) -> bool:
	return elapsed >= CLOSING


static func is_over(elapsed: float) -> bool:
	return elapsed >= LIMIT


static func seconds_left(elapsed: float) -> float:
	return maxf(LIMIT - elapsed, 0.0)


static func ride_needed(elapsed: float) -> float:
	return lerpf(FULL_RIDE, SHORTEST_RIDE, _strictness(elapsed))


static func hit_seconds(elapsed: float) -> float:
	return lerpf(HIT_SECONDS, SHORTEST_HIT_SECONDS, _strictness(elapsed))


static func _strictness(elapsed: float) -> float:
	return clampf((elapsed - CLOSING) / (STRICTEST - CLOSING), 0.0, 1.0)
