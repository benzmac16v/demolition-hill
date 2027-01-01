# SPDX-License-Identifier: GPL-3.0-or-later
# Graphics helpers: track coordinates used by the tyre-wear map, the sky
# panorama mapping that aims the moon, and per-preset render switches.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")
const FAIR_DRESSING := preload("res://scripts/track/fair_dressing.gd")


func _track() -> RaceTrack:
	var track := RaceTrack.new()
	spawn(track)
	return track


func test_track_coords_point_on_turn_returns_distance_and_lateral() -> void:
	# Arrange
	var track := _track()
	var distance := track.straight_length + PI * track.turn_radius * 0.5
	var point := track.point_at(distance, 4.0)

	# Act
	var coords := track.track_coords(point)

	# Assert
	assert_almost(coords.x, distance, "distance along the lap", 1e-3)
	assert_almost(coords.y, 4.0, "lateral offset", 1e-3)
	cleanup()


func test_track_coords_round_trips_points_around_the_lap() -> void:
	# Arrange
	var track := _track()
	var worst := 0.0

	# Act
	for i in 40:
		var distance := track.lap_length() * (i + 0.5) / 40.0
		var lateral := -8.0 + 16.0 * (i % 5) / 4.0
		var coords := track.track_coords(track.point_at(distance, lateral))
		worst = maxf(worst, absf(coords.x - distance) + absf(coords.y - lateral))

	# Assert
	assert_true(worst < 1e-2, "track_coords is not the inverse of point_at (error %f)" % worst)
	cleanup()


func test_wear_map_position_off_track_returns_invalid() -> void:
	# Arrange
	var track := _track()
	var outside := track.point_at(10.0, track.track_width)

	# Act
	var map := track.wear.map_position(track.to_global(outside))

	# Assert
	assert_true(map == Vector2(-1.0, -1.0), "a point beyond the wall mapped onto the wear map")
	cleanup()


func test_wear_map_position_track_centre_maps_to_map_centre_column() -> void:
	# Arrange
	var track := _track()
	var centre := track.point_at(track.lap_length() * 0.25, 0.0)

	# Act
	var map := track.wear.map_position(track.to_global(centre))

	# Assert
	assert_almost(map.x, TrackWear.SIZE.x * 0.5, "across the track", 0.5)
	assert_almost(map.y, TrackWear.SIZE.y * 0.25, "along the lap", 0.5)
	cleanup()


func test_where_asked_again_after_the_car_moved_returns_the_new_place() -> void:
	# Arrange
	var track := _track()
	var body := Node3D.new()
	spawn(body)
	body.global_position = track.to_global(track.point_at(10.0, 1.0))
	track.where(body)
	var same := track.where(body)

	# Act
	body.global_position = track.to_global(track.point_at(14.0, -2.0))
	var moved := track.where(body)

	# Assert
	assert_almost(same.x, 10.0, "asked twice in one place", 1e-3)
	assert_almost(moved.x, 14.0, "along the lap after moving", 1e-3)
	assert_almost(moved.y, -2.0, "across the track after moving", 1e-3)
	cleanup()


func test_wear_cars_taking_turns_marks_every_wheel_within_one_interval() -> void:
	# Arrange: cars standing on their wheels, more than there are turns
	var round_node: Node = preload("res://scenes/hill/hill_round.tscn").instantiate()
	round_node.bot_count = 5
	round_node.round_seed = 5
	spawn(round_node)
	await physics_frames(60)
	var wear: TrackWear = round_node.get_node("Track").wear
	wear.set_process(false)
	wear._last.clear()
	wear._turn = 0
	wear._sample_timer = 0.0
	var step := TrackWear.SAMPLE_INTERVAL / TrackWear.TURNS

	# Act
	wear._process(0.0)
	var after_one := wear._last.size()
	for i in TrackWear.TURNS - 1:
		wear._process(step * 1.01)

	# Assert
	var touching := 0
	for node in round_node.get_tree().get_nodes_in_group(TrackWear.GROUP):
		var vehicle := node as DHVehicle
		if vehicle == null:
			continue
		for wheel in TrackWear.WHEELS:
			var at := vehicle.get_wheel_contact_point(wheel)
			if vehicle.is_wheel_in_contact(wheel) and wear.map_position(at, vehicle).x >= 0.0:
				touching += 1
	assert_true(touching >= 12, "only %d wheels on the track" % touching)
	assert_true(after_one < touching, "every car had its turn at once")
	assert_true(wear._last.size() == touching, "%d of %d wheels marked" % [wear._last.size(), touching])
	cleanup()


func test_panorama_direction_horizon_centre_points_forward() -> void:
	# Arrange / Act
	var direction: Vector3 = FAIR_DRESSING.panorama_direction(Vector2(0.0, 0.5))

	# Assert
	assert_true(direction.is_equal_approx(Vector3(0.0, 0.0, -1.0)), "u=0, v=0.5 is not -Z: %s" % direction)


func test_panorama_direction_top_row_points_up() -> void:
	# Arrange / Act
	var direction: Vector3 = FAIR_DRESSING.panorama_direction(Vector2(0.3, 0.0))

	# Assert
	assert_true(direction.is_equal_approx(Vector3.UP), "v=0 is not straight up: %s" % direction)


func test_deck_preset_environment_drops_ssao_keeps_glow() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.set_quality(SETTINGS.Quality.DECK)
	var env := Environment.new()
	env.ssao_enabled = true
	env.glow_enabled = true

	# Act
	settings.apply_to_environment(env)

	# Assert
	assert_true(not env.ssao_enabled and env.glow_enabled, "deck preset effects wrong")
	settings.free()


func test_deck_preset_apply_uses_lite_paint_and_fewer_particles() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.set_quality(SETTINGS.Quality.DECK)

	# Act
	settings.apply()
	var lite := CarBodyBuilder.lite_paint
	var density := CarEffects.density
	settings.set_quality(SETTINGS.Quality.HIGH)
	settings.apply()

	# Assert
	assert_true(lite and density < 1.0, "deck preset kept full paint/particles")
	assert_true(not CarBodyBuilder.lite_paint and CarEffects.density == 1.0, "high preset did not restore full detail")
	settings.free()


func test_ground_textures_are_quick_to_draw() -> void:
	# Uncompressed, or without smaller copies for what's far off, one of these
	# can cost more than everything else in the picture.
	for folder in DirAccess.get_directories_at("res://assets/textures"):
		for file in DirAccess.get_files_at("res://assets/textures/" + folder):
			if not file.ends_with(".jpg.import"):  # the photographs
				continue
			var settings := ConfigFile.new()
			settings.load("res://assets/textures/%s/%s" % [folder, file])
			if settings.get_value("remap", "importer", "") != "texture":
				continue
			assert_true(settings.get_value("params", "compress/mode") == 2, "%s/%s isn't VRAM compressed" % [folder, file])
			assert_true(settings.get_value("params", "mipmaps/generate"), "%s/%s has no mipmaps" % [folder, file])
