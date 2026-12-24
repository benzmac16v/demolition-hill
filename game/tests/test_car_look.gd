# SPDX-License-Identifier: GPL-3.0-or-later
# Procedural car bodies, player car settings and synthesized sounds.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const NET_SESSION := preload("res://scripts/net/net_session.gd")


func _styled_car(style: int) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = 42
	car.audio_enabled = false
	car.position = Vector3(0.0, 0.8, 0.0)
	car.freeze = true
	spawn(car)
	return car


func test_every_body_style_builds_a_dense_painted_body() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange / Act
		var car := _styled_car(style)
		var arrays := (car.get_node("Body") as MeshInstance3D).mesh.surface_get_arrays(0)

		# Assert
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		assert_true(vertices.size() > 500, "style %d body too coarse to crush (%d vertices)" % [style, vertices.size()])
		assert_true(arrays[Mesh.ARRAY_COLOR] != null, "style %d body has no panel colours" % style)
		assert_true(car.has_node("Details"), "style %d has no details" % style)
		car.free()


func test_styled_body_crushes_and_keeps_its_panel_colours() -> void:
	# Arrange
	var car := _styled_car(CarBodyBuilder.Style.WAGON)
	car.freeze = false
	await physics_frames(2)
	var body := car.get_node("Body") as MeshInstance3D
	var hit := Vector3(0.0, 0.0, -2.7)
	var before: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var nearest := 0
	for i in before.size():
		if before[i].distance_to(hit) < before[nearest].distance_to(hit):
			nearest = i

	# Act: the signal a nose hit produces.
	car.impacted.emit(hit, Vector3(0.0, 0.0, 1.0), 20000.0, 40.0)
	# Hits are batched; wait for the next mesh rebuild.
	await tree.create_timer(0.12).timeout
	await tree.process_frame

	# Assert: the nose pushed back (toward +Z), colours intact.
	var arrays := body.mesh.surface_get_arrays(0)
	var after: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert_true(after[nearest].z > before[nearest].z + 0.05, "styled body was not crushed")
	assert_true(arrays[Mesh.ARRAY_COLOR] != null, "crushing lost the panel colours")


func test_body_style_keeps_the_same_colliders() -> void:
	# Arrange / Act
	var plain: Car = SEDAN.instantiate()
	plain.audio_enabled = false
	spawn(plain)
	var van := _styled_car(CarBodyBuilder.Style.VAN)

	# Assert: every car fits the ramp and trailer alike.
	assert_true(van.get_node("LowerCollider").shape.size == plain.get_node("LowerCollider").shape.size, "style changed the collider")


func test_player_look_from_the_network_is_clamped() -> void:
	# Arrange
	var hostile := {"paint": Color(5, -2, 0.5, 0.1), "style": 99, "number": -7}

	# Act
	var entry := NET_SESSION._entry("x", hostile)

	# Assert
	assert_true(entry.paint == Color(1, 0, 0.5, 1), "paint not clamped to an opaque colour: %s" % entry.paint)
	assert_true(entry.style == NET_SESSION.STYLE_COUNT - 1, "style not clamped: %d" % entry.style)
	assert_true(entry.number == 0, "number not clamped: %d" % entry.number)


func test_player_look_with_wrong_types_falls_back_to_defaults() -> void:
	# Arrange / Act
	var entry := NET_SESSION._entry("x", {"paint": "red", "style": "van", "number": 4.5})

	# Assert
	assert_true(entry.paint == Color.WHITE and entry.style == 0 and entry.number == 0, "bad types kept: %s" % entry)


func test_generated_body_normals_face_outward() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange
		var p := CarBodyBuilder.profile(style)
		var mesh := CarBodyBuilder.body_mesh(p, Vector4(-1.5, 1.5, -0.37, 0.45))
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]

		# Act: compare each normal with the direction away from the body's axis.
		var outward := 0
		for i in vertices.size():
			var away := Vector3(vertices[i].x, vertices[i].y - 0.0, 0.0)
			if absf(vertices[i].z) > p.length * 0.5 - 0.01:
				away = Vector3(0.0, 0.0, signf(vertices[i].z))
			if normals[i].dot(away) > 0.0:
				outward += 1

		# Assert
		assert_true(outward > vertices.size() * 0.9, "style %d: only %d of %d normals face out" % [style, outward, vertices.size()])


func test_generated_body_fits_the_collider_footprint() -> void:
	# Arrange / Act
	var aabb := CarBodyBuilder.body_mesh(CarBodyBuilder.profile(CarBodyBuilder.Style.SEDAN)).get_aabb()

	# Assert: same footprint as the 2 x 5.4 m collider, within the trim.
	assert_almost(aabb.size.z, 5.44, "body length", 0.02)
	assert_true(aabb.size.x > 1.9 and aabb.size.x < 2.1, "body width %f" % aabb.size.x)


func test_car_details_merge_into_at_most_six_meshes() -> void:
	# Arrange / Act
	var car := _styled_car(CarBodyBuilder.Style.SEDAN)
	var meshes := car.get_node("Details").find_children("*", "MeshInstance3D", false, false)

	# Assert
	assert_true(meshes.size() <= 6, "expected Chrome, Trim, Lamps, PaintTrim, Cab and RunningGear at most, got %d meshes" % meshes.size())
	car.free()


func test_pickup_paints_every_bed_panel() -> void:
	# Arrange
	var truck: Car = load("res://scenes/vehicles/pickup.tscn").instantiate()
	truck.audio_enabled = false
	truck.freeze = true

	# Act
	spawn(truck)
	var panels := truck.find_children("BedPanel*", "MeshInstance3D", true, false)

	# Assert
	assert_true(panels.size() == 4, "found %d bed panels" % panels.size())
	for panel in panels:
		assert_true((panel as MeshInstance3D).get_instance_shader_parameter("paint") == truck.paint, "%s not painted" % panel.name)
	truck.free()


func test_hand_made_model_replaces_generated_body() -> void:
	# Arrange: a minimal glTF with a Body mesh, in a temporary model folder.
	var dir := "user://test_car_models"
	DirAccess.make_dir_recursive_absolute(dir)
	var scene := Node3D.new()
	scene.name = "Sedan"
	var body := MeshInstance3D.new()
	body.name = "Body"
	var box := BoxMesh.new()
	box.size = Vector3(2.0, 0.8, 5.2)
	box.subdivide_width = 4
	box.subdivide_depth = 10
	body.mesh = box
	scene.add_child(body)
	body.owner = scene
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(scene, state)
	document.write_to_filesystem(state, dir + "/sedan.glb")
	scene.free()
	var saved_dirs := CarModels.search_dirs
	CarModels.search_dirs = [dir]
	CarModels.clear_cache()

	# Act
	var car := _styled_car(CarBodyBuilder.Style.SEDAN)
	var size := (car.get_node("Body") as MeshInstance3D).mesh.get_aabb().size

	# Assert
	CarModels.search_dirs = saved_dirs
	CarModels.clear_cache()
	DirAccess.remove_absolute(dir + "/sedan.glb")
	DirAccess.remove_absolute(dir)
	assert_true(size.is_equal_approx(Vector3(2.0, 0.8, 5.2)), "model body not used: %s" % size)
	assert_true(not (car.get_node("Cabin") as Node3D).visible, "cabin should hide when the model has none")
	car.free()


func test_bodies_taper_toward_both_ends() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var p := CarBodyBuilder.profile(style)
		var half: float = p.length * 0.5
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(CarShape.taper(p, -half) < 0.97 and CarShape.taper(p, half) < 0.99, "%s is a box" % name)
		assert_almost(CarShape.taper(p, 0.0), 1.0, "%s narrows at the doors" % name, 1e-6)
		assert_true(CarShape.end_inset(p, -1.0, 0.8, 0.0) > CarShape.end_inset(p, -1.0, 0.0, 0.0) + 0.02, "%s has a flat nose" % name)


func test_fenders_stand_above_the_hood() -> void:
	# Arrange
	var p := CarBodyBuilder.profile(CarBodyBuilder.Style.MUSCLE)
	var section := CarShape._body_section(0.97, -0.5, 0.28, p, -1.6)

	# Act: highest point over the fender, lowest between it and the bulge.
	var fender := -INF
	var valley := INF
	for point in section:
		if point.y > 0.2 and point.x > 0.8:
			fender = maxf(fender, point.y)
		elif point.y > 0.2 and point.x > 0.45 and point.x < 0.7:
			valley = minf(valley, point.y)

	# Assert
	assert_true(fender > valley + 0.005, "hood isn't set between the fenders (%.3f, %.3f)" % [fender, valley])


func test_torn_off_hood_keeps_its_own_panel() -> void:
	# Arrange / Act
	var car := _styled_car(CarBodyBuilder.Style.SEDAN)
	var body := car.get_node("Body") as MeshInstance3D

	# Assert
	for lid in CarBodyBuilder.lids_of(car):
		for param in ["panel", "side_panels", "seams"]:
			assert_true(lid.get_instance_shader_parameter(param) == body.get_instance_shader_parameter(param), "%s lost %s" % [lid.name, param])
	car.free()


func test_number_is_painted_on_the_skin_so_dents_cannot_hide_it() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange / Act
		var car := _styled_car(style)

		# Assert
		for part in ["Body", "Cabin"]:
			var painted: Vector4 = (car.get_node(part) as MeshInstance3D).get_instance_shader_parameter("number")
			assert_true(painted.z == 4.0 and painted.w == 2.0, "style %d %s number: %s" % [style, part, painted])
		assert_true(car.find_children("*", "Label3D", true, false).is_empty(), "style %d number floats off the skin" % style)
		car.free()


func test_roof_rails_are_part_of_the_cabin_so_they_bend_with_it() -> void:
	# Arrange
	var car := _styled_car(CarBodyBuilder.Style.VAN)
	var bare := CarShape.cabin(CarBodyBuilder.profile(CarBodyBuilder.Style.VAN).cabin)

	# Act
	var built := (car.get_node("Cabin") as MeshInstance3D).mesh

	# Assert
	var count := func(mesh: Mesh) -> int: return mesh.surface_get_array_len(0)
	assert_true(count.call(built) > count.call(bare), "no rails in the cabin mesh")


func test_side_has_a_pressed_line_with_a_vertex_on_it() -> void:
	# Arrange
	var p := CarBodyBuilder.profile(CarBodyBuilder.Style.MUSCLE)
	var bottom := -0.54
	var top := 0.35
	var belt: float = bottom + (top - bottom) * p.line

	# Act
	var nearest := Vector2.INF
	var widest := 0.0
	for point in CarShape._body_section(p.half_width, bottom, top, p):
		widest = maxf(widest, point.x)
		if point.x > 0.8 and absf(point.y - belt) < absf(nearest.y - belt):
			nearest = point

	# Assert
	assert_true(absf(nearest.y - belt) < 0.01, "nearest vertex is %.3f m off the line" % absf(nearest.y - belt))
	assert_almost(nearest.x, widest, "the line isn't what stands out furthest", 0.001)


func test_no_two_styles_share_a_nose() -> void:
	# Arrange / Act: everything that dresses a nose, per style.
	var seen := {}
	for style in CarBodyBuilder.STYLES:
		var p := CarBodyBuilder.profile(style)
		seen[str([p.front, p.lights, p.grille])] = true

	# Assert
	assert_true(seen.size() == CarBodyBuilder.STYLES.size(), "only %d different noses" % seen.size())


func test_every_style_has_its_own_grille_or_lamps() -> void:
	var seen := {}
	for style in CarBodyBuilder.STYLES:
		var p := CarBodyBuilder.profile(style)
		seen[p.grille] = seen.get(p.grille, 0) + 1

	assert_true(seen.size() == CarBodyBuilder.STYLES.size(), "grilles shared: %s" % seen)


func test_wing_trim_sits_on_the_wing() -> void:
	# Vents and badges are part of the panel, so nothing may hang off it.
	for style in CarBodyBuilder.STYLES:
		var car := _styled_car(style)
		for wheel in ["FL", "RL", "RR"]:
			var wing := car.get_node("Details/Wing%s/Wing" % wheel) as MeshInstance3D
			var bounds := wing.mesh.get_aabb()
			var furthest := maxf(absf(bounds.position.x), absf(bounds.end.x))
			assert_true(furthest < 1.06, "%s %s reaches %.2f m out" % [CarBodyBuilder.STYLE_NAMES[style], wheel, furthest])
		car.free()


func test_side_markers_leave_with_their_panel() -> void:
	# Arrange / Act
	var car := _styled_car(CarBodyBuilder.Style.SEDAN)
	var colors: PackedColorArray = (car.get_node("Details/WingFL/Wing") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var amber := 0
	for color in colors:
		if color.is_equal_approx(CarBodyBuilder.MARKER_AMBER) or (color.r > 0.9 and color.b < 0.1 and color.g < 0.5):
			amber += 1

	# Assert
	assert_true(amber > 0, "the front wing has no marker lamp")
	car.free()


func test_no_two_styles_share_an_outline() -> void:
	# Arrange / Act: what you'd recognise a car by from far off.
	var seen := {}
	for style in CarBodyBuilder.STYLES:
		var p := CarBodyBuilder.profile(style)
		seen[str(p.top)] = true
		seen[str([p.cabin.length, p.cabin.height, p.cabin.quarter, p.cabin.rear_rake])] = true

	# Assert
	assert_true(seen.size() == CarBodyBuilder.STYLES.size() * 2, "styles share a body or a cabin")


func test_wheel_openings_clear_the_tyre() -> void:
	const TYRE := 0.36
	var openings: Array = CarBodyBuilder.STYLES.keys().map(func(style: int) -> Dictionary: return CarBodyBuilder.profile(style))
	openings.append(CarBodyBuilder.PICKUP)
	for p in openings:
		for i in 13:
			var edge := CarBodyBuilder.arch_edge(p, false, 0.45, PI * i / 12.0)
			assert_true(edge.length() >= 0.449, "front opening pinches the wheel at %d (%.3f m)" % [i, edge.length()])
		# Rear wheels don't steer, so metal may hang over them, but not ahead
		# of or behind them.
		var ends := [CarBodyBuilder.arch_edge(p, true, 0.45, 0.0), CarBodyBuilder.arch_edge(p, true, 0.45, PI)]
		for end in ends:
			assert_true(absf(end.x) > TYRE + 0.05, "rear opening is too short: %s" % end)


func test_nose_and_hood_meet_without_holes() -> void:
	# The nose is filled in with rows straight across, so the outline above
	# the shoulder must climb all the way to the middle.
	for style in CarBodyBuilder.STYLES:
		var p := CarBodyBuilder.profile(style)
		for end in [-1.0, 1.0]:
			var z: float = end * p.length * 0.5
			var section := CarShape._body_section(0.9, -0.35, 0.25, p, z)
			for i in range(section.size() / 4, section.size() / 2):
				if section[i].x < 0.88:
					assert_true(section[i + 1].y >= section[i].y - 0.0005, "%s dips at x = %.2f on end %d" % [CarBodyBuilder.STYLE_NAMES[style], section[i].x, end])


func test_van_driver_sits_over_the_front_wheels() -> void:
	# Arrange
	var arch := Vector4(-1.5, 1.5, -0.37, 0.45)

	# Act
	var van := CabInterior.plan(CarBodyBuilder.profile(CarBodyBuilder.Style.VAN), arch)

	# Assert: far forward, on a floor above the wheel wells, behind a window.
	assert_true(van.hip.z < -0.5, "driver sits back at %.2f" % van.hip.z)
	assert_true(van.floor > arch.z + arch.w, "the floor is cut by the wheel wells")
	var c: Dictionary = CarBodyBuilder.profile(CarBodyBuilder.Style.VAN).cabin
	assert_true(van.hip.z < c.z - c.length * 0.5 + CarBodyBuilder.STYLES[CarBodyBuilder.Style.VAN].doors[2] * c.length, "driver sits behind sheet metal")


func test_scoop_and_spoiler_are_part_of_their_lids() -> void:
	# Arrange / Act
	var car := _styled_car(CarBodyBuilder.Style.MUSCLE)

	# Assert: raised above the plain lid, in the same mesh.
	for path in ["Details/HoodPanel", "Details/TrunkPanel"]:
		assert_true(car.get_node(path).get_child_count() == 1, "%s has extra meshes" % path)
	var hood := (car.get_node("Details/HoodPanel/Hood") as MeshInstance3D).mesh.get_aabb()
	assert_true(hood.end.y > 0.4, "no scoop on the hood (%.2f m)" % hood.end.y)
	car.free()


func test_headlamp_glass_faces_forward() -> void:
	# Arrange
	var parts := CarParts.new()

	# Act
	parts.lens(Vector3.ZERO, Vector2(0.1, 0.1), 2.0, Color.WHITE)
	var arrays := parts.lamps.commit().surface_get_arrays(0)

	# Assert: every triangle clockwise seen from ahead (-Z), Godot's front.
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for t in range(0, v.size(), 3):
		assert_true((v[t + 1] - v[t]).cross(v[t + 2] - v[t]).z > 0.0, "triangle %d faces into the car" % (t / 3))


func test_screens_curve_round_to_the_pillars_and_over_into_the_roof() -> void:
	for style in CarBodyBuilder.STYLES:
		var c: Dictionary = CarBodyBuilder.profile(style).cabin
		for end in [-1.0, 1.0]:
			var middle: float = CarShape.cabin_end(c, end, 0.0, 0.5) * end
			var edge: float = CarShape.cabin_end(c, end, CarShape.cabin_side(c, 0.5), 0.5) * end
			var chord: float = (CarShape.cabin_end(c, end, 0.0, 0.0) + CarShape.cabin_end(c, end, 0.0, 1.0)) * 0.5 * end
			assert_true(is_equal_approx(middle - edge, CarShape.glass_bow(c, end)), "style %d end %d wraps %.3f" % [style, end, middle - edge])
			assert_true(middle - chord > 0.02, "style %d end %d is flat from sill to roof" % [style, end])


func test_cabin_skin_has_no_holes() -> void:
	for style in CarBodyBuilder.STYLES:
		var arrays := CarShape.cabin(CarBodyBuilder.profile(style).cabin).surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		# Every edge is walked once each way when all triangles face out.
		var walked := {}
		for t in range(0, indices.size(), 3):
			for k in 3:
				var from := Vector3i((vertices[indices[t + k]] * 1000.0).round())
				var to := Vector3i((vertices[indices[t + (k + 1) % 3]] * 1000.0).round())
				if from != to:
					walked[[from, to]] = true
		var open := walked.keys().filter(func(edge: Array) -> bool: return not walked.has([edge[1], edge[0]]))
		assert_true(open.size() < 8, "style %d has %d open edges" % [style, open.size()])


func test_styles_span_four_decades() -> void:
	var eras := {}
	for style in CarBodyBuilder.STYLES:
		var era: int = CarBodyBuilder.profile(style).era
		eras[era] = eras.get(era, 0) + 1
		assert_true(CarBodyBuilder.PERIOD_PAINTS.has(era), "no factory colours for %d" % era)

	assert_true(eras.has(1970) and eras.has(1980) and eras.has(1990) and eras.has(2000), "decades: %s" % eras)
	assert_true(NET_SESSION.STYLE_COUNT == CarBodyBuilder.STYLE_NAMES.size(), "the network allows %d styles of %d" % [NET_SESSION.STYLE_COUNT, CarBodyBuilder.STYLE_NAMES.size()])
	assert_true(CarBodyBuilder.STYLES.size() == CarBodyBuilder.STYLE_NAMES.size(), "a style has no shape")


func test_later_cars_have_plastic_bumpers_that_never_rust() -> void:
	for style in CarBodyBuilder.STYLES:
		if not CarBodyBuilder.is_modern(CarBodyBuilder.profile(style)):
			continue
		for number in 8:
			# Different numbers get different junkyard panels.
			var car := load("res://scenes/vehicles/sedan.tscn").instantiate() as Car
			car.body_style = style
			car.number = number
			tree.root.add_child(car)
			for end in ["FrontBumper", "RearBumper"]:
				var cover := car.get_node_or_null("Details/%s/PaintTrim" % end) as MeshInstance3D
				assert_true(cover != null and car.get_node_or_null("Details/%s/Chrome" % end) == null, "%s %s isn't a painted cover" % [CarBodyBuilder.STYLE_NAMES[style], end])
				if cover == null:
					continue
				for color in cover.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray:
					if absf(color.a - 0.33) < 0.02:
						assert_true(false, "%s has a rusty plastic bumper" % CarBodyBuilder.STYLE_NAMES[style])
						break
			car.free()


func test_wrapped_lamps_stay_on_the_skin() -> void:
	for style in CarBodyBuilder.STYLES:
		var p := CarBodyBuilder.profile(style)
		if p.lights != "wrap":
			continue
		for spec in [[-1.0, p.lamp_wrap], [1.0, p.tail_wrap]]:
			var last := CarBodyBuilder.corner_point(p, spec[0], 1.0, -spec[1][0], 0.05)
			for i in range(1, 21):
				var at := CarBodyBuilder.corner_point(p, spec[0], 1.0, lerpf(-spec[1][0], spec[1][1], i / 20.0), 0.05)
				# No jump where the face turns into the side.
				assert_true(at.distance_to(last) < 0.06, "%s lamp jumps %.3f m" % [CarBodyBuilder.STYLE_NAMES[style], at.distance_to(last)])
				assert_true(absf(at.x) <= p.half_width + 0.03 and absf(at.z) <= p.length * 0.5 + 0.001, "%s lamp leaves the body" % CarBodyBuilder.STYLE_NAMES[style])
				last = at
