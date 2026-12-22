# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/test_base.gd"

const DT := 1.0 / 120.0
const MINUTES := 8.0


func _simulate(seed_value: int, personality: TruckBehavior.Personality) -> Dictionary:
	var b := TruckBehavior.new(seed_value, personality, 11.0, 3.5)
	var lo := INF
	var hi := -INF
	var max_rise := 0.0
	var max_fall := 0.0
	var max_lat := 0.0
	var speed_sum := 0.0
	var steps := int(MINUTES * 60.0 / DT)
	var previous := b.target_speed
	for i in steps:
		b.step(DT)
		lo = minf(lo, b.target_speed)
		hi = maxf(hi, b.target_speed)
		max_rise = maxf(max_rise, (b.target_speed - previous) / DT)
		max_fall = maxf(max_fall, (previous - b.target_speed) / DT)
		max_lat = maxf(max_lat, absf(b.lateral_offset))
		speed_sum += b.target_speed
		previous = b.target_speed
	return {"lo": lo, "hi": hi, "rise": max_rise, "fall": max_fall, "lat": max_lat,
		"mean": speed_sum / steps, "events": b.events_started, "gap": b.shortest_gap}


func test_truck_speed_stays_within_bounds_for_every_personality() -> void:
	for p in TruckBehavior.Personality.values():
		for s in [1, 2, 3]:
			var r := _simulate(s, p)
			assert_true(r.lo >= 11.0 * TruckBehavior.MIN_SPEED_FACTOR - 1e-3, "p%d s%d speed %.2f too low" % [p, s, r.lo])
			assert_true(r.hi <= 11.0 * TruckBehavior.MAX_SPEED_FACTOR + 1e-3, "p%d s%d speed %.2f too high" % [p, s, r.hi])


func test_truck_speed_changes_respect_acceleration_limits() -> void:
	for p in TruckBehavior.Personality.values():
		var r := _simulate(4, p)
		assert_true(r.rise <= TruckBehavior.MAX_ACCEL + 1e-3, "p%d accel %.2f over limit" % [p, r.rise])
		assert_true(r.fall <= TruckBehavior.MAX_DECEL + 1e-3, "p%d decel %.2f over limit" % [p, r.fall])


func test_truck_is_inconsistent_but_averages_near_base_speed() -> void:
	for p in TruckBehavior.Personality.values():
		var r := _simulate(5, p)
		assert_true(r.hi - r.lo > 1.5, "p%d speed barely varies (%.2f..%.2f)" % [p, r.lo, r.hi])
		assert_true(absf(r.mean - 11.0) < 1.5, "p%d mean speed %.2f far from base" % [p, r.mean])


func test_truck_lateral_offset_stays_on_track() -> void:
	for p in TruckBehavior.Personality.values():
		var r := _simulate(6, p)
		assert_true(r.lat <= 3.5 + 1e-3, "p%d lateral %.2f m beyond limit" % [p, r.lat])


func test_truck_events_happen_but_never_back_to_back() -> void:
	for p in TruckBehavior.Personality.values():
		var r := _simulate(7, p)
		var gap: float = TruckBehavior.PROFILES[p]["event_gap"]
		assert_true(r.events >= 5, "p%d only %d events in %d min" % [p, r.events, MINUTES])
		assert_true(r.gap >= gap * TruckBehavior.MIN_GAP_FRACTION - DT, "p%d events %.2f s apart" % [p, r.gap])


func test_truck_behavior_same_seed_is_deterministic() -> void:
	var a := TruckBehavior.new(42, TruckBehavior.Personality.TWITCHY)
	var b := TruckBehavior.new(42, TruckBehavior.Personality.TWITCHY)

	for i in 6000:
		a.step(DT)
		b.step(DT)

	assert_almost(a.target_speed, b.target_speed, "same seed should give same speed")
	assert_almost(a.lateral_offset, b.lateral_offset, "same seed should give same line")
