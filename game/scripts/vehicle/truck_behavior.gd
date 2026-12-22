# SPDX-License-Identifier: GPL-3.0-or-later
# How the truck driver "drives": a target speed and a lateral offset from the
# racing line that drift over time, plus occasional events (brake taps,
# surges, a lazy line). Deliberately inconsistent, like a real person, but
# rate-limited so the truck alone never flings cars off the trailer.
# Pure and seedable so it can be unit tested; truck_driver.gd turns it into
# throttle/brake/steering.
class_name TruckBehavior
extends RefCounted

enum Personality { CALM, TWITCHY, LEAD_FOOT }
enum Event { NONE, BRAKE_TAP, SURGE, LAZY_LINE }

const PROFILES := {
	Personality.CALM: {"speed_wobble": 0.10, "line_wobble": 1.5, "event_gap": 10.0, "strength": 0.7, "bias": 1.0},
	Personality.TWITCHY: {"speed_wobble": 0.18, "line_wobble": 2.5, "event_gap": 5.0, "strength": 1.0, "bias": 1.0},
	Personality.LEAD_FOOT: {"speed_wobble": 0.22, "line_wobble": 2.0, "event_gap": 7.0, "strength": 1.2, "bias": 1.06},
}

## Guardrails.
const MAX_ACCEL := 1.5       # m/s^2 the target speed may rise
const MAX_DECEL := 3.0       # m/s^2 (~0.3 g) it may fall, even during a brake tap
const MAX_LATERAL_RATE := 1.0  # m/s sideways drift
const MIN_SPEED_FACTOR := 0.6
const MAX_SPEED_FACTOR := 1.35
## Minimum quiet time between events, as a fraction of the profile's gap.
const MIN_GAP_FRACTION := 0.7

var personality: Personality
var base_speed: float
var max_lateral: float
var target_speed: float
var lateral_offset := 0.0
var event := Event.NONE
var events_started := 0
## Shortest quiet time seen between one event ending and the next starting.
var shortest_gap := INF

var _profile: Dictionary
var _rng := RandomNumberGenerator.new()
var _speed_noise := FastNoiseLite.new()
var _line_noise := FastNoiseLite.new()
var _time := 0.0
var _event_left := 0.0
var _event_scale := 0.0
var _event_side := 1.0
var _next_event_in := 0.0
var _quiet_for := 0.0


func _init(seed_value: int, personality_value: Personality, base_speed_mps := 11.0, max_lateral_m := 3.5) -> void:
	personality = personality_value
	base_speed = base_speed_mps
	max_lateral = max_lateral_m
	target_speed = base_speed
	_profile = PROFILES[personality]
	_rng.seed = seed_value
	_speed_noise.seed = seed_value
	_line_noise.seed = seed_value + 7919
	_speed_noise.frequency = 0.08
	_line_noise.frequency = 0.05
	_next_event_in = _event_gap()


static func random_personality(rng: RandomNumberGenerator) -> Personality:
	return rng.randi_range(0, Personality.size() - 1) as Personality


func step(dt: float) -> void:
	_time += dt
	_update_event(dt)

	var factor: float = 1.0 + _profile["speed_wobble"] * _speed_noise.get_noise_1d(_time)
	factor *= _profile["bias"]
	var lateral: float = _profile["line_wobble"] * _line_noise.get_noise_1d(_time)
	match event:
		Event.BRAKE_TAP:
			factor *= 1.0 - 0.35 * _event_scale
		Event.SURGE:
			factor *= 1.0 + 0.2 * _event_scale
		Event.LAZY_LINE:
			lateral += 2.0 * _event_scale * _event_side

	var desired := base_speed * clampf(factor, MIN_SPEED_FACTOR, MAX_SPEED_FACTOR)
	target_speed += clampf(desired - target_speed, -MAX_DECEL * dt, MAX_ACCEL * dt)
	var desired_lateral := clampf(lateral, -max_lateral, max_lateral)
	lateral_offset += clampf(desired_lateral - lateral_offset, -MAX_LATERAL_RATE * dt, MAX_LATERAL_RATE * dt)


func _update_event(dt: float) -> void:
	if event != Event.NONE:
		_event_left -= dt
		if _event_left <= 0.0:
			event = Event.NONE
			_quiet_for = 0.0
			_next_event_in = _event_gap()
		return
	_quiet_for += dt
	_next_event_in -= dt
	if _next_event_in > 0.0:
		return
	if events_started > 0:
		shortest_gap = minf(shortest_gap, _quiet_for)
	events_started += 1
	event = _rng.randi_range(Event.BRAKE_TAP, Event.LAZY_LINE) as Event
	_event_scale = _profile["strength"] * _rng.randf_range(0.6, 1.0)
	_event_side = 1.0 if _rng.randf() < 0.5 else -1.0
	match event:
		Event.BRAKE_TAP:
			_event_left = _rng.randf_range(0.6, 1.2)
		Event.SURGE:
			_event_left = _rng.randf_range(1.5, 2.5)
		Event.LAZY_LINE:
			_event_left = _rng.randf_range(2.0, 4.0)


func _event_gap() -> float:
	var gap: float = _profile["event_gap"]
	return gap * _rng.randf_range(MIN_GAP_FRACTION, MIN_GAP_FRACTION + 0.8)
