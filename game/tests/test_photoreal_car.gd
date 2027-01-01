# SPDX-License-Identifier: GPL-3.0-or-later
# The photoreal trial's cars have to do all that the generated ones do.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PICKUP := preload("res://scenes/vehicles/pickup.tscn")


func _car(style: int, photoreal := true) -> Car:
	PhotorealCar.forced = photoreal
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.show_damage = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _truck(photoreal := true) -> Car:
	PhotorealCar.forced = photoreal
	var truck: Car = PICKUP.instantiate()
	truck.audio_enabled = false
	spawn(truck)
	PhotorealCar.forced = false
	return truck


## The derby cars there are models of.
func _styles() -> Array:
	return PhotorealCar.BODIES.keys().filter(func(style: int) -> bool: return style != PhotorealCar.TRUCK)


func _shader_of(car: Node, path: String) -> String:
	var instance := car.get_node(path) as MeshInstance3D
	return (instance.material_override as ShaderMaterial).shader.resource_path.get_file()


func test_photoreal_car_off_keeps_the_generated_sedan() -> void:
	var car := _car(CarBodyBuilder.Style.SEDAN, false)
	await physics_frames(2)

	assert_true(_shader_of(car, "Body") != "car_paint_photo.gdshader", "the sedan is photoreal without being asked for")
	assert_true(_shader_of(car, "Wheels/FL/Tire") == "car_tire.gdshader", "photoreal wheels without being asked for")


func test_photoreal_car_wanted_without_a_model_says_no() -> void:
	PhotorealCar.forced = true
	var ours := PhotorealCar.wanted(CarBodyBuilder.Style.COUPE)
	var modded := PhotorealCar.wanted(CarBodyBuilder.Style.size() + 100)
	PhotorealCar.forced = false

	assert_true(ours, "there is a model of the coupe")
	assert_true(not modded, "a car from a mod has none")


func test_photoreal_wagon_has_wood_and_the_sedan_has_none() -> void:
	var wagon := PhotorealCar.material(null, CarBodyBuilder.Style.WAGON)
	var sedan := PhotorealCar.material(null, CarBodyBuilder.Style.SEDAN)

	var wood: Vector4 = wagon.get_shader_parameter("wood")
	assert_true(wood.z > wood.y, "nowhere to put the wood")
	assert_true(sedan.get_shader_parameter("wood") == null, "the sedan is panelled too")


func test_photoreal_car_has_every_part_that_can_come_off() -> void:
	for style: int in _styles():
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


func test_photoreal_car_later_styles_right_mirror_comes_off_on_the_right() -> void:
	for style: int in [CarBodyBuilder.Style.WEDGE, CarBodyBuilder.Style.ECONOBOX, CarBodyBuilder.Style.COMPACT, CarBodyBuilder.Style.MINIVAN, CarBodyBuilder.Style.SUV, CarBodyBuilder.Style.FLEET, CarBodyBuilder.Style.CRUISER, CarBodyBuilder.Style.MIDSIZE]:
		var car := _car(style)
		await physics_frames(2)

		var mirror := car.get_node_or_null("Details/MirrorR") as Node3D
		assert_true(mirror != null and mirror.get_meta("loose_zone") == Car.Zone.RIGHT, "%s: no mirror to lose on the right" % CarBodyBuilder.style_name(style))


func test_photoreal_car_hit_dents_and_keeps_its_coarser_versions() -> void:
	for style: int in _styles():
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
	for style: int in _styles():
		var boxes: Array[AABB] = []
		for photoreal in [false, true]:
			var car := _car(style, photoreal)
			await physics_frames(2)
			boxes.append((car.get_node("Body") as MeshInstance3D).get_aabb().merge((car.get_node("Cabin") as MeshInstance3D).transform * (car.get_node("Cabin") as MeshInstance3D).get_aabb()))

		# What it bumps into is the same box for both.
		var title := CarBodyBuilder.style_name(style)
		assert_true(absf(boxes[0].size.x - boxes[1].size.x) < 0.12, "%s: %.2f m wide, not %.2f" % [title, boxes[1].size.x, boxes[0].size.x])
		assert_true(absf(boxes[0].end.y - boxes[1].end.y) < 0.08, "%s: the roof is at %.2f m, not %.2f" % [title, boxes[1].end.y, boxes[0].end.y])


func test_photoreal_fleet_car_has_some_hub_caps_left() -> void:
	var car := _car(CarBodyBuilder.Style.FLEET)
	var cap := PhotorealCar.mesh_of("WheelDish", CarBodyBuilder.Style.FLEET)

	var capped := 0
	for i in 10:  # which ones are lost goes by the car's name
		car.name = "Taxi%d" % i
		PhotorealCar.dress_wheels(car)
		capped += CarBodyBuilder.WHEEL_NAMES.filter(func(wheel: String) -> bool: return (car.get_node("Wheels/%s/Tire" % wheel) as MeshInstance3D).mesh == cap).size()

	assert_true(capped > 10 and capped < 40, "%d of 40 wheels have their cap" % capped)


func test_photoreal_car_wheels_have_the_radius_the_physics_uses() -> void:
	for style: int in _styles():
		var car := _car(style)
		await physics_frames(2)

		for wheel: String in CarBodyBuilder.WHEEL_NAMES:
			var tire := car.get_node("Wheels/%s/Tire" % wheel) as MeshInstance3D
			var radius := (tire.transform * tire.mesh.get_aabb()).size.y * 0.5
			assert_true(absf(radius - car.wheel_radius) < 0.01, "%s: %s has a radius of %.3f m, not %.3f" % [CarBodyBuilder.style_name(style), wheel, radius, car.wheel_radius])


func test_photoreal_car_every_style_draws_no_more_parts_than_the_sedan() -> void:
	var counts := {}
	for style: int in _styles():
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


func test_photoreal_car_leaves_small_and_hidden_parts_out_of_ray_tracing() -> void:
	var car := _car(CarBodyBuilder.Style.SEDAN)
	await physics_frames(2)

	for path in ["Wheels/FL/Spoke", "Lights/Glare", "Details/MirrorL/PaintTrim", "Details/Exhaust/PaintTrim"]:
		assert_true(car.get_node(path).has_meta(RayScene.APART), "rays keep up with %s" % path)
	for path in ["Body", "Details/HoodPanel/Hood", "Details/Lamps"]:
		assert_true(not car.get_node(path).has_meta(RayScene.APART), "rays miss %s" % path)


func test_photoreal_truck_off_keeps_the_generated_one() -> void:
	var truck := _truck(false)
	await physics_frames(2)

	assert_true(_shader_of(truck, "Body") != "car_paint_photo.gdshader", "the truck is photoreal without being asked for")


func test_photoreal_truck_fits_where_the_generated_one_was() -> void:
	# Arrange
	var plain := _truck(false)
	var truck := _truck()
	await physics_frames(2)

	# Act
	var boxes: Array[AABB] = []
	var reach: Array[float] = []  # with the mirrors, which are parts of different meshes
	for each: Car in [plain, truck]:
		var body := each.get_node("Body") as MeshInstance3D
		var cabin := each.get_node("Cabin") as MeshInstance3D
		var box := body.transform * body.get_aabb()
		var width := box.size.x  # the new cab has its mirrors on
		box = box.merge(cabin.transform * cabin.get_aabb())
		box.size.x = width
		boxes.append(box)
		var widest := 0.0
		for part: MeshInstance3D in each.find_children("*", "MeshInstance3D", true, false):
			var path := str(each.get_path_to(part))
			if part.mesh != null and (path == "Cabin" or path.begins_with("Details/")) and not "/Driver/" in path:
				widest = maxf(widest, (each.global_transform.affine_inverse() * part.global_transform * part.get_aabb()).end.x)
		reach.append(widest)
	var were := CarLights.lamps_of(plain.get_node("Details/Lamps") as MeshInstance3D)
	var are := CarLights.lamps_of(truck.get_node("Details/Lamps") as MeshInstance3D)

	# Assert
	assert_true(_shader_of(truck, "Body") == "car_paint_photo.gdshader", "the switch does nothing")
	for axis in 3:
		assert_almost(boxes[1].size[axis], boxes[0].size[axis], "size along %d" % axis, 0.12)
	assert_true(reach[1] <= reach[0] + 0.01, "it sticks out to %.2f, not %.2f" % [reach[1], reach[0]])
	for i in 2:
		assert_true(were[i].distance_to(are[i]) < 0.06, "headlamp %d moved from %s to %s" % [i, were[i], are[i]])


func test_photoreal_truck_has_a_beacon_on_its_rack() -> void:
	var truck := _truck()
	await physics_frames(2)

	var box := (truck.get_node("Details/Lamps") as MeshInstance3D).get_aabb()
	assert_almost(box.end.y, 1.458, "top of the beacon", 0.02)


func test_photoreal_truck_is_drawn_in_fewer_parts() -> void:
	var counts: Array[int] = []
	for photoreal in [false, true]:
		var truck := _truck(photoreal)
		await physics_frames(2)
		counts.append(truck.get_node("Details").find_children("*", "MeshInstance3D", true, false).filter(func(part: Node) -> bool: return not "/Driver/" in str(truck.get_path_to(part))).size())

	assert_true(counts[1] < counts[0] / 2, "%d parts instead of %d" % [counts[1], counts[0]])


func test_photoreal_car_neighbours_wear_different_plates() -> void:
	# Act
	var seeds := {}
	for i in 4:
		var car := _car(CarBodyBuilder.Style.SEDAN)
		seeds[(car.get_node("Details/PaintTrim") as MeshInstance3D).get_instance_shader_parameter("seed")] = true

	# Assert
	assert_true(seeds.size() > 1 and not seeds.has(null), "four sedans' plates come from %s" % [seeds.keys()])


func test_photoreal_car_paint_job_covers_the_plastic_bumpers() -> void:
	# Arrange
	PhotorealCar.forced = true
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.MINIVAN
	car.job = 0

	# Act
	spawn(car)
	PhotorealCar.forced = false

	# Assert
	var body := car.get_node("Body") as MeshInstance3D
	var bumper := car.get_node("Details/FrontBumper/PaintTrim") as MeshInstance3D
	assert_true(bumper.material_override == body.material_override, "the bumper isn't drawn with the job's sheet")
	assert_true(bumper.get_instance_shader_parameter("art_place") == body.get_instance_shader_parameter("art_place"), "the sheet lies elsewhere on the bumper")


func test_photoreal_car_snow_lands_on_lamps_and_mirrors() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SEDAN)
	car.gravity_scale = 0.0
	car.snow = 0.5

	# Act
	car.linear_velocity = Vector3(0.0, 0.0, -10.0)
	await physics_frames(5)
	car._grime_timer = 0.0
	await physics_frames(5)

	# Assert
	for path: String in ["Details/Lamps", "Details/FrontBumper/Lamps", "Details/MirrorL/PaintTrim", "Details/Exhaust/PaintTrim"]:
		var coat = (car.get_node(path) as MeshInstance3D).get_instance_shader_parameter("dirt_amount")
		assert_true(coat != null and coat >= 20.0, "%s has %s on it" % [path, coat])


func test_photoreal_car_prepared_reads_its_files_once() -> void:
	# Arrange
	var style: int = CarBodyBuilder.Style.VAN
	PhotorealCar._meshes.erase(PhotorealCar.BODIES[style].model)

	# Act
	PhotorealCar.prepare([style, style, 999])
	var reading := PhotorealCar._reading.duplicate()
	PhotorealCar.prepared()

	# Assert
	assert_true(reading == PhotorealCar.files_of(style), "reads %s" % [reading])
	assert_true(PhotorealCar._reading.is_empty(), "still reading")


func test_photoreal_car_every_style_has_its_files() -> void:
	for style: int in PhotorealCar.BODIES:
		for path in PhotorealCar.files_of(style):
			assert_true(ResourceLoader.exists(path), "no %s" % path)


## A car as the Ultra preset builds it.
func _ultra_car(style: int, number: int, job := -1) -> Car:
	PhotorealCar.forced = true
	PhotorealCar.forced_ultra = true
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = number
	car.job = job
	car.show_damage = true
	car.freeze = true
	spawn(car)
	PhotorealCar.forced = false
	PhotorealCar.forced_ultra = false
	return car


func test_car_history_same_number_is_the_same_everywhere() -> void:
	# Two players' games build the car on their own; only the number is shared.
	var here := _ultra_car(CarBodyBuilder.Style.SEDAN, 42)
	var there := _ultra_car(CarBodyBuilder.Style.SEDAN, 42)

	assert_true(here.name != there.name, "the same node twice proves nothing")
	for path in ["Body", "Cabin", "Details/HoodPanel/Hood", "Details/WingFL/Wing"]:
		for param in ["seed", "history", "rust_amount"]:
			var value = (here.get_node(path) as MeshInstance3D).get_instance_shader_parameter(param)
			assert_true(value != null and value == (there.get_node(path) as MeshInstance3D).get_instance_shader_parameter(param), "%s of %s differs" % [param, path])


func test_car_history_sixteen_cars_have_sixteen_pasts() -> void:
	var pasts := {}
	for number in range(1, 17):
		var life: Vector4 = PhotorealCar.history(number, CarBodyBuilder.Style.SEDAN).life
		pasts[life] = true
		for axis in 4:
			assert_true(life[axis] >= 0.0 and life[axis] <= 1.0, "number %d: %s" % [number, life])

	assert_true(pasts.size() == 16, "only %d different cars" % pasts.size())


func test_car_history_whole_car_shares_it() -> void:
	var car := _ultra_car(CarBodyBuilder.Style.SEDAN, 7)
	var body := car.get_node("Body") as MeshInstance3D

	for path in ["Cabin", "Details/HoodPanel/Hood", "Details/TrunkPanel/TrunkLid", "Details/PaintTrim"]:
		var part := car.get_node(path) as MeshInstance3D
		for param in ["seed", "history"]:
			assert_true(part.get_instance_shader_parameter(param) == body.get_instance_shader_parameter(param), "%s has another %s than the body" % [path, param])


func test_car_history_high_has_none() -> void:
	var car := _car(CarBodyBuilder.Style.SEDAN)

	assert_true(_shader_of(car, "Body") == "car_paint_photo.gdshader", "High is drawn with Ultra's paint")
	assert_true((car.get_node("Body") as MeshInstance3D).get_instance_shader_parameter("history") == null, "High cars have a history too")


func test_ultra_paint_on_every_painted_panel() -> void:
	var car := _ultra_car(CarBodyBuilder.Style.SEDAN, 3)

	for path in ["Body", "Cabin", "Details/HoodPanel/Hood", "Details/WingRL/Wing", "Details/FrontBumper/PaintTrim"]:
		assert_true(_shader_of(car, path) == "car_paint_ultra.gdshader", "%s is drawn with High's paint" % path)


func test_ultra_paint_torn_off_hood_keeps_its_history() -> void:
	# Arrange
	var car := _ultra_car(CarBodyBuilder.Style.SEDAN, 5)
	await physics_frames(2)
	var body := car.get_node("Body") as MeshInstance3D

	# Act
	var health := car.get_damage_state()
	health[Car.Zone.FRONT] = 0
	car.set_damage_state(health)
	await physics_frames(20)

	# Assert
	var hoods := tree.root.find_children("DebrisHoodPanel*", "RigidBody3D", true, false)
	assert_true(hoods.size() == 1, "%d hoods on the ground" % hoods.size())
	for hood in hoods:
		var metal := hood.get_node("Hood") as MeshInstance3D
		assert_true(metal.get_instance_shader_parameter("history") == body.get_instance_shader_parameter("history"), "it rusts like some other car's")
		hood.free()


func test_ultra_paint_under_lamps_reaches_old_and_new_materials() -> void:
	# Arrange
	PhotorealCar.forced_ultra = true
	var before := PhotorealCar.material(null, CarBodyBuilder.Style.SEDAN)
	var picture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))

	# Act
	PhotorealCar.under_lamps(1.0)
	var after := PhotorealCar.material(picture, CarBodyBuilder.Style.SEDAN)

	# Assert
	assert_true(before.get_shader_parameter("lamplit") == 1.0, "last round's paint shines as by day")
	assert_true(after.get_shader_parameter("lamplit") == 1.0, "fresh paint shines as by day")
	PhotorealCar.forget_art(picture)
	PhotorealCar.under_lamps(0.0)
	PhotorealCar.forced_ultra = false
