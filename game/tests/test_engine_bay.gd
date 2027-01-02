# SPDX-License-Identifier: GPL-3.0-or-later
# Each car has the engine it would really have, one that fits under its hood,
# sounds as many cylinders as it has, and is only drawn when it can be seen.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const SEEDS := 60


func _same(actual: Variant, expected: Variant, what: String) -> void:
	assert_true(actual == expected, "%s: %s, not %s" % [what, actual, expected])


func _car(style: int, photoreal := true, number := 5) -> Car:
	PhotorealCar.forced = photoreal
	var car: Car = SEDAN.instantiate()
	car.name = "EngineTest"
	car.body_style = style
	car.number = number
	car.show_damage = true
	car.freeze = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _hurt_nose(car: Car, health: int) -> void:
	var state := car.get_damage_state()
	state[Car.Zone.FRONT] = health
	car.set_damage_state(state)


func _bay(car: Car) -> EngineBay:
	return car.get_node_or_null("Details/EngineBay") as EngineBay


## Every style with every engine it can have.
func _fitted() -> Array[Array]:
	var all: Array[Array] = []
	for style: int in CarSpecs.SPECS:
		for kind: String in CarSpecs.SPECS[style].engines.values():
			all.append([style, kind])
	return all


func _points(style: int, kind: String, title := "Near") -> PackedVector3Array:
	var scene := (load(EngineBay.file_of(style, kind)) as PackedScene).instantiate()
	var mesh: Mesh = (scene.get_node(title) as MeshInstance3D).mesh
	var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	scene.free()
	return points


func test_every_style_has_an_engine_for_each_way_it_can_sound() -> void:
	for style: int in CarSpecs.SPECS:
		var engines: Dictionary = CarSpecs.SPECS[style].engines
		for voice: String in CarAudio.voices_for_style(style):
			var cylinders: int = CarAudio.VOICES[voice].cylinders
			assert_true(engines.has(cylinders), "%s can sound like %d cylinders but has no such engine" % [CarBodyBuilder.style_name(style), cylinders])
			_same(EngineBay.KINDS[engines.get(cylinders, "small_block")].cylinders, cylinders, "cylinders")


func test_engine_has_as_many_cylinders_as_the_car_sounds_like() -> void:
	for style: int in CarSpecs.SPECS:
		for seed_value in SEEDS:
			var heard := CarAudio.voice_for(style, false, seed_value).cylinders
			_same(EngineBay.KINDS[EngineBay.kind_for(style, seed_value)].cylinders, heard, "%s's cylinders" % CarBodyBuilder.style_name(style))


func test_front_driven_cars_have_their_engine_across() -> void:
	for pair in _fitted():
		var across: bool = EngineBay.KINDS[pair[1]].across
		_same(across, CarSpecs.SPECS[pair[0]].front_drive >= 1.0, "%s's engine across" % CarBodyBuilder.style_name(pair[0]))


func test_engine_same_name_and_number_is_the_same_everywhere() -> void:
	var one := _car(CarBodyBuilder.Style.SEDAN, true, 31)
	var kind := _bay(one).kind
	var past := EngineBay.history(31, CarBodyBuilder.Style.SEDAN, kind)
	one.free()
	var other := _car(CarBodyBuilder.Style.SEDAN, true, 31)

	_same(_bay(other).kind, kind, "engine")
	_same(EngineBay.history(31, CarBodyBuilder.Style.SEDAN, kind), past, "its past")
	_same((_bay(other).get_node("Near") as MeshInstance3D).get_instance_shader_parameter("block_paint"), past.block, "its paint")


func test_every_engine_has_its_files() -> void:
	var places: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EngineBay.FOLDER + "bays.json"))
	for pair in _fitted():
		var path := EngineBay.file_of(pair[0], pair[1])
		assert_true(ResourceLoader.exists(path), "no %s" % path)
		assert_true(places.has(path.get_file().get_basename()), "%s has no place" % path)


func test_every_engine_fits_under_the_hood_in_every_style() -> void:
	for pair in _fitted():
		var style: int = pair[0]
		var p := CarBodyBuilder.profile(style)
		var firewall: float = p.cabin.z - p.cabin.length * 0.5 - 0.06
		# How low the hood comes, in squares of 5 cm.
		var hood := {}
		for point: Vector3 in PhotorealCar.mesh_of("Hood", style).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var square := Vector2i(roundi(point.x * 20.0), roundi(point.z * 20.0))
			hood[square] = minf(hood.get(square, INF), point.y)
		for title in ["Near", "Far"]:
			var out := 0.0
			var worst := Vector3.ZERO
			var box := AABB(Vector3(0.0, 0.0, firewall), Vector3.ZERO)
			for point in _points(style, pair[1], title):
				box = box.expand(point)
				var over: float = point.y - hood.get(Vector2i(roundi(point.x * 20.0), roundi(point.z * 20.0)), INF)
				if over > out:
					out = over
					worst = point
			var name := "%s's %s (%s)" % [CarBodyBuilder.style_name(style), pair[1], title]
			assert_true(out <= 0.0, "%s comes %.3f m through the hood at %s" % [name, out, worst])
			assert_true(box.position.z > -float(p.length) * 0.5, "%s comes out of the nose: %s" % [name, box])
			assert_true(box.end.z < firewall + 0.13, "%s is in the cab: %s" % [name, box])
			assert_true(maxf(-box.position.x, box.end.x) < float(p.half_width), "%s comes out of the side: %s" % [name, box])
			assert_true(box.position.y > -0.56, "%s drags on the ground: %s" % [name, box])


func test_every_engine_is_clear_of_the_wheels() -> void:
	for pair in _fitted():
		var style: int = pair[0]
		var car := _car(style)
		var arch := CarBodyBuilder.arch_for(car)
		var inside := 0
		for point in _points(style, pair[1]):
			# The wheel housings are drums that start 0.56 m out.
			if absf(point.x) > 0.57 and Vector2(point.z - arch.x, point.y - arch.z).length() < arch.w - 0.02:
				inside += 1
		_same(inside, 0, "corners of %s's %s in the wheel housings" % [CarBodyBuilder.style_name(style), pair[1]])
		car.free()


func test_engine_under_a_shut_hood_is_hidden() -> void:
	var car := _car(CarBodyBuilder.Style.FLEET)
	await physics_frames(4)

	assert_true(not _bay(car).visible, "an engine nobody can see is drawn")


func test_engine_shows_when_the_hood_pops_open() -> void:
	var car := _car(CarBodyBuilder.Style.FLEET)
	_hurt_nose(car, 40)
	await physics_frames(10)

	assert_true(_bay(car).visible, "the hood is open over nothing")


func test_engine_shows_when_a_front_wing_is_gone() -> void:
	var car := _car(CarBodyBuilder.Style.FLEET)
	(car.get_node("Details/WingFR") as Node3D).visible = false
	await physics_frames(4)

	assert_true(_bay(car).visible, "nothing behind the missing wing")


func test_engine_goes_back_when_the_nose_is_crushed() -> void:
	var car := _car(CarBodyBuilder.Style.FLEET)
	car.arrive_damaged(PackedByteArray([8, 100, 100, 100, 60, 0, 100, 100, 100, 100]))
	await physics_frames(10)

	var near := _bay(car).get_node("Near") as MeshInstance3D
	var crushed: Vector4 = near.get_instance_shader_parameter("crushed")
	assert_true(crushed.y > 0.05, "the radiator stayed where it was: %s" % crushed)
	assert_true(crushed.w > 0.9, "nothing came loose: %s" % crushed)
	assert_true((near.get_instance_shader_parameter("shoved") as Vector4).z <= float(_bay(car)._place.room), "the engine is in the cab")


func test_engine_is_left_alone_by_dents_and_rays() -> void:
	var car := _car(CarBodyBuilder.Style.SEDAN)
	var near := _bay(car).get_node("Near") as MeshInstance3D
	var mesh := near.mesh
	_hurt_nose(car, 20)
	await physics_frames(10)

	# All cars with this engine share its mesh: the shader bends it.
	_same(near.mesh, mesh, "its mesh")
	assert_true(near.has_meta(RayScene.APART), "rays keep up with the engine")


func test_engine_prepared_reads_what_the_round_needs() -> void:
	PhotorealCar.forced = true
	EngineBay._meshes.clear()
	var cars := [{"style": CarBodyBuilder.Style.SEDAN, "number": 3}, {"style": CarBodyBuilder.Style.SUV, "number": 4}]
	EngineBay.prepare(cars)
	PhotorealCar.forced = false

	_same(EngineBay._reading.size(), 2, "being read")
	assert_true(EngineBay.file_of(CarBodyBuilder.Style.SUV, "late_v8") in EngineBay._reading, "read %s" % [EngineBay._reading])
	EngineBay.prepared()
	_same(EngineBay._reading.size(), 0, "still being read")


func test_plain_cars_have_a_simple_engine_of_the_right_kind() -> void:
	var engines_ := {}
	for style in [CarBodyBuilder.Style.MUSCLE, CarBodyBuilder.Style.COMPACT]:
		var car := _car(style, false)
		assert_true(_bay(car) == null, "a plain car has a modelled engine")
		engines_[style] = car.get_node("Details/RunningGear")._engine
	_same(engines_[CarBodyBuilder.Style.MUSCLE].cylinders, 8, "the muscle car's cylinders")
	assert_true(engines_[CarBodyBuilder.Style.COMPACT].across, "the compact's engine lies along it")


func test_engine_is_drawn_once_at_the_start_then_hidden() -> void:
	# So its shader is ready before the first hood flies off.
	var car := _car(CarBodyBuilder.Style.SUV)
	await physics_frames(2)

	FirstLook.begin(spawn(Node3D.new()), car)
	assert_true(_bay(car).visible, "the engine isn't drawn at the start")
	for i in FirstLook.FRAMES + 3:
		await tree.process_frame
	assert_true(not _bay(car).visible, "the engine stays drawn under a shut hood")
