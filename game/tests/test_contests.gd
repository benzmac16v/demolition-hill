# SPDX-License-Identifier: GPL-3.0-or-later
# The race and the demo derby as rounds: who starts where, what the bots do,
# and how each one ends.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const TICKS_PER_SECOND := 120


func _round(contest: int, bots: int, layout := 0) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = bots
	round_node.round_seed = 5
	Game.round_config = TrackCatalog.pack({"contest": contest, "layout": layout})
	spawn(round_node)
	Game.round_config = {}
	return round_node


func _wreck(car: Car) -> void:
	var state := car.get_damage_state()
	state[Car.Zone.ENGINE] = 0
	car.set_damage_state(state)


func test_race_lines_up_behind_the_start_line_without_a_truck() -> void:
	for layout in RaceTrack.CIRCUIT_NAMES.size():
		# Act
		var round_node := _round(HILL.Contest.RACE, 7, layout)
		var track: RaceTrack = round_node.get_node("Track")

		# Assert
		assert_true(round_node.rig == null, "a truck in the race")
		for car in round_node.cars:
			var fraction := track.lap_fraction(car.global_position, car)
			assert_true(fraction > 0.85, "%s: car starts %.0f%% round" % [RaceTrack.LAYOUT_NAMES[layout], fraction * 100.0])
		round_node.free()


func test_race_bots_get_round_the_track() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.RACE, 4)

	# Act
	await physics_frames(45 * TICKS_PER_SECOND)

	# Assert
	var round_once := 0
	for id in range(1, 5):
		if round_node.race.progress(id) * round_node.race.laps >= 1.0:
			round_once += 1
	assert_true(round_once >= 3, "only %d of 4 bots finished a lap in 45 s" % round_once)
	round_node.free()


func test_race_finish_places_cars_in_the_order_they_come_home() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.RACE, 2)
	round_node.phase = round_node.Phase.RACING
	round_node.race.update(0.1, PackedInt32Array([1, 1, 1]), PackedFloat64Array([1.0, 5.1, 2.0]))

	# Act
	round_node.race.update(0.1, PackedInt32Array([1, 0, 1]), PackedFloat64Array([5.1, 5.2, 2.0]))

	# Assert
	assert_true(round_node.placed() == [1, 0], "placed %s" % [round_node.placed()])
	assert_true(round_node.winner() == 1 and round_node.second() == 0, "wrong winner")
	round_node.free()


func test_derby_starts_everyone_facing_the_middle_of_the_arena() -> void:
	# Act
	var round_node := _round(HILL.Contest.DERBY, 15)
	var track: RaceTrack = round_node.get_node("Track")

	# Assert
	assert_true(track.layout == RaceTrack.Layout.ARENA, "not in the arena")
	for car in round_node.cars:
		var ahead := track.track_coords(track.to_local(car.global_position - car.global_basis.z * 3.0)).y
		var here := track.track_coords(track.to_local(car.global_position)).y
		assert_true(ahead < here - 2.0, "car faces the wall")
	for a in round_node.cars:
		for b in round_node.cars:
			assert_true(a == b or a.global_position.distance_to(b.global_position) > 5.0, "cars start on top of each other")
	round_node.free()


func test_derby_last_car_running_wins() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 2)
	await physics_frames(4 * TICKS_PER_SECOND)

	# Act
	_wreck(round_node.cars[2])
	await physics_frames(2)
	var before: bool = round_node.is_finished()
	_wreck(round_node.cars[0])
	await physics_frames(2)

	# Assert
	assert_true(not before, "ended with two cars running")
	assert_true(round_node.is_finished() and round_node.winner() == 1, "winner %d" % round_node.winner())
	assert_true(round_node.placed() == [1, 0, 2], "placed %s" % [round_node.placed()])
	round_node.free()


func test_derby_bots_hit_each_other() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 5)

	# Act
	await physics_frames(60 * TICKS_PER_SECOND)

	# Assert
	var bruised := 0
	for id in range(1, 6):
		var worst := 100.0
		for zone in [Car.Zone.FRONT, Car.Zone.REAR, Car.Zone.LEFT, Car.Zone.RIGHT]:
			worst = minf(worst, round_node.cars[id].get_zone_health(zone))
		bruised += 1 if worst < 90.0 else 0
	assert_true(bruised >= 4, "only %d of 5 bots have a dent after a minute" % bruised)
	round_node.free()


func test_derby_reset_rights_a_car_on_its_roof_where_it_lies() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 0)
	await physics_frames(4 * TICKS_PER_SECOND)
	var car: Car = round_node.player
	car.global_transform = Transform3D(Basis(Vector3.FORWARD, PI), Vector3(2.0, 1.2, 3.0))
	await physics_frames(3 * TICKS_PER_SECOND)

	# Act
	round_node.respawn_car(car)
	await physics_frames(2 * TICKS_PER_SECOND)

	# Assert
	assert_true(car.global_basis.y.y > 0.9, "still on its roof")
	assert_true(Vector2(car.global_position.x - 2.0, car.global_position.z - 3.0).length() < 4.0, "moved to %s" % car.global_position)
	round_node.free()


func test_derby_reset_rights_a_car_on_its_side_with_its_wheels_on_the_wall() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 0)
	await physics_frames(4 * TICKS_PER_SECOND)
	var track: RaceTrack = round_node.get_node("Track")
	var car: Car = round_node.player
	var place := track.transform_at(20.0, track.track_width * 0.5 - 0.5)
	var up := -place.basis.x
	car.global_transform = Transform3D(Basis(up.cross(place.basis.z), up, place.basis.z), place.origin + Vector3.UP * 1.0)
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	var touching := 0
	for i in 2 * TICKS_PER_SECOND:
		await tree.physics_frame
		touching = range(4).filter(func(wheel): return car.is_wheel_in_contact(wheel)).size()
		if touching >= 3 and car.linear_velocity.length() < 2.0:
			break
	assert_true(touching >= 3 and car.global_basis.y.y < 0.5, "setup: %d wheels touch, up %.2f" % [touching, car.global_basis.y.y])

	# Act
	round_node.respawn_car(car)
	await physics_frames(2)

	# Assert
	assert_true(car.global_basis.y.y > 0.9, "left on its side (up %.2f)" % car.global_basis.y.y)
	round_node.free()


func test_derby_reset_leaves_a_car_on_its_wheels_alone() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 0)
	await physics_frames(4 * TICKS_PER_SECOND)
	var car: Car = round_node.player
	var before := car.global_position

	# Act
	round_node.respawn_car(car)
	await physics_frames(2)

	# Assert
	assert_true(car.global_position.distance_to(before) < 0.1, "moved a car that was fine")
	round_node.free()


func test_wrecked_player_watches_somebody_still_running() -> void:
	# Arrange
	var round_node := _round(HILL.Contest.DERBY, 3)
	await physics_frames(2)

	# Act
	_wreck(round_node.player)
	await tree.process_frame
	await tree.process_frame

	# Assert
	assert_true(round_node.get_node("ChaseCamera").target != round_node.player, "still watching the wreck")
	round_node.free()


func test_derby_camera_stays_inside_the_fence() -> void:
	# Arrange: boot against the wall.
	var round_node := _round(HILL.Contest.DERBY, 0)
	var track: RaceTrack = round_node.get_node("Track")
	var car: Car = round_node.player
	car.freeze = true
	var place := track.transform_at(20.0, 10.0)
	car.global_transform = Transform3D(Basis.looking_at(-place.basis.x, Vector3.UP), place.origin + Vector3.UP * 0.7)

	# Act
	for i in 240:
		await tree.process_frame

	# Assert
	var camera: Camera3D = round_node.get_node("ChaseCamera")
	var lateral := track.track_coords(track.to_local(camera.global_position)).y
	assert_true(lateral < track.track_width * 0.5, "camera %.1f m out, behind the fence" % lateral)
	assert_true(camera.global_position.y > 3.0, "camera inside the car")
	round_node.free()


func test_long_tracks_get_a_shorter_race() -> void:
	for layout in TrackCatalog.our_long_ones():
		var round_node := _round(HILL.Contest.RACE, 3, layout)
		var far: float = round_node.race.laps * round_node.get_node("Track").lap_length()
		assert_true(far > 2700.0 and far < 4300.0, "%s: a race of %.0f m" % [TrackCatalog.name_of(layout), far])
		round_node.elapsed = RoundClock.CLOSING + 1.0
		round_node.phase = round_node.Phase.RACING
		assert_true(not round_node.is_closing(), "closing time in the middle of a long race")
		round_node.free()
	assert_true(RaceRules.laps_for(400.0) == RaceRules.LAPS, "%d laps of the oval" % RaceRules.laps_for(400.0))


func test_hill_on_a_long_track_starts_near_the_truck_and_takes_part_of_a_lap() -> void:
	for layout in TrackCatalog.our_long_ones():
		# Act
		var round_node := _round(HILL.Contest.HILL, 15, layout)
		var title := TrackCatalog.name_of(layout)
		var lap: float = round_node.get_node("Track").lap_length()

		# Assert
		for i in round_node.cars.size():
			var behind: float = (round_node.truck_lap_total() - round_node._car_laps[i].get_total()) * lap
			assert_true(behind > 300.0 and behind < 450.0, "%s: car %d starts %.0f m behind the truck" % [title, i, behind])
			assert_true(not round_node.is_lapped(i), "%s: car %d starts a lap down" % [title, i])
		assert_almost(round_node.rules.hold_laps * lap, HILL.LONG_RIDE, "%s: metres to ride" % title, 1.0)
		round_node.free()


func test_hill_on_the_oval_still_takes_a_whole_lap() -> void:
	var round_node := _round(HILL.Contest.HILL, 1)
	assert_almost(round_node.rules.hold_laps, 1.0, "laps to ride", 1e-6)
	round_node.free()
