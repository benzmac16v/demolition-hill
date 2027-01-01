# SPDX-License-Identifier: GPL-3.0-or-later
# The photorealistic fairground and crowd (--photoreal=fair): looks only.
extends "res://tests/test_base.gd"


func _track(photoreal: bool) -> RaceTrack:
	PhotorealFair.forced = photoreal
	var track := RaceTrack.new()
	spawn(track)
	PhotorealFair.forced = null
	return track


## Every solid shape under a node: where it is and how big.
func _solids(node: Node) -> Array[String]:
	var found: Array[String] = []
	for shape: CollisionShape3D in node.find_children("*", "CollisionShape3D", true, false):
		var size = shape.shape.size if shape.shape is BoxShape3D else shape.shape.get_class()
		found.append("%s %s" % [shape.global_transform, size])
	return found


func test_walls_photoreal_on_leaves_what_is_solid_alone() -> void:
	var plain := _track(false)
	var before := _solids(plain)
	var scanned := _track(true)
	var after := _solids(scanned)
	assert_true(not before.is_empty(), "no walls to compare")
	assert_true(before == after, "the walls' solid shapes moved")


func test_wall_castings_stay_inside_the_solid_box() -> void:
	for casting: Array in PhotorealWalls.castings():
		for level: Array in casting:
			var box := AABB(level[0][0], Vector3.ZERO)
			for point: Vector3 in level[0]:
				box = box.expand(point)
			assert_true(absf(box.position.x) <= 0.3501 and absf(box.end.x) <= 0.3501, "a panel sticks out into the track: %s" % box)
			assert_true(box.position.y >= -RaceTrack.WALL_FOOTING - 0.001 and box.end.y <= 1.1001, "a panel is too tall: %s" % box)


func test_wall_castings_get_simpler_with_distance() -> void:
	for casting: Array in PhotorealWalls.castings():
		var triangles := casting.map(func(level: Array) -> int: return level[5].size() / 3)
		assert_true(triangles[0] < 5000 and triangles[1] < triangles[0] / 3 and triangles[2] < triangles[1] / 3, "too detailed: %s" % [triangles])


func test_wall_panels_set_down_stand_within_centimetres_of_the_solid_wall() -> void:
	var track := _track(true)
	var rng := RandomNumberGenerator.new()
	for i in track.wall_places.size():
		var place := track.wall_places[i]
		var at := PhotorealWalls.set_down(place, i, track.wall_height, RaceTrack.WALL_FOOTING, rng)
		var solid := place.orthonormalized()
		for corner: Vector3 in [Vector3(-0.35, 1.1, -1.5), Vector3(0.35, 1.1, 1.5), Vector3(0.35, 0.0, -1.5), Vector3(-0.35, 0.0, 1.5)]:
			var off := solid.affine_inverse() * (at * corner)
			assert_true(absf(off.x) < 0.35 + 0.05 and off.y < (track.wall_height + RaceTrack.WALL_FOOTING) * 0.5 + 0.03, "panel %d stands %s off" % [i, off])


func test_wall_pieces_cover_every_panel_once() -> void:
	var track := _track(true)
	var panels := 0
	for wall: String in ["OuterWall", "InnerWall"]:
		for piece: MeshInstance3D in track.get_node(wall + "/Panels").find_children("Piece*", "MeshInstance3D", false, false):
			var numbers := {}
			var data: PackedFloat32Array = piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
			for i in range(2, data.size(), 4):
				numbers[data[i]] = true
			panels += numbers.size()
	assert_true(panels == track.wall_places.size(), "%d panels for %d pieces of wall" % [panels, track.wall_places.size()])


func test_signs_painted_or_on_boards_none_lost() -> void:
	var track := _track(true)
	var places := TrackDetails.wall_signs(track)
	var boards := range(places.size()).filter(TrackDetails.is_board).size()
	assert_true(boards > 0 and boards + TrackDetails.lettered(track).size() == places.size(), "%d boards of %d signs" % [boards, places.size()])


func _fence() -> Array:
	var bays := []
	for i in 30:
		bays.append([Vector3(9.35, 0.0, -i * 3.0), Vector3(9.35, 0.0, -(i + 1) * 3.0), i * 3.0, 1.0])
	return bays


func test_fence_never_leans_over_the_track() -> void:
	var fair := Node3D.new()
	spawn(fair)
	PhotorealFence.build(fair, _fence(), 1.1, 2.8)
	var box := (fair.get_node("CatchFence") as MeshInstance3D).mesh.get_aabb()
	# The wall's own face is at 9 m.
	assert_true(box.position.x > 9.05 and box.end.x < 9.8, "the wire reaches from %.2f to %.2f m" % [box.position.x, box.end.x])
	assert_true(box.end.y < 1.1 + 2.8 + 0.05, "it's %.2f m high" % box.end.y)


func test_fence_post_is_the_same_from_either_bay() -> void:
	var bays := _fence()
	var end := PhotorealFence.post(bays[3][1], bays[3][1] * 2.0 - bays[3][0], 1.0, 1.1, 2.8)
	var start := PhotorealFence.post(bays[4][0], bays[4][1], 1.0, 1.1, 2.8)
	assert_true(end.is_equal_approx(start), "the wire ends beside its post")


func test_trailer_photoreal_on_leaves_what_is_solid_alone() -> void:
	var scene := load("res://scenes/trailer/trailer.tscn") as PackedScene
	var solids := []
	var weights := []
	for photoreal in [false, true]:
		PhotorealFair.forced = photoreal
		var trailer := scene.instantiate() as Trailer
		spawn(trailer)
		PhotorealFair.forced = null
		solids.append(_solids(trailer))
		weights.append(trailer.mass)
		assert_true((trailer.find_child("PhotorealTrailer", true, false) != null) == photoreal, "photoreal %s, wrong trailer" % photoreal)
	assert_true(solids[0] == solids[1] and weights[0] == weights[1], "the trailer's solid shapes changed")


func test_models_and_props_load_with_every_surface_dressed() -> void:
	for file in ResourceLoader.list_directory(PhotorealFair.FOLDER + "models"):
		var mesh := PhotorealFair.model(file.get_basename())
		for i in mesh.get_surface_count():
			assert_true(mesh.surface_get_material(i) != null and PhotorealFair.made_of(mesh, i) != "", "%s: surface %d is bare" % [file, i])
	for title in ["old_tyre", "wooden_picnic_table", "covered_car"]:
		assert_true(PhotorealFair.prop(title).get_aabb().size.length() > 0.5, title + " is empty")


func test_people_are_person_sized_and_get_simpler_with_distance() -> void:
	for one in PhotorealFair.people():
		var triangles := []
		for mesh: Mesh in one.meshes:
			triangles.append(mesh.surface_get_array_index_len(0) / 3)
		assert_true((one.meshes[0] as Mesh).get_aabb().size.y < 2.1 and (one.meshes[0] as Mesh).get_aabb().size.y > 1.4, "someone is the wrong height")
		assert_true(triangles[0] < 9000 and triangles[1] < 3000 and triangles[2] < 800, "too detailed: %s" % [triangles])


func test_motions_first_frame_comes_again_after_the_last() -> void:
	# The card blends from row to row; without it the loop would jump.
	var crowd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PhotorealFair.CROWD_FOLDER + "crowd.json"))
	var image := PhotorealFair._motions(crowd).get_image()
	var rows := int(crowd.frames) + 1
	assert_true(image.get_height() == rows * crowd.clips.size() * crowd.people.size(), "rows missing")
	for clip in crowd.clips.size():
		assert_true(image.get_pixel(3, clip * rows) == image.get_pixel(3, (clip + 1) * rows - 1), "%s jumps" % crowd.clips[clip])


func test_seated_crowd_swaps_detail_without_gaps() -> void:
	var root := Node3D.new()
	spawn(root)
	var seats: Array[Transform3D] = []
	var along := PackedFloat32Array()
	for i in 60:
		seats.append(Transform3D(Basis.IDENTITY, Vector3(i * 0.6, 1.0, 0.0)))
		along.append(i * 0.6)
	PhotorealFair.seat_crowd(root, seats, along)
	# Near and middle distance are people, far off they're flat pictures.
	var levels := [0, 0, 0]
	for node: MultiMeshInstance3D in root.get_children():
		if node.name.begins_with("Contact"):
			continue
		var level := 2 if node.name.begins_with("Far") else int(String(node.name).get_slice("_", 2))
		levels[level] += node.multimesh.instance_count
		var begins: float = 0.0 if level == 0 else PhotorealFair.CROWD_RANGES[level - 1]
		assert_true(node.visibility_range_begin == begins, "%s starts at %s" % [node.name, node.visibility_range_begin])
	assert_true(levels[0] > 40 and levels[0] == levels[1] and levels[1] == levels[2], "people come and go with distance: %s" % [levels])


func test_someone_else_beside_overalls_wears_something_else() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var overalls := PhotorealFair.OUTFITS.find(1)
	var same := 0
	for i in 200:
		var other := PhotorealFair._someone_else(rng, [{"person": overalls, "dye": 0, "at": Vector3.ZERO}])
		if other == overalls:
			same += 1
	assert_true(same == 0, "%d of 200 sit next to their double" % same)


func test_back_lots_on_every_layout_stay_off_the_track() -> void:
	for layout in 4:
		PhotorealFair.forced = true
		var track := RaceTrack.new()
		track.layout = layout
		spawn(track)
		PhotorealFair.forced = null
		var fair := Node3D.new()
		spawn(fair)
		var beyond := track.track_width * 0.5 + 8.0
		PhotorealFairground.back_lots(fair, track, beyond, func(at: Vector3) -> bool:
			var coords := track.track_coords(at)
			return absf(coords.y) > beyond and track.is_clear(at, coords.x, 8.0))
		assert_true(fair.get_child_count() > 3, "nothing behind the fence of layout %d" % layout)
		# The tracks worn in the grass, whose shape can be read back.
		var ruts := fair.get_node("BackTracks") as MeshInstance3D
		var points: PackedVector3Array = ruts.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var nearest := INF
		var inside := 0
		for i in range(0, points.size(), 6):
			nearest = minf(nearest, absf(track.track_coords(points[i]).y))
			inside += int(track.path.encloses(points[i]))
		assert_true(nearest > track.track_width * 0.5 + 1.0, "layout %d: wheel tracks %.1f m from the middle of the race" % [layout, nearest])
		assert_true(inside == 0, "layout %d: wheel tracks in the infield" % layout)
		track.free()


func test_back_lots_without_room_build_nothing() -> void:
	var track := _track(true)
	var fair := Node3D.new()
	spawn(fair)
	PhotorealFairground.back_lots(fair, track, 14.0, func(_at: Vector3) -> bool: return false)
	assert_true(fair.get_child_count() == 0, "%d things where there's no room" % fair.get_child_count())


func test_set_winter_and_back_leaves_no_snow_or_sleeves() -> void:
	var tent := PhotorealFair.surface("tent_red") as ShaderMaterial
	PhotorealFair.set_winter(true)
	assert_true(tent.get_shader_parameter("snow") == 1.0 and PhotorealFair.far_material().get_shader_parameter("winter") == 1.0, "no winter on the snow track")
	PhotorealFair.set_winter(false)
	assert_true(tent.get_shader_parameter("snow") == 0.0 and PhotorealFair.far_material().get_shader_parameter("winter") == 0.0, "the next round is still in winter clothes")


func test_fairgoers_placed_ask_how_high_the_ground_is() -> void:
	var fair := Node3D.new()
	spawn(fair)
	var asked: Array[Vector3] = []
	PhotorealFairground.fairgoers(fair, [Transform3D.IDENTITY], func(_at: Vector3) -> bool: return true, func(at: Vector3) -> float:
		asked.append(at)
		return 1.5)
	var people := fair.find_children("Folk*", "MultiMeshInstance3D", true, false)
	assert_true(asked.size() > 3 and not people.is_empty(), "nobody asked how high the ground is")


func test_gondolas_turned_a_quarter_stay_upright() -> void:
	var first := PhotorealFairground.gondola_at(0, PI * 0.5)
	assert_true(first.origin.distance_to(Vector3.UP * PhotorealFairground.WHEEL_RADIUS) < 0.01, "the first one is at %s" % first.origin)
	assert_true(first.basis.is_equal_approx(Basis.IDENTITY), "it tips its riders out")


func test_tents_on_blocked_ground_are_left_out() -> void:
	var fair := Node3D.new()
	spawn(fair)
	# The track takes everything east of the wheel.
	PhotorealFairground.tents(fair, Vector3.ZERO, 1.0, func(at: Vector3) -> bool: return at.x < 0.0)
	var tents := fair.get_children()
	assert_true(not tents.is_empty(), "no tent on the free side")
	for tent: Node3D in tents:
		assert_true(tent.position.x < 0.0, "a tent on the track at %s" % tent.position)


func test_lamps_lit_leave_moving_things_out_of_the_shadows() -> void:
	var fair := Node3D.new()
	spawn(fair)
	var turning := Node3D.new()
	fair.add_child(turning)
	PhotorealFairground.ferris_wheel(fair, turning)
	PhotorealFairground.still_lamp_shadows(fair)
	var casting := 0
	for node: GeometryInstance3D in fair.find_children("*", "GeometryInstance3D", true, false):
		var casts := node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		assert_true(not (casts and node.is_in_group(PhotorealFairground.MOVING)), "%s still casts" % node.name)
		casting += int(casts)
	assert_true(casting > 0, "the wheel's frame stands still and should cast")


func test_parked_cars_each_drawn_near_and_far() -> void:
	var fair := Node3D.new()
	spawn(fair)
	var cars: Array[Array] = []
	for i in 40:
		cars.append([PhotorealFairground.CARS.keys()[i % 4], Transform3D(Basis.IDENTITY, Vector3(i * 3.0, 0.0, 0.0)), Color.WHITE])
	PhotorealFairground.park(fair, "ParkedCars", cars, RandomNumberGenerator.new())
	var near := 0
	var far := 0
	for node: MultiMeshInstance3D in fair.get_children():
		if String(node.name).ends_with("_far"):
			far += node.multimesh.instance_count
			assert_true(node.visibility_range_end > PhotorealFairground.CAR_SWAP * 2.0, "%s gone too soon" % node.name)
		elif not String(node.name).ends_with("_under"):  # the shade beneath them all
			near += node.multimesh.instance_count
			assert_true(node.visibility_range_end >= PhotorealFairground.CAR_SWAP, "%s gone before its cars have swapped" % node.name)
	assert_true(near == 40 and far == 40, "40 cars, but %d near and %d far" % [near, far])


func test_parked_cars_swap_where_the_shader_does() -> void:
	var source := FileAccess.get_file_as_string("res://shaders/photoreal/parked_swap.gdshaderinc")
	assert_true(source.contains("const float SWAP = %.1f;" % PhotorealFairground.CAR_SWAP), "script and shader swap cars at different distances")


func test_lot_laid_out_twice_differs() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var first := PhotorealFairground.lot_things(PhotorealFairground.LOTS.pit, rng)
	var second := PhotorealFairground.lot_things(PhotorealFairground.LOTS.pit, rng)
	assert_true(first != second, "the same yard twice")
	assert_true(not first.any(func(thing: Array) -> bool: return thing[0].begins_with("?")), "a thing that may be missing kept its mark")


func test_lots_stacked_things_always_rest_on_something() -> void:
	for kind: String in PhotorealFairground.LOTS:
		var plan: Array = PhotorealFairground.LOTS[kind]
		for thing: Array in plan:
			# A bale's origin is its middle.
			var floor_level := 0.24 if thing[0].ends_with("bale") else 0.0
			if thing.size() < 5 or thing[4] <= floor_level + 0.01:
				continue
			var held := plan.any(func(other: Array) -> bool:
				var height: float = other[4] if other.size() > 4 else 0.0
				var sure: bool = not other[0].begins_with("?") or thing[4] > 0.35 and height > 0.1
				return sure and height < thing[4] and Vector2(other[1] - thing[1], other[2] - thing[2]).length() < 0.6)
			assert_true(held, "%s in %s hangs in the air" % [thing[0], kind])


func test_back_lots_lit_only_at_night_and_without_shadows() -> void:
	var track := _track(true)
	for lamps: float in [0.0, 1.0]:
		var fair := Node3D.new()
		spawn(fair)
		PhotorealFairground.back_lots(fair, track, 22.0, func(_at: Vector3) -> bool: return true, lamps)
		var lights := fair.find_children("*", "Light3D", true, false)
		assert_true(lights.is_empty() == (lamps == 0.0), "%d lamps burning at %.0f" % [lights.size(), lamps])
		assert_true(lights.all(func(light: Light3D) -> bool: return not light.shadow_enabled), "a back-lot lamp casts shadows")


func test_people_hands_have_their_own_corner_of_the_texture() -> void:
	for one in PhotorealFair.people():
		var arrays := (one.meshes[0] as Mesh).surface_get_arrays(0)
		var at: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var hands := 0
		for uv in at:
			hands += int(uv.x < 0.5 and uv.y > 0.75)
		assert_true(hands > 300, "only %d corners of someone's hands where the shader takes them for skin" % hands)


func test_roof_bays_side_by_side_age_apart() -> void:
	for title: String in ["roofing", "primer"]:
		var material := PhotorealFair.surface(title) as ShaderMaterial
		assert_true(material.get_shader_parameter("chipped") > 0.0, "every bay's %s wears the same" % title)
