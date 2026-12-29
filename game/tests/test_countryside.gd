# SPDX-License-Identifier: GPL-3.0-or-later
# The farmland round the fairground (see Countryside).
extends "res://tests/test_base.gd"


func _track_and_land(plenty := false) -> Array:
	var track: RaceTrack = RaceTrack.new()
	spawn(track)
	var land := Countryside.new()
	spawn(land)
	land.build(track, Conditions.look(Conditions.Daytime.DAY, Conditions.Weather.CLEAR), false, plenty)
	return [track, land]


func test_trees_stay_off_the_track_and_the_car_park() -> void:
	var made := _track_and_land()
	var track: RaceTrack = made[0]
	var roots: Array[Vector3] = made[1].planted
	assert_true(roots.size() > 500, "only %d trees" % roots.size())
	var bounds := track.bounds()
	var parking := Rect2(bounds.end.x, bounds.get_center().y - 55.0, 60.0, 90.0)
	for root in roots:
		assert_true(not bounds.grow(track.track_width * 0.5 + 15.0).has_point(Vector2(root.x, root.z)), "a tree at the track: %s" % root)
		assert_true(not parking.has_point(Vector2(root.x, root.z)), "a tree in the car park: %s" % root)
	cleanup()


func test_hills_start_flat_and_hide_the_horizon_all_round() -> void:
	var land: Countryside = _track_and_land()[1]
	for step in 36:
		var turn := TAU * step / 36.0
		assert_true(land.ground_at(turn, Countryside.HILLS_FROM).y <= 0.0, "a step where the hills start")
		var tallest := 0.0
		for out in range(100, 1500, 50):
			var at := land.ground_at(turn, out)
			tallest = maxf(tallest, rad_to_deg(atan2(at.y, Vector2(at.x, at.z).length())))
		assert_true(tallest > 1.5, "only %.1f degrees of hill toward %d" % [tallest, step * 10])
	cleanup()


func test_a_stronger_card_gets_more_trees() -> void:
	var few := (_track_and_land(false)[1] as Countryside).planted.size()
	cleanup()
	var many := (_track_and_land(true)[1] as Countryside).planted.size()
	cleanup()
	assert_true(many > few * 1.5, "%d and %d trees" % [few, many])
