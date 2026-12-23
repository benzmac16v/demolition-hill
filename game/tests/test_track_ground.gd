# SPDX-License-Identifier: GPL-3.0-or-later
# The grip map under the track: groove, cushion, damp patches, infield.
extends "res://tests/test_base.gd"

const LOOSE := 0
const PACKED := 1
const DAMP := 2
const GRASS := 3


func _track() -> RaceTrack:
	var track := RaceTrack.new()
	spawn(track)
	return track


func test_grip_follows_what_the_track_looks_like() -> void:
	var track := _track()
	var ground := TrackGround.build(track)
	var counts := {}

	for d in range(0, 400, 4):
		for lateral in [-2.0, 8.5]:
			var surface := ground.get_surface(track.point_at(d, lateral))
			counts[[lateral, surface]] = counts.get([lateral, surface], 0) + 1

	assert_true(counts.get([-2.0, LOOSE], 0) == 0, "loose dirt in the middle of the groove")
	assert_true(counts.get([-2.0, PACKED], 0) > counts.get([-2.0, DAMP], 0), "the groove is mostly wet")
	assert_true(counts.get([-2.0, DAMP], 0) > 0, "no damp patches at all")
	assert_true(counts.get([8.5, LOOSE], 0) == 100, "the outside cushion isn't loose")
	assert_true(ground.get_surface(Vector3.ZERO) == GRASS, "the infield isn't grass")


func test_wheels_feel_the_map_under_the_real_track() -> void:
	var track := _track()
	var car: DHVehicle = preload("res://scenes/vehicles/sedan.tscn").instantiate()
	car.transform = track.transform_at(50.0, 7.4).translated(Vector3.UP * 0.7)
	spawn(car)

	await physics_frames(60)

	# Left wheels are nearer the groove than the right ones, but both are out
	# on the cushion here.
	assert_true(car.get_wheel_surface(1) == LOOSE, "outside wheel on surface %d" % car.get_wheel_surface(1))


func test_lap_fraction_is_exact_all_the_way_round_and_across() -> void:
	# Arrange
	var track := _track()

	# Act / Assert
	for step in 200:
		var expected := step / 200.0
		for lateral in [-6.0, 0.0, 6.0]:
			var fraction := track.lap_fraction(track.point_at(expected * track.lap_length(), lateral) + Vector3.UP)
			var off := absf(fposmod(fraction - expected + 0.5, 1.0) - 0.5) * track.lap_length()
			assert_true(off < 0.01, "%.2f m off at %.3f of a lap, %.0f m out" % [off, expected, lateral])
