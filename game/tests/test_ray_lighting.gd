# SPDX-License-Identifier: GPL-3.0-or-later
# Ray traced lighting: what the rays are told about the scene, and when the
# option applies. Tests run without a graphics card, so the rays themselves
# are checked by eye.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")


func _no_texture(_texture: Texture2D) -> Color:
	return Color.WHITE


func test_pack_keeps_indices_and_mean_color_of_each_triangle() -> void:
	# Arrange
	var corners := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK, Vector3(1, 0, 1)])
	var colors := PackedColorArray([Color.RED, Color.RED, Color.RED, Color.RED])

	# Act
	var packed := DHRayMesh.pack(corners, PackedInt32Array([0, 1, 2, 1, 3, 2]), colors, false)

	# Assert
	assert_true((packed[0] as PackedByteArray).to_int32_array() == PackedInt32Array([0, 1, 2, 1, 3, 2]), "indices changed")
	assert_true((packed[1] as PackedByteArray).size() == 16, "want 8 bytes a triangle")
	assert_true((packed[1] as PackedByteArray).slice(4, 8) == PackedByteArray([255, 0, 0, 255]), "wrong colour")


func test_pack_normal_points_where_godot_draws_the_front() -> void:
	# Arrange: clockwise seen from above is a front face up here.
	var corners := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)])

	# Act
	var bytes: PackedByteArray = DHRayMesh.pack(corners, PackedInt32Array(), PackedColorArray(), false)[1]

	# Assert: straight up is (0, 1) on the octahedron.
	assert_true(bytes.decode_s16(0) == 0 and bytes.decode_s16(2) == 32767, "normal is %d, %d" % [bytes.decode_s16(0), bytes.decode_s16(2)])


func test_pack_drops_window_openings_and_bad_indices() -> void:
	# Arrange
	var corners := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK, Vector3.ZERO, Vector3.RIGHT, Vector3.BACK])
	var clear := Color(1, 1, 1, 0)
	var colors := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, clear, clear, clear])

	# Act
	var packed := DHRayMesh.pack(corners, PackedInt32Array([0, 1, 2, 3, 4, 5, 0, 1, 99]), colors, true)

	# Assert
	assert_true((packed[0] as PackedByteArray).to_int32_array() == PackedInt32Array([0, 1, 2]), "kept the wrong triangles")


func test_mask_solid_glass_and_chain_link_differ() -> void:
	# Arrange
	var solid := StandardMaterial3D.new()
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var fence := StandardMaterial3D.new()
	fence.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR

	# Assert
	assert_true(RayScene.mask_of(solid) == RayScene.SOLID, "solid things should stop rays")
	assert_true(RayScene.mask_of(glass) == 0, "glass should be left out")
	assert_true(RayScene.mask_of(fence) == RayScene.SCREEN, "rays should go through chain-link")


func test_look_of_car_paint_uses_the_cars_own_color() -> void:
	# Arrange
	var car := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/car_paint.gdshader")
	car.material_override = material
	car.set_instance_shader_parameter("paint", Color(0.0, 0.0, 1.0))

	# Act
	var look := RayScene.look_of(car, material, _no_texture)

	# Assert
	assert_true((look.color as Color).b > 0.9 and (look.color as Color).r < 0.1, "blue car looks %s" % look.color)
	car.free()


func test_look_of_lamp_glows_with_its_energy() -> void:
	# Arrange
	var lamp := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_energy_multiplier = 6.0

	# Act
	var look := RayScene.look_of(lamp, material, _no_texture)

	# Assert
	assert_true(is_equal_approx((look.glow as Color).g, 6.0), "glow is %s" % look.glow)
	lamp.free()


func test_ray_tracing_is_off_by_default_and_without_a_capable_card() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.set_quality(SETTINGS.Quality.HIGH)
	var by_default: bool = settings.ray_tracing

	# Act
	settings.ray_tracing = true

	# Assert: tests have no graphics card, so asking for it must not be enough.
	assert_true(not by_default, "on by default")
	assert_true(settings.ray_traced() == RayLighting.is_supported(), "should follow the card")
	settings.free()


func test_ray_tracing_stays_off_below_the_high_preset() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.ray_tracing = true

	# Act
	settings.set_quality(SETTINGS.Quality.MEDIUM)

	# Assert
	assert_true(not settings.ray_traced(), "on at Medium")
	settings.free()


func _thing(scene: RayScene, node: GeometryInstance3D) -> RayScene.Thing:
	var thing := RayScene.Thing.new()
	thing.node = node
	thing.shape = RayScene.Shape.new()
	thing.shape.mesh = BoxMesh.new()
	thing.copies = [Transform3D()]
	thing.placed = [RDAccelerationStructureInstance.new()]
	scene._things.append(thing)
	return thing


func test_ray_scene_removed_and_hidden_things_leave_the_list() -> void:
	# Arrange: one shape that's gone from the card spoils the whole scene, as
	# the shader warm-up's did when a round had loaded.
	var scene := RayScene.new()
	var nodes: Array[MeshInstance3D] = []
	for i in 3:
		nodes.append(MeshInstance3D.new())
		spawn(nodes[i])
		_thing(scene, nodes[i])
	scene.follow_all()
	assert_true(scene.size() == 3, "%d of 3 to begin with" % scene.size())

	# Act
	nodes[0].free()
	nodes[1].visible = false
	scene.follow_all()

	# Assert
	assert_true(scene.size() == 1 and scene.instances[0] == scene._things[1].placed[0], "%d left, want the last one" % scene.size())
	nodes[1].visible = true
	scene.follow_all()
	assert_true(scene.size() == 2, "shown again, but rays still miss it")
	scene.free()


func test_sun_data_points_at_the_sun_and_carries_its_brightness() -> void:
	# Arrange: straight down.
	var sun := DirectionalLight3D.new()
	sun.light_color = Color.WHITE
	sun.light_energy = 4.0
	spawn(sun)
	sun.rotation = Vector3(-PI / 2.0, 0.0, 0.0)

	# Act
	var data := RayLighting.sun_data(sun)

	# Assert
	assert_almost(data[1], 1.0, "should point up at the sun", 1e-4)
	assert_almost(data[4], 4.0, "brightness", 1e-4)
	sun.visible = false
	assert_almost(RayLighting.sun_data(sun)[4], 0.0, "a hidden sun gives no light", 1e-4)


func test_ray_scene_still_scenery_waits_its_turn_and_moving_things_do_not() -> void:
	# Arrange
	var scene := RayScene.new()
	var post := MeshInstance3D.new()
	var door := MeshInstance3D.new()
	spawn(post)
	spawn(door)
	_thing(scene, post).still = true
	_thing(scene, door)
	scene.follow_all()

	# Act: both go at once.
	post.visible = false
	door.visible = false
	var post_left := -1
	for frame in RayScene.STILL_TURNS:
		scene.follow_all(true)
		assert_true(not scene._things[1].shown, "the door is still there on frame %d" % frame)
		if post_left < 0 and not scene._things[0].shown:
			post_left = frame

	# Assert
	assert_true(post_left >= 0, "scenery hidden for good was never noticed")
	scene.free()


func test_ray_scene_scenery_that_moves_is_followed_every_frame() -> void:
	# Arrange
	var scene := RayScene.new()
	var wheel := MeshInstance3D.new()
	spawn(wheel)
	var thing := _thing(scene, wheel)
	thing.still = true
	scene.follow_all()
	assert_true(thing.still, "nothing has moved yet")

	# Act
	wheel.position = Vector3(0.0, 1.0, 0.0)
	wheel.reset_physics_interpolation()
	scene.follow_all()

	# Assert
	assert_true(not thing.still, "moved, but still taken for scenery")
	scene.free()


func test_is_mobile_car_parts_are_and_walls_are_not() -> void:
	# Arrange
	var car := RigidBody3D.new()
	var wall := StaticBody3D.new()
	var bumper := Node3D.new()
	var sign_post := Node3D.new()
	car.add_child(bumper)
	wall.add_child(sign_post)

	# Assert
	assert_true(RayScene.is_mobile(bumper), "a car's bumper goes where the car goes")
	assert_true(not RayScene.is_mobile(sign_post), "a wall stays put")
	car.free()
	wall.free()


func test_parts_all_rays_go_in_one_full_run() -> void:
	# Act
	var parts := RayLighting.parts(Vector2i(3440, 1440), 0)

	# Assert
	assert_true(parts == [Vector3i(430, 180, 0)], "sent as %s" % [parts])


func test_parts_fewer_rays_cover_every_pixel_of_an_odd_sized_window() -> void:
	# Arrange
	var size := Vector2i(3441, 1441)

	# Act
	var parts := RayLighting.parts(size, 1)

	# Assert: a pixel each, then one of every two across, then one of every four.
	assert_true(parts.map(func(part: Vector3i) -> int: return part.z) == [1, 2, 3], "runs are %s" % [parts])
	assert_true(parts[0].x * 8 >= size.x and parts[0].y * 8 >= size.y, "first run stops short")
	assert_true(parts[1].x * 16 >= size.x and parts[1].y * 8 >= size.y, "second run stops short")
	assert_true(parts[2].x * 16 >= size.x and parts[2].y * 16 >= size.y, "third run stops short")


func test_parts_fewer_rays_need_less_than_twice_the_work_of_one_run() -> void:
	# Act
	var groups := 0
	for part in RayLighting.parts(Vector2i(3440, 1440), 1):
		groups += part.x * part.y

	# Assert
	assert_true(groups < 430 * 180 * 2, "%d groups" % groups)


func test_parts_fewest_rays_still_cover_an_odd_sized_window() -> void:
	# Arrange
	var size := Vector2i(3441, 1441)

	# Act
	var parts := RayLighting.parts(size, RayPace.FEWEST)

	# Assert: a pixel each, one of every four, one of every eight.
	assert_true(parts[0].x * 8 >= size.x and parts[0].y * 8 >= size.y, "first run stops short")
	assert_true(parts[1].x * 16 >= size.x and parts[1].y * 16 >= size.y, "second run stops short")
	assert_true(parts[2].x * 16 >= size.x and parts[2].y * 32 >= size.y, "third run stops short")


func test_parts_and_smoothing_each_step_does_less_than_the_last() -> void:
	# Arrange
	var work := func(step: int) -> int:
		var groups: int = RayLighting.smoothing(step).size() * 430 * 180
		for part in RayLighting.parts(Vector2i(3440, 1440), step):
			groups += part.x * part.y
		return groups

	# Act
	var each := range(RayPace.FULL, RayPace.FEWEST + 1).map(work)

	# Assert
	for i in range(1, each.size()):
		assert_true(each[i] < each[i - 1], "work by step is %s" % [each])


func test_smoothing_all_rays_keep_three_runs() -> void:
	# Assert: High's picture.
	assert_true(RayLighting.smoothing(0) == [1, 2, 4], "smoothed as %s" % [RayLighting.smoothing(0)])


func test_new_lighting_without_a_pace_sends_every_ray() -> void:
	# Act: as attach() leaves it on High.
	var lighting := RayLighting.new()

	# Assert
	assert_true(lighting.pace == null and lighting.step == 0, "High would send fewer rays")


func test_measure_of_bent_mesh_agrees_with_the_engine() -> void:
	# Arrange
	var bent := ArrayMesh.new()
	bent.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	var info := RenderingServer.mesh_get_surface(bent.get_rid(), 0)

	# Act
	var measure := RayScene.measure_of(bent, 0)

	# Assert
	assert_true(measure.y == 24, "a box has 24 corners, not %d" % measure.y)
	assert_true(info.is_empty() or measure == Vector2i(info.format, info.vertex_count), "%s against %s" % [measure, info.get("vertex_count")])
