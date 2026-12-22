# SPDX-License-Identifier: GPL-3.0-or-later
# A client's estimate of the host's physics tick, kept from the arrival times
# of its snapshots.
#
# The quickest arrivals of the last few seconds say how far apart the two
# clocks are; slower ones were only held up on the way. Looking back a few
# seconds and no more matters: whenever the host stutters its ticks fall
# behind for good, and an estimate that remembered better days would leave
# everything on the client frozen at the edge of its extrapolation.
#
# The tick handed out runs forward one per physics step and is only nudged
# toward the estimate, because several physics steps share a drawn frame and
# reading the wall clock in each would bunch their positions together.
class_name SnapshotClock
extends RefCounted

const TICK_MS := 1000.0 / 120.0
const WINDOW := 90             # snapshots: three seconds
const STALL_SAMPLES := 8       # this many late in a row is a new normal
const STALL_MS := 60.0
const JUMP_TICKS := 24.0       # further out than this, go straight there
const NUDGE := 0.05
const MAX_NUDGE := 0.25        # ticks per tick

var _samples := PackedFloat64Array()
var _offset := INF
var _late_run := 0
var _tick := 0.0


func is_ready() -> bool:
	return _offset != INF


## A snapshot stamped with the host's `host_tick` arrived at `now_ms`.
func add(host_tick: int, now_ms: float) -> void:
	var sample := now_ms - host_tick * TICK_MS
	var first := not is_ready()
	_late_run = _late_run + 1 if not first and sample > _offset + STALL_MS else 0
	_samples.append(sample)
	if _late_run >= STALL_SAMPLES:
		_samples = _samples.slice(_samples.size() - STALL_SAMPLES)
		_late_run = 0
	elif _samples.size() > WINDOW:
		_samples.remove_at(0)
	_offset = INF
	for s in _samples:
		_offset = minf(_offset, s)
	if first:
		_tick = estimate(now_ms)


## The newest host tick that could have reached us by `now_ms`.
func estimate(now_ms: float) -> float:
	return (now_ms - _offset) / TICK_MS


## Steps forward one physics tick and returns the smoothed host tick.
func advance(now_ms: float) -> float:
	_tick += 1.0
	var behind := estimate(now_ms) - _tick
	if absf(behind) > JUMP_TICKS:
		_tick += behind
	else:
		_tick += clampf(behind * NUDGE, -MAX_NUDGE, MAX_NUDGE)
	return _tick
