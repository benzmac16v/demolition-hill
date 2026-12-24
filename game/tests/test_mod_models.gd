# SPDX-License-Identifier: GPL-3.0-or-later
# Models from mods: a good one is worn, driven, dented and torn apart like our
# own cars, and a bad one ends in a message.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const FOLDER := "user://test_mod_models"
const TUB := "res://assets/mods/example/cars/bathtub.glb"


func cleanup() -> void:
	super()
	if Mods.folder == FOLDER:
		_wipe(FOLDER)
		Mods.folder = "user://mods"
		Mods.found.clear()
		CarCatalog.unlist()
		AccessoryCatalog.unlist()
		ModModels.clear()


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_wipe(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _with_examples() -> void:
	_wipe(FOLDER)
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)
	assert_true(Mods.add_example() == OK, "couldn't write the example")
	Mods.refresh([])
	assert_true(Mods.found[0].problems.is_empty(), "problems: %s" % [Mods.found[0].problems])


func _car(style: int, accessories := []) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = 42
	car.accessories = accessories
	car.audio_enabled = false
	car.show_damage = true
	car.freeze = true
	spawn(car)
	return car


## A .glb with this JSON, and the tub's binary part or another.
func _glb(json: Dictionary, bin: PackedByteArray) -> PackedByteArray:
	var text := JSON.stringify(json).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(0x20)
	var out := StreamPeerBuffer.new()
	for number in [Glb.MAGIC, 2, 28 + text.size() + bin.size(), text.size(), Glb.JSON_CHUNK]:
		out.put_u32(number)
	out.put_data(text)
	out.put_u32(bin.size())
	out.put_u32(Glb.BIN_CHUNK)
	out.put_data(bin)
	return out.data_array


func test_the_bathtub_is_a_car_like_any_other() -> void:
	_with_examples()
	var car := _car(CarCatalog.find("example/bathtub"), [AccessoryCatalog.find("example/rubber_duck")])
	var body := car.get_node("Body") as MeshInstance3D
	assert_true(body.mesh.get_aabb().size.z < 4.6 and body.mesh.get_aabb().size.z > 3.8, "body %s" % body.mesh.get_aabb())
	assert_true(body.get_active_material(0).shader in [CarBodyBuilder.ART_SHADER, CarBodyBuilder.ART_SHADER_LITE], "the waves aren't on it")
	assert_true(not (car.get_node("Cabin") as Node3D).visible, "it has a roof")
	for path in ["Details/FrontBumper", "Details/RearBumper", "Details/Lamps", "Details/Cab"]:
		assert_true(car.has_node(path), "no %s" % path)
	assert_true((body.get_instance_shader_parameter("number") as Vector4).w == 2.0, "no number")
	var lamps := CarLights.lamps_of(car.get_node("Details/Lamps"))
	assert_true(lamps[0].x < -0.4 and lamps[1].x > 0.4 and lamps[0].z < -2.0, "its headlights are at %s" % [lamps])
	var duck := car.get_node("Details").get_children().filter(func(n): return n.name.begins_with("Accessory"))
	assert_true(duck.size() == 1 and duck[0].get_child_count() == 3, "the duck is %s" % [duck])
	assert_true((duck[0].get_child(0) as MeshInstance3D).mesh.get_aabb().get_center().z > 0.9, "the duck isn't on its mount")

	# Dent the side and wreck the nose.
	var before: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	car.impacted.emit(Vector3(0.75, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), 12000.0, 30.0)
	car.set_damage_state(PackedByteArray([0, 100, 100, 100, 100, 100, 100, 100, 100, 100]))
	for i in 40:
		await tree.process_frame
	await physics_frames(20)
	assert_true(body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != before, "it doesn't dent")
	assert_true((car.get_node("LooseParts") as LooseParts).piece_state("FrontBumper") == LooseParts.State.GONE, "its bumper holds on")
	assert_true(before == _car(car.body_style).get_node("Body").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX], "the next one comes dented")


func test_without_the_model_it_still_drives_the_same() -> void:
	_with_examples()
	var tub := CarCatalog.find("example/bathtub")
	var with := _car(tub)
	Mods.refresh(["example"])
	assert_true(ModModels.car(tub).is_empty(), "a mod that's off still shows its model")
	var without := _car(tub, [CarCatalog.unpack({"accessories": [{"id": "example/rubber_duck", "recipe": FileAccess.get_file_as_string("res://assets/mods/example/accessories/rubber_duck.json")}]}).accessories[0]])
	assert_true(without.has_node("Details/HoodPanel"), "no car in its place")
	for property in ["wheelbase", "track_width", "body_size", "inertia", "engine_torque_scale"]:
		assert_true(property == "inertia" or with.get(property) == without.get(property), "%s: %s and %s" % [property, with.get(property), without.get(property)])
	assert_true((with.get_node("LowerCollider") as CollisionShape3D).shape.size == (without.get_node("LowerCollider") as CollisionShape3D).shape.size, "another collider")
	assert_almost(without.mass, with.mass + 6.0, "mass", 0.1)


func test_models_come_in_zips_and_beside_loose_files() -> void:
	_wipe(FOLDER)
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var tub := FileAccess.get_file_as_bytes(TUB)
	var recipe := FileAccess.get_file_as_string(TUB.get_basename() + ".json")
	var zip := ZIPPacker.new()
	zip.open(FOLDER.path_join("zipped.zip"))
	for file: Array in [["zipped/cars/bathtub.json", recipe.to_utf8_buffer()], ["zipped/cars/bathtub.glb", tub]]:
		zip.start_file(file[0])
		zip.write_file(file[1])
		zip.close_file()
	zip.close()
	FileAccess.open(FOLDER.path_join("loose.json"), FileAccess.WRITE).store_string(recipe)
	FileAccess.open(FOLDER.path_join("bathtub.glb"), FileAccess.WRITE).store_buffer(tub)
	FileAccess.open(FOLDER.path_join("lost.json"), FileAccess.WRITE).store_string(recipe.replace("bathtub.glb", "gone.glb"))
	Mods.refresh([])
	for mod in Mods.found:
		assert_true(mod.cars.size() == 1, "%s has %d cars" % [mod.id, mod.cars.size()])
		assert_true(ModModels.car(mod.cars[0]).is_empty() == (mod.id == "lost"), "%s: %s" % [mod.id, mod.problems])
		assert_true(mod.problems.is_empty() != (mod.id == "lost"), "%s: %s" % [mod.id, mod.problems])


func test_names_say_what_an_object_is() -> void:
	for pair in [["Body", "body"], ["Hood.001", "hood"], ["hood_2", "hood"], ["Front Bumper_chrome", "frontbumper"], ["HeadLamp_L", "headlamp"], ["Mount_Roof", "mountroof"], ["Bodywork", "bodywork"]]:
		assert_true(CarModels.role(pair[0]) == pair[1], "%s is a %s" % [pair[0], CarModels.role(pair[0])])


func test_lids_panels_and_paint() -> void:
	# Arrange
	var scene := Node3D.new()
	for part: Array in [["Body", Vector3(1.8, 0.6, 5.2), Vector3.ZERO], ["Cabin", Vector3(1.5, 0.5, 2.0), Vector3(0, 0.6, 0.3)], ["Hood", Vector3(1.4, 0.03, 1.4), Vector3(0, 0.33, -1.7)],
			["Trunk", Vector3(1.4, 0.03, 0.9), Vector3(0, 0.33, 2.0)], ["Mirror", Vector3(0.1, 0.1, 0.1), Vector3(1.0, 0.4, -0.6)]]:
		var box := BoxMesh.new()
		box.size = part[1]
		var instance := MeshInstance3D.new()
		instance.name = part[0]
		instance.mesh = box
		instance.position = part[2]
		scene.add_child(instance)
		instance.owner = scene
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(scene, state)
	scene.free()
	_wipe(FOLDER)
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)
	FileAccess.open(FOLDER.path_join("box.json"), FileAccess.WRITE).store_string('{"name": "Box", "model": "box.glb"}')
	FileAccess.open(FOLDER.path_join("box.glb"), FileAccess.WRITE).store_buffer(document.generate_buffer(state))
	Mods.refresh([])
	assert_true(Mods.found[0].problems.is_empty(), "problems: %s" % [Mods.found[0].problems])

	# Act
	var car := _car(Mods.found[0].cars[0], [AccessoryCatalog.find("blower")])
	car.paint = Color.ORANGE

	# Assert
	assert_true(CarBodyBuilder.lids_of(car).size() == 2, "%d lids" % CarBodyBuilder.lids_of(car).size())
	for lid in CarBodyBuilder.lids_of(car):
		assert_true(lid.get_instance_shader_parameter("paint") == Color.ORANGE, "an unpainted lid")
	assert_true(car.has_node("Details/HoodPanel/ExtraChrome"), "the blower isn't on the hood")
	assert_true(car.get_node("Details/PaintTrim").get_instance_shader_parameter("paint") == Color.ORANGE, "an unpainted mirror")
	assert_true(car.has_node("Details/Cab") and (car.get_node("Cabin") as Node3D).visible, "nobody inside")
	car.set_damage_state(PackedByteArray([30, 100, 100, 100, 100, 100, 100, 100, 100, 100]))
	await physics_frames(20)
	assert_true((car.get_node("LooseParts") as LooseParts).piece_state("HoodPanel") == LooseParts.State.DANGLING, "the hood stays shut")


func test_bad_models_say_what_is_wrong() -> void:
	var good := FileAccess.get_file_as_bytes(TUB)
	var length := good.decode_u32(12)
	var json: Dictionary = JSON.parse_string(good.slice(20, 20 + length).get_string_from_utf8())
	var bin := good.slice(28 + length)
	assert_true(not Glb.read(_glb(json, bin), PackedStringArray()).is_empty(), "turns down a good one")
	var bad := func(change: Callable) -> PackedByteArray:
		var copy: Dictionary = json.duplicate(true)
		change.call(copy)
		return _glb(copy, bin)
	var body: Dictionary = json.meshes[0].primitives[0]
	for pair: Array in [
			["text", "hello, this is not a model at all".to_utf8_buffer(), ".glb"], ["cut", good.slice(0, good.size() / 2), "cut short"],
			["elsewhere", bad.call(func(j): j.buffers[0].uri = "res://project.godot"), "another file"], ["picture elsewhere", bad.call(func(j): j.images[0].uri = "res://evil.tres"), "another file"],
			["draco", bad.call(func(j): j.extensionsRequired = ["KHR_draco_mesh_compression"]), "draco"], ["past the end", bad.call(func(j): j.bufferViews[0].byteLength = 1 << 30), "damaged"],
			["huge accessor", bad.call(func(j): j.accessors[body.attributes.POSITION].count = 1 << 30), "damaged"], ["wrong corners", bad.call(func(j): j.accessors[body.attributes.POSITION].count = 5; j.accessors[body.attributes.NORMAL].count = 5; j.accessors[body.attributes.TEXCOORD_0].count = 5), "damaged"],
			["no such mesh part", bad.call(func(j): j.meshes[0].primitives[0].attributes.POSITION = 9999), "damaged"], ["its own parent", bad.call(func(j): j.nodes[0].children = [1]; j.nodes[1].children = [1]), "damaged"],
			["a ring", bad.call(func(j): for i in j.nodes.size(): j.nodes[i].children = [(i + 1) % j.nodes.size()]), "nothing to see"], ["odd types", bad.call(func(j): j.nodes = "x"; j.accessors = {"a": 1}), "damaged"],
			["empty", _glb({}, PackedByteArray()), "nothing to see"]]:
		var problems := PackedStringArray()
		assert_true(Glb.read(pair[1], problems).is_empty(), "accepted: %s" % pair[0])
		assert_true("; ".join(problems).contains(pair[2]), "%s says only: %s" % [pair[0], "; ".join(problems)])


## Bytes changed at random: refused or built, but never a crash.
func test_scrambled_models_do_no_harm() -> void:
	var good := FileAccess.get_file_as_bytes("res://assets/mods/example/accessories/rubber_duck.glb")
	var length := good.decode_u32(12)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var built := 0
	for i in 60:
		var bytes := good.duplicate()
		for k in rng.randi_range(1, 6):
			bytes[rng.randi_range(20, 20 + length - 1)] = rng.randi_range(48, 57)
		var model := Glb.read(bytes, PackedStringArray())
		if model.is_empty():
			continue
		var scene := Glb.scene(model)
		if scene != null:
			CarModels.extract(scene, false)
			scene.free()
			built += 1
	assert_true(built > 3, "only %d of 60 were still models" % built)


func test_only_plain_names_beside_the_recipe() -> void:
	for name in ["../secret.glb", "a/b.glb", "/etc/x.glb", "x.gltf", "x.tscn", 5, ""]:
		var problems := PackedStringArray()
		CarCatalog.admit("test/name", JSON.stringify({"name": "x", "model": name}), problems)
		assert_true("; ".join(problems).contains("model"), "took %s" % str(name))
