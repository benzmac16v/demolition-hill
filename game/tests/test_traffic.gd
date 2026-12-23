# SPDX-License-Identifier: GPL-3.0-or-later
# What bots make of the cars around them: lanes, following and queuing.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")

var _round: Node
var _track: RaceTrack


## Two parked cars on a straight: car 0 is "us", car 1 is `ahead` metres up
## the track and `right` metres to our right. Returns our Traffic, updated.
func _traffic(ahead: float, right: float, other_speed := 0.0, my_speed := 12.0) -> Traffic:
	_round = HILL_ROUND.instantiate()
	_round.bot_count = 1
	spawn(_round)
	await physics_frames(2)
	_track = _round.get_node("Track")
	var placed := [[_round.cars[0], 220.0, 0.0, my_speed], [_round.cars[1], 220.0 + ahead, right, other_speed]]
	for p in placed:
		var xform := _track.transform_at(p[1], p[2]).translated(Vector3.UP * 0.7)
		p[0].global_transform = xform
		p[0].linear_velocity = -xform.basis.z * float(p[3])
	await physics_frames(2)  # the cars measure their own speed
	var traffic := Traffic.new(_round.cars[0], _track, _round.rig.trailer)
	traffic.update(1.0)
	return traffic


func test_follows_instead_of_hitting_the_car_in_front() -> void:
	var traffic: Traffic = await _traffic(9.0, 0.0, 6.0)

	var speed := traffic.limit_speed(20.0)

	assert_true(speed < 11.0, "still doing %.1f m/s into a car at 6 m/s" % speed)
	assert_true(speed >= 6.0, "backed off too far: %.1f m/s" % speed)
	_round.free()


func test_ignores_the_speed_of_a_car_in_another_lane() -> void:
	var traffic: Traffic = await _traffic(9.0, 4.0, 6.0)

	assert_true(is_equal_approx(traffic.limit_speed(20.0), 20.0), "slowed for a car 4 m to the side")
	_round.free()


func test_picks_a_lane_round_a_wreck() -> void:
	var traffic: Traffic = await _traffic(20.0, 0.0)

	var lane := traffic.pick_lane(0.0)

	assert_true(absf(lane) >= 2.4, "lane %.1f runs into the wreck" % lane)
	_round.free()


func test_keeps_its_lane_on_an_empty_track() -> void:
	var traffic: Traffic = await _traffic(150.0, 0.0)

	assert_true(absf(traffic.pick_lane(0.0)) < 0.1, "left its lane for nothing")
	_round.free()


func test_does_not_turn_into_a_car_alongside() -> void:
	var traffic: Traffic = await _traffic(0.5, 2.5, 12.0)

	assert_true(traffic.guard_steer(0.5) < 0.1, "steered into the car on the right")
	assert_true(is_equal_approx(traffic.guard_steer(-0.5), -0.5), "can't steer away from it")
	_round.free()


func test_a_car_we_mean_to_hit_is_left_out() -> void:
	var traffic: Traffic = await _traffic(9.0, 0.0, 6.0)
	traffic.ignored = [_round.cars[1]]

	traffic.update(1.0)

	assert_true(is_equal_approx(traffic.limit_speed(20.0), 20.0), "still avoiding the target")
	_round.free()
