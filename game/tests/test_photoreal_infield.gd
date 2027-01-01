# SPDX-License-Identifier: GPL-3.0-or-later
# What stands and is worn into the infield of the photoreal trial.
extends "res://tests/test_base.gd"



func _track(layout: int) -> RaceTrack:
	var track := RaceTrack.new()
	track.layout = layout as RaceTrack.Layout
	spawn(track)
	return track


func test_infield_things_on_every_layout_stand_well_behind_the_walls() -> void:
	for layout: int in RaceTrack.Layout.values():
		var track := _track(layout)
		var infield := PhotorealInfield.of(track)
		for title: String in infield.things:
			for place: Transform3D in infield.things[title]:
				# Trucks reach three metres from their middle.
				var reach := 3.2 if PhotorealInfield.PAINTS.has(title) else 0.0
				for end: float in [-reach, reach]:
					var spot := place * Vector3(0.0, 0.0, end)
					assert_true(track.infield_depth(Vector3(spot.x, 0.0, spot.z)) > 1.0, "layout %d: a %s only %.1f m from a wall" % [layout, title, track.infield_depth(spot)])


func test_infield_in_december_leaves_room_for_the_tree() -> void:
	for layout: int in RaceTrack.Layout.values():
		var track := _track(layout)
		var tree := ChristmasDressing.tree_place(track)
		for title: String in PhotorealInfield.PAINTS:
			for place: Transform3D in PhotorealInfield.of(track, true).things.get(title, []):
				assert_true(place.origin.distance_to(tree) > 6.0, "layout %d: a %s under the tree" % [layout, title])


func test_infield_furnished_has_nothing_to_hit() -> void:
	var fair: Node3D = spawn(Node3D.new())
	PhotorealInfield.of(_track(RaceTrack.Layout.OVAL)).furnish(fair, 1.0)
	assert_true(fair.get_child_count() > 5, "nothing stands there")
	assert_true(fair.find_children("*", "CollisionObject3D", true, false).is_empty(), "something's solid")


func test_infield_of_the_oval_has_all_its_yards_and_trucks() -> void:
	var infield := PhotorealInfield.of(_track(RaceTrack.Layout.OVAL))
	assert_true(infield.yards.size() == PhotorealInfield.YARDS.size(), "only %d yards" % infield.yards.size())
	for truck: String in PhotorealInfield.PAINTS:
		assert_true(infield.things.has(truck), "no %s" % truck)


func test_infield_trucks_do_not_stand_in_each_other() -> void:
	for layout: int in RaceTrack.Layout.values():
		var infield := PhotorealInfield.of(_track(layout))
		var trucks: Array = []
		for truck: String in PhotorealInfield.PAINTS:
			trucks.append_array(infield.things.get(truck, []))
		for i in trucks.size():
			for k in i:
				# Anywhere along the one against anywhere along the other.
				var nearest := INF
				for a in range(-2, 3):
					for b in range(-2, 3):
						nearest = minf(nearest, (trucks[i] * Vector3(0.0, 0.0, a)).distance_to(trucks[k] * Vector3(0.0, 0.0, b)))
				assert_true(nearest > 2.0, "layout %d: two trucks %.1f m apart" % [layout, nearest])


func test_service_trucks_dressed_wear_the_derby_cars_maps() -> void:
	for title: String in PhotorealFair.SERVICE:
		for level: String in ["", "_far"]:
			var mesh := PhotorealFair.model(title + level)
			for i in mesh.get_surface_count():
				var material := mesh.surface_get_material(i) as ShaderMaterial
				assert_true(material.shader.resource_path.get_file().begins_with("service_"), "%s%s is dressed as a spectator's car" % [title, level])
				if not material.shader.resource_path.contains("glass"):
					for map: String in PhotorealCar.MAPS:
						assert_true(material.get_shader_parameter(map) is Texture2D, "%s%s has no %s" % [title, level, map])


func test_service_trucks_side_by_side_have_cabs_of_their_own() -> void:
	var panes := {}
	for title: String in PhotorealFair.SERVICE:
		var mesh := PhotorealFair.model(title)
		var glass := AABB()
		for point: Vector3 in mesh.surface_get_arrays(mesh.get_surface_count() - 1)[Mesh.ARRAY_VERTEX]:
			glass = AABB(point, Vector3.ZERO) if glass.size == Vector3.ZERO and glass.position == Vector3.ZERO else glass.expand(point)
		panes[glass.size.snapped(Vector3.ONE * 0.02)] = title
		var box := mesh.get_aabb()
		assert_true(absf(box.position.y) < 0.02, "a %s stands %.2f m off the ground" % [title, box.position.y])
	assert_true(panes.size() == PhotorealFair.SERVICE.size(), "two trucks share a cab")


func test_parked_cars_all_have_shade_under_them() -> void:
	var fair: Node3D = spawn(Node3D.new())
	var rng := RandomNumberGenerator.new()
	var cars: Array[Array] = [["saloon", Transform3D.IDENTITY, Color.WHITE], ["pickup", Transform3D(Basis.IDENTITY, Vector3(9.0, 0.0, 0.0)), Color.WHITE]]
	PhotorealFairground.park(fair, "Two", cars, rng)
	assert_true((fair.get_node("Two_under") as MultiMeshInstance3D).multimesh.instance_count == 2, "no shade under parked cars")


func test_ground_shaders_compile_and_take_the_plan() -> void:
	for path: String in [PhotoGround.GROUND_SHADER, PhotoGround.SNOWFIELD_SHADER]:
		var settings := (load(path) as Shader).get_shader_uniform_list().map(func(uniform: Dictionary) -> String: return uniform.name)
		for wanted: String in ["plan", "plan_box", "sun_direction", "sun_share"]:
			assert_true(wanted in settings, "%s has no %s: does it compile?" % [path.get_file(), wanted])


func test_arena_without_an_infield_stays_empty() -> void:
	var infield := PhotorealInfield.of(_track(RaceTrack.Layout.ARENA))
	assert_true(infield.yards.is_empty() and infield.things.is_empty(), "things in the arena")


func test_plan_marks_the_yards_and_leaves_the_track_alone() -> void:
	var track := _track(RaceTrack.Layout.OVAL)
	var infield := PhotorealInfield.of(track)
	for yard in infield.yards:
		assert_true(infield.wear_at(Vector2(yard.origin.x, yard.origin.z)) > 0.3, "grass where everyone stands")
	for i in 40:
		var spot := track.point_at(track.lap_length() * i / 40.0)
		assert_true(infield.at(Vector2(spot.x, spot.z)) == Color(0.0, 0.0, 0.0), "wear drawn on the track at %s" % spot)


func test_grass_does_not_grow_in_the_wheel_tracks() -> void:
	var track := _track(RaceTrack.Layout.OVAL)
	var infield := PhotorealInfield.of(track)
	var cover: PhotoCover = spawn(PhotoCover.new())
	cover._infield = infield
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var looked := 0
	for i in 20000:
		var flat := Vector2(infield.box.x + rng.randf() / infield.box.z, infield.box.y + rng.randf() / infield.box.w)
		if infield.at(flat).g < 0.6:
			continue
		looked += 1
		var worn := cover.rooted(track, Vector3(flat.x, 0.0, flat.y), rng).w
		assert_true(worn > 0.6, "only %.2f worn in a rut" % worn)
	assert_true(looked > 0, "no ruts anywhere")
