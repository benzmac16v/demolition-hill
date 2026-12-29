# SPDX-License-Identifier: GPL-3.0-or-later
# Every track layout: closed, walled in, banked, and driveable all the way.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const Layout := RaceTrack.Layout


func _track(layout: RaceTrack.Layout, paving := RaceTrack.Paving.DIRT) -> RaceTrack:
	var track := RaceTrack.new()
	track.layout = layout
	track.paving = paving
	spawn(track)
	return track


func test_every_layout_closes_into_a_lap() -> void:
	for layout in Layout.values():
		var track := _track(layout)
		var gap := track.point_at(track.lap_length() - 0.01).distance_to(track.point_at(0.0))

		assert_true(track.lap_length() > 100.0 and gap < 0.05, "%s: lap %.0f m, gap %.2f" % [RaceTrack.LAYOUT_NAMES[layout], track.lap_length(), gap])


func test_walls_never_stand_on_the_track() -> void:
	for layout in Layout.values():
		var track := _track(layout)
		await physics_frames(2)
		var space := track.get_world_3d().direct_space_state
		for step in int(track.lap_length() / 2.0):
			for lateral in [-6.0, 0.0, 6.0]:
				var from := track.point_at(step * 2.0, lateral) + Vector3.UP * 0.6
				var ahead := track.point_at(step * 2.0 + 2.0, lateral) + Vector3.UP * 0.6
				if from.distance_to(ahead) < 0.1:
					continue
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, ahead))
				assert_true(hit.is_empty(), "%s: %s across the track at %d m, %.0f across" % [
					RaceTrack.LAYOUT_NAMES[layout], hit.get("collider"), step * 2, lateral])
		cleanup()


func test_the_road_surface_is_where_point_at_says() -> void:
	for layout in Layout.values():
		var track := _track(layout, RaceTrack.Paving.PAVED)
		await physics_frames(2)
		var space := track.get_world_3d().direct_space_state
		var worst := 0.0
		for step in int(track.lap_length() / 3.0):
			for lateral in [-7.0, 0.0, 7.0]:
				var at := track.point_at(step * 3.0, lateral)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.9, at + Vector3.DOWN))
				worst = maxf(worst, absf(hit.position.y - at.y) if hit else INF)
		assert_true(worst < 0.04, "%s: surface %.2f m off" % [RaceTrack.LAYOUT_NAMES[layout], worst])
		cleanup()


func test_oval_turns_are_banked_and_faster_for_it() -> void:
	var track := _track(Layout.OVAL)
	var turn := track.straight_length - RaceTrack.RUN_UP + PI * track.turn_radius * 0.5

	assert_almost(rad_to_deg(track.path.bank(turn)), RaceTrack.BANKING_DEGREES[0], "banking", 0.1)
	assert_true(track.point_at(turn, 9.0).y > 2.0, "the outside isn't higher")
	assert_almost(track.point_at(0.0, 9.0).y, 0.0, "the start line is level", 0.01)
	assert_true(track.corner_speed_limit(turn, 0.0, 0.5) > sqrt(0.5 * 9.81 * track.turn_radius) * 1.05, "banking adds no speed")


func test_a_car_parks_on_the_banking() -> void:
	var track := _track(Layout.OVAL)
	var car: DHVehicle = preload("res://scenes/vehicles/sedan.tscn").instantiate()
	var turn := track.straight_length - RaceTrack.RUN_UP + PI * track.turn_radius * 0.5
	car.transform = track.transform_at(turn, 4.0).translated(Vector3.UP * 0.7)
	spawn(car)
	car.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(60)
	var from := car.global_position

	await physics_frames(240)

	assert_true(car.global_position.distance_to(from) < 0.4, "slid %.2f m down the banking" % car.global_position.distance_to(from))
	assert_true(car.global_basis.y.angle_to(track.transform_at(turn, 4.0).basis.y) < 0.06, "not standing square on it")


func test_a_car_dropped_crooked_on_the_banking_finds_its_wheels() -> void:
	# Arrange: leaning as far the wrong way as the track leans the right way.
	# Any lower and its sill starts inside the track, which throws it over.
	var track := _track(Layout.OVAL)
	var car: DHVehicle = preload("res://scenes/vehicles/sedan.tscn").instantiate()
	var turn := track.straight_length - RaceTrack.RUN_UP + PI * track.turn_radius * 0.5
	var xform := track.transform_at(turn, 0.0)
	xform.basis = xform.basis.rotated(Vector3.UP, PI)
	car.transform = Transform3D(xform.basis, xform.origin + Vector3.UP * 0.7)
	spawn(car)

	# Act
	await physics_frames(240)

	# Assert
	for wheel in 4:
		assert_true(car.is_wheel_in_contact(wheel), "wheel %d hangs under the surface" % wheel)


func test_a_car_keeps_its_place_over_the_crossing() -> void:
	# Arrange
	var track := _track(Layout.FIGURE_EIGHT)
	var car := Node3D.new()
	spawn(car)
	track.place(car, 2.0)

	# Act / Assert
	for step in 45:
		var d := 2.0 + step
		car.position = track.point_at(d, -5.0)
		assert_almost(track.where(car).x, d, "place on the lap", 0.05)


func test_scenery_keeps_off_every_layout() -> void:
	for layout in Layout.values():
		# Arrange / Act
		var root := Node3D.new()
		var track := RaceTrack.new()
		track.name = "Track"
		track.layout = layout
		root.add_child(track)
		var dressing := FairDressing.new()
		root.add_child(dressing)
		spawn(root)

		# Assert
		for node in dressing.get_children():
			if not (node.name.begins_with("Tower") or node.name.begins_with("Booth")):
				continue
			var at: Vector3 = node.position
			var off := absf(track.track_coords(at).y) - track.track_width * 0.5
			assert_true(off > 3.0 and not track.path.encloses(at), "%s: %s stands %.1f m from the track" % [RaceTrack.LAYOUT_NAMES[layout], node.name, off])
		var stand := track.stand()
		var along: Vector3 = stand.back.cross(Vector3.UP)
		for t in [-0.5, 0.0, 0.5]:
			for back in [0.0, 8.0]:
				var corner: Vector3 = stand.front + along * t * stand.length + stand.back * back
				var clear := absf(track.track_coords(corner).y) - track.track_width * 0.5
				assert_true(clear > 1.5, "%s: the stand is %.1f m from the track" % [RaceTrack.LAYOUT_NAMES[layout], clear])
		cleanup()


func test_the_rig_laps_the_figure_eight_and_the_road_course() -> void:
	for layout in [Layout.FIGURE_EIGHT, Layout.ROAD]:
		# Arrange
		Engine.get_main_loop().root.get_node("Game").round_config = {"layout": layout, "seed": 5}
		var round_node: Node = HILL_ROUND.instantiate()
		round_node.bot_count = 0
		spawn(round_node)
		Engine.get_main_loop().root.get_node("Game").round_config = {}
		var before: float = round_node.truck_lap_total()

		# Act
		await physics_frames(120 * 40)

		# Assert
		var laps: float = round_node.truck_lap_total() - before
		var recoveries: int = round_node.rig.truck.get_node("TruckDriver").recoveries
		assert_true(laps > 0.45 and recoveries == 0, "%s: %.2f laps in 40 s, %d recoveries" % [RaceTrack.LAYOUT_NAMES[layout], laps, recoveries])
		cleanup()
