# SPDX-License-Identifier: GPL-3.0-or-later
# The photoreal trial's cars have to do all that the generated ones do.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _car(style: int, photoreal := true) -> Car:
	PhotorealCar.forced = photoreal
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.show_damage = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _shader_of(car: Node, path: String) -> String:
	var instance := car.get_node(path) as MeshInstance3D
	return (instance.material_override as ShaderMaterial).shader.resource_path.get_file()


func test_photoreal_car_off_keeps_the_generated_sedan() -> void:
	var car := _car(CarBodyBuilder.Style.SEDAN, false)
	await physics_frames(2)

	assert_true(_shader_of(car, "Body") != "car_paint_photo.gdshader", "the sedan is photoreal without being asked for")
	assert_true(_shader_of(car, "Wheels/FL/Tire") == "car_tire.gdshader", "photoreal wheels without being asked for")


func test_photoreal_car_on_leaves_other_styles_alone() -> void:
	var car := _car(CarBodyBuilder.Style.COUPE)
	await physics_frames(2)

	assert_true(_shader_of(car, "Body") != "car_paint_photo.gdshader", "the coupe is photoreal too")
	assert_true(_shader_of(car, "Wheels/FL/Tire") == "car_tire.gdshader", "the coupe has photoreal wheels")


func test_photoreal_car_has_every_part_that_can_come_off() -> void:
	for style: int in PhotorealCar.BODIES:
		var plain := _car(style, false)
		var car := _car(style)
		await physics_frames(2)

		var title := CarBodyBuilder.style_name(style)
		assert_true(_shader_of(car, "Body") == "car_paint_photo.gdshader", "%s: the switch does nothing" % title)
		for part in plain.get_node("Details").get_children():
			if part.has_meta("loose_zone"):
				var same := car.get_node_or_null("Details/" + str(part.name))
				assert_true(same != null and same.has_meta("loose_zone"), "%s: %s can't come off" % [title, part.name])
		assert_true(car.get_node_or_null("Details/Lamps") != null, "%s: no lamps" % title)


func test_photoreal_car_hit_dents_and_keeps_its_coarser_versions() -> void:
	for style: int in PhotorealCar.BODIES:
		# Arrange
		var car := _car(style)
		await physics_frames(2)
		var body: Dictionary = (car.get_node("DamageVisuals") as DamageVisuals)._meshes[0]
		var before: PackedVector3Array = body.original

		# Act
		car.impacted.emit(Vector3(-0.96, 0.0, 0.3), Vector3(1.0, 0.0, 0.0), 8000.0, 25.0)
		await physics_frames(60)

		# Assert
		var title := CarBodyBuilder.style_name(style)
		var deepest := 0.0
		for i in before.size():
			deepest = maxf(deepest, before[i].distance_to(body.current[i]))
		assert_true(deepest > 0.03, "%s: the door only moved %.3f m" % [title, deepest])
		assert_true(not (body.lods as Dictionary).is_empty(), "%s: no coarser versions to begin with" % title)
		var surface := RenderingServer.mesh_get_surface((body.mesh as ArrayMesh).get_rid(), 0)
		assert_true((surface.get("lods", []) as Array).size() == body.lods.size(), "%s: the dent lost the coarser versions" % title)


func test_photoreal_car_stays_within_the_size_of_the_generated_one() -> void:
	for style: int in PhotorealCar.BODIES:
		var boxes: Array[AABB] = []
		for photoreal in [false, true]:
			var car := _car(style, photoreal)
			await physics_frames(2)
			boxes.append((car.get_node("Body") as MeshInstance3D).get_aabb().merge((car.get_node("Cabin") as MeshInstance3D).transform * (car.get_node("Cabin") as MeshInstance3D).get_aabb()))

		# What it bumps into is the same box for both.
		var title := CarBodyBuilder.style_name(style)
		assert_true(absf(boxes[0].size.x - boxes[1].size.x) < 0.12, "%s: %.2f m wide, not %.2f" % [title, boxes[1].size.x, boxes[0].size.x])
		assert_true(absf(boxes[0].end.y - boxes[1].end.y) < 0.08, "%s: the roof is at %.2f m, not %.2f" % [title, boxes[1].end.y, boxes[0].end.y])


func test_photoreal_car_wheels_have_the_radius_the_physics_uses() -> void:
	for style: int in PhotorealCar.BODIES:
		var car := _car(style)
		await physics_frames(2)

		for wheel: String in CarBodyBuilder.WHEEL_NAMES:
			var tire := car.get_node("Wheels/%s/Tire" % wheel) as MeshInstance3D
			var radius := (tire.transform * tire.mesh.get_aabb()).size.y * 0.5
			assert_true(absf(radius - car.wheel_radius) < 0.01, "%s: %s has a radius of %.3f m, not %.3f" % [CarBodyBuilder.style_name(style), wheel, radius, car.wheel_radius])


func test_photoreal_car_every_style_draws_no_more_parts_than_the_sedan() -> void:
	var counts := {}
	for style: int in PhotorealCar.BODIES:
		var car := _car(style)
		await physics_frames(2)
		counts[style] = car.get_node("Details").find_children("*", "MeshInstance3D", true, false).filter(func(part: Node) -> bool: return not "/Driver/" in str(car.get_path_to(part))).size()

	for style: int in counts:
		assert_true(counts[style] <= counts[CarBodyBuilder.Style.SEDAN], "%s is drawn in %d parts, the sedan in %d" % [CarBodyBuilder.style_name(style), counts[style], counts[CarBodyBuilder.Style.SEDAN]])


func test_photoreal_car_paint_job_goes_over_its_paint() -> void:
	var picture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var plain := PhotorealCar.material()
	var painted := PhotorealCar.material(picture)

	assert_true(painted != plain and painted.get_shader_parameter("art") == picture, "the picture isn't on the car")
	PhotorealCar.forget_art(picture)
	assert_true(PhotorealCar.material(picture) != painted, "an old picture is kept for ever")
	PhotorealCar.forget_art(picture)


func test_photoreal_car_styles_have_materials_of_their_own() -> void:
	var sedan := PhotorealCar.material(null, CarBodyBuilder.Style.SEDAN)
	var muscle := PhotorealCar.material(null, CarBodyBuilder.Style.MUSCLE)

	assert_true(sedan.get_shader_parameter("sheet_mask") != muscle.get_shader_parameter("sheet_mask"), "both wear the sedan's sheet")
	assert_true(sedan.get_shader_parameter("rust_map") == muscle.get_shader_parameter("rust_map"), "the scans are loaded twice")
