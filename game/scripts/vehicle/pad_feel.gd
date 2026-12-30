# SPDX-License-Identifier: GPL-3.0-or-later
# The gamepad in the player's hands: crashes, the engine, the tires and the
# ground to feel, and steering by tilting it like a wheel.
#
# A gamepad plays one vibration at a time, so crash and engine are mixed here
# and sent together, a short piece at a time: if the game stops, so does it.
# A game can only say how hard the motors shake, not how fast, so the engine
# is felt as beats, and the revs are in how quickly they come.
class_name PadFeel
extends RefCounted

const SEND_SECONDS := 0.08
const PIECE_SECONDS := 0.25
const IDLE_RPM := 700.0
const TOP_RPM := 5000.0  # an engine with another redline is scaled to this one
## The engine at its strongest, against 1 for the hardest crash.
const ENGINE_MOST := 0.6
## Beats a second at idle and at the redline. Faster ones run together.
const BEATS := [3.5, 13.0]
## How much of a beat is the thump, and what's left of it in between.
const THUMP := 0.45
const LULL := 0.25
## On the limiter: short kicks of both motors with nothing in between.
const REDLINE := 4850.0
const OFF_REDLINE := 4650.0
const KICKS := 9.0
const KICK := 0.4
## Tires letting go: a tremble of the light motor, from just before they grip
## best to when they only slide (DHVehicle.get_wheel_slide), and how strong.
const SCRUB_SLIDE := Vector2(0.9, 2.5)
const SCRUB := Vector2(0.1, 0.35)
## Ruts and holes: a knock of the heavy one, from how fast a spring is squashed
## (m/s), at most this hard, and gone in this many seconds.
const BUMP_SPEED := Vector2(0.45, 2.2)
const BUMP_MOST := 0.45
const BUMP_SECONDS := 0.12
## Tilting less than this (degrees) is holding it straight.
const TILT_SLACK := 2.0

## Whether motors may run at all. Not in tests and tools: a Steam Deck shakes in
## somebody's hands. Runs with a screen switch it off with DEMO_HILL_STILL=1.
static var may_shake := DisplayServer.get_name() != "headless" and OS.get_environment("DEMO_HILL_STILL").is_empty()

## What the motors were last told, (light, heavy), if they may run or not.
var sent := Vector2.ZERO
var _hit := 0.0
var _hit_left := 0.0
var _hit_seconds := 1.0
var _until_send := 0.0
var _humming := false
## Where in the engine's beat we are, 0-1.
var _beat := 0.0
var _thumping := false
var _redlining := false
var _scrub := 0.0
var _bump := 0.0


func hit(hard: float) -> void:
	if hard < _hit_now():
		return
	_hit = hard
	_hit_seconds = 0.15 + 0.3 * hard
	_hit_left = _hit_seconds
	_until_send = 0.0


## What the tires and springs are doing, every tick: how far past their best the
## tires are and how fast the hardest hit spring is being squashed.
func feel_road(slide: float, squashed: float, delta: float) -> void:
	_scrub = scrub_level(slide)
	var knock := bump_level(squashed)
	if knock > _bump + 0.05:
		_until_send = 0.0
	_bump = maxf(knock, _bump - BUMP_MOST * delta / BUMP_SECONDS)


static func scrub_level(slide: float) -> float:
	return lerpf(SCRUB.x, SCRUB.y, clampf(inverse_lerp(SCRUB_SLIDE.x, SCRUB_SLIDE.y, slide), 0.0, 1.0)) if slide > SCRUB_SLIDE.x else 0.0


static func bump_level(squashed: float) -> float:
	return BUMP_MOST * clampf(inverse_lerp(BUMP_SPEED.x, BUMP_SPEED.y, squashed), 0.0, 1.0)


func _hit_now() -> float:
	return _hit if _hit_left > 0.0 else 0.0


## Every tick, with the engine's revs (0: not running), the throttle and where
## this engine's redline is.
func update(revs: float, throttle: float, delta: float, redline := TOP_RPM) -> void:
	var rpm := revs * TOP_RPM / redline
	_hit_left -= delta
	_until_send -= delta
	_redlining = rpm > (OFF_REDLINE if _redlining else REDLINE)
	_beat = fposmod(_beat + beats(rpm, _redlining) * delta, 1.0)
	var thump := _beat < (KICK if _redlining else THUMP)
	if _until_send > 0.0 and thump == _thumping:
		return
	_thumping = thump
	_until_send = SEND_SECONDS
	var mixed: Vector2
	if _redlining:
		mixed = mix(_hit_now(), 0.0, kick(Settings.engine_vibration) if thump else 0.0)
	else:
		var engine := engine_level(rpm, throttle) * (1.0 if thump else LULL)
		mixed = mix(_hit_now(), engine * Settings.engine_vibration)
	mixed = mixed.max(Vector2(_scrub, _bump)) * Settings.vibration
	sent = mixed
	if not may_shake or not InputSetup.using_pad or mixed.length() < 0.01:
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
## a trace: the heavy one is for crashes, and for kicks off the limiter.
static func mix(crash: float, engine: float, limiter := 0.0) -> Vector2:
	return Vector2(clampf(maxf(maxf(crash * 0.6, engine), limiter), 0.0, 1.0), clampf(maxf(maxf(crash, engine * 0.35), limiter), 0.0, 1.0))


## 0-ENGINE_MOST: how hard the engine thumps. It grows with the revs, and
## there's more of it under load.
static func engine_level(rpm: float, throttle: float) -> float:
	return ENGINE_MOST * lerpf(0.35, 1.0, _revs(rpm)) * lerpf(0.65, 1.0, clampf(throttle, 0.0, 1.0)) if rpm >= 100.0 else 0.0


static func beats(rpm: float, redlining := false) -> float:
	return KICKS if redlining else lerpf(BEATS[0], BEATS[1], _revs(rpm))


## A kick off the limiter, for the player's setting: hard even at half.
static func kick(setting: float) -> float:
	return sqrt(setting)


static func _revs(rpm: float) -> float:
	return clampf((rpm - IDLE_RPM) / (TOP_RPM - IDLE_RPM), 0.0, 1.0)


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
