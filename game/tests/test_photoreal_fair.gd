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


func test_wall_panel_stays_inside_the_solid_box() -> void:
	var box := PhotorealFair._panel(0.6, 1.5).get_aabb()
	assert_true(box.size.x <= 0.601 and box.size.y <= 1.501, "a panel sticks out: %s" % box)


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
	var levels := [0, 0, 0]
	for node: MultiMeshInstance3D in root.get_children():
		var level := int(String(node.name).get_slice("_", 2))
		levels[level] += node.multimesh.instance_count
		var begins: float = 0.0 if level == 0 else PhotorealFair.CROWD_RANGES[level - 1]
		assert_true(node.visibility_range_begin == begins, "%s starts at %s" % [node.name, node.visibility_range_begin])
	assert_true(levels[0] > 40 and levels[0] == levels[1] and levels[1] == levels[2], "people come and go with distance: %s" % [levels])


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
