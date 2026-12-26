# SPDX-License-Identifier: GPL-3.0-or-later
# The gamepad in the player's hands: crashes and the engine to feel, and
# steering by tilting it like a wheel.
#
# A gamepad plays one vibration at a time, so crash and engine are mixed here
# and sent together, a short piece at a time: if the game stops, so does it.
class_name PadFeel
extends RefCounted

const SEND_SECONDS := 0.08
const PIECE_SECONDS := 0.25
const IDLE_RPM := 700.0
const TOP_RPM := 5000.0
## The engine at its strongest, against 1 for the hardest crash.
const ENGINE_MOST := 0.3
## Tilting less than this (degrees) is holding it straight.
const TILT_SLACK := 2.0

## Whether motors may run at all. Not in tests and tools: a Steam Deck shakes in
## somebody's hands. Runs with a screen switch it off with DEMO_HILL_STILL=1.
static var may_shake := DisplayServer.get_name() != "headless" and OS.get_environment("DEMO_HILL_STILL").is_empty()

var _hit := 0.0
var _hit_left := 0.0
var _hit_seconds := 1.0
var _until_send := 0.0
var _time := 0.0
var _humming := false


func hit(hard: float) -> void:
	if hard < _hit_now():
		return
	_hit = hard
	_hit_seconds = 0.15 + 0.3 * hard
	_hit_left = _hit_seconds
	_until_send = 0.0


func _hit_now() -> float:
	return _hit if _hit_left > 0.0 else 0.0


## Every tick, with the engine's revs (0: not running) and the throttle.
func update(rpm: float, throttle: float, delta: float) -> void:
	if not may_shake:
		return
	_time += delta
	_hit_left -= delta
	_until_send -= delta
	if _until_send > 0.0:
		return
	_until_send = SEND_SECONDS
	var engine := engine_level(rpm, throttle, _time) * Settings.engine_vibration
	var mixed := mix(_hit_now(), engine) * Settings.vibration
	if not InputSetup.using_pad or mixed.length() < 0.01:
		if _humming:
			stop()
		return
	_humming = true
	for pad in Input.get_connected_joypads():
		Input.start_joy_vibration(pad, mixed.x, mixed.y, PIECE_SECONDS)


func stop() -> void:
	_humming = false
	if not may_shake:
		return
	for pad in Input.get_connected_joypads():
		Input.stop_joy_vibration(pad)


## (light motor, heavy motor). The engine is only on the light one, but for
## a trace: the heavy one is for crashes.
static func mix(crash: float, engine: float) -> Vector2:
	return Vector2(clampf(maxf(crash * 0.6, engine), 0.0, 1.0), clampf(maxf(crash, engine * 0.35), 0.0, 1.0))


## 0-ENGINE_MOST: a lumpy idle that smooths out and grows with the revs, and
## more of it under load.
static func engine_level(rpm: float, throttle: float, time: float) -> float:
	if rpm < 100.0:
		return 0.0
	var revs := clampf((rpm - IDLE_RPM) / (TOP_RPM - IDLE_RPM), 0.0, 1.0)
	var lope := 1.0 + 0.5 * sin(time * 17.0) * (1.0 - smoothstep(0.0, 0.25, revs))
	return ENGINE_MOST * lerpf(0.2, 1.0, revs) * lerpf(0.6, 1.0, clampf(throttle, 0.0, 1.0)) * lope


# --- Tilt ---------------------------------------------------------------------------

## Switches the motion sensors of every gamepad there is on or off.
static func sense(on: bool) -> void:
	for pad in Input.get_connected_joypads():
		if Input.has_joy_motion_sensors(pad) and Input.is_joy_motion_sensors_enabled(pad) != on:
			Input.set_joy_motion_sensors_enabled(pad, on)


## How gravity pulls on the gamepad that's being tilted; zero if none tells.
static func gravity() -> Vector3:
	for pad in Input.get_connected_joypads():
		var pull := Input.get_joy_gravity(pad)
		if pull.length() > 1.0:
			return pull
	return Vector3.ZERO


## Degrees the right side is lower than the left. It goes by which way is
## down, so it's the same flat on a lap or upright, and it never drifts.
static func tilt(pull: Vector3) -> float:
	return rad_to_deg(asin(clampf(pull.x / pull.length(), -1.0, 1.0))) if pull.length() > 1.0 else 0.0


## Steering, -1 to 1, for a tilt, with full lock at `full` degrees.
static func tilt_steer(degrees: float, full: float) -> float:
	return signf(degrees) * clampf((absf(degrees) - TILT_SLACK) / maxf(full - TILT_SLACK, 1.0), 0.0, 1.0)
