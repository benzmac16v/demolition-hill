# SPDX-License-Identifier: GPL-3.0-or-later
# Accessories: reading them, bolting them on, losing them, sending them.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const MENU := preload("res://scenes/menu/main_menu.tscn")
const NET_SESSION := preload("res://scripts/net/net_session.gd")
const HEAVY := '{"name": "Safe", "mount": "%s", "effect": {"weight": 300, "power": 1.5, "grip": 1.2, "drag": 1}, "parts": [{"is": "box", "size": [0.5, 0.5, 0.5], "at": [0, 0.25, 0]}]}'

var _look: Dictionary = Net.local_look.duplicate()


func cleanup() -> void:
	super()
	Net.local_look = _look
	# What was knocked off lies about for the next test to trip over.
	for node in tree.root.get_children():
		if node is RigidBody3D and node.name.begins_with("Debris"):
			node.free()


func _car(style: int, accessories: Array) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = 42
	car.accessories = accessories
	car.audio_enabled = false
	car.damage_enabled = true
	car.gravity_scale = 0.0
	spawn(car)
	return car


func _extras(car: Car) -> Array:
	return car.get_node("Details").find_children("Extra*", "MeshInstance3D", true, false)


func test_ours_all_read_and_say_what_they_do() -> void:
	assert_true(AccessoryCatalog.count() >= AccessoryCatalog.OURS.size(), "only %d of ours could be read" % AccessoryCatalog.count())
	for number in AccessoryCatalog.OURS.size():
		var made := AccessoryCatalog.recipe(number)
		assert_true(made.id == AccessoryCatalog.OURS[number] and made.about != "", "%s is out of place" % made.id)
	for mount in AccessoryCatalog.MOUNTS:
		assert_true(AccessoryCatalog.choices(mount).size() >= 2, "too little to choose from for the %s" % mount)
	assert_true(AccessoryCatalog.effect_text(AccessoryCatalog.find("blower")).contains("+6% power"), "blower: %s" % AccessoryCatalog.effect_text(AccessoryCatalog.find("blower")))


func test_everything_fits_every_car() -> void:
	for style in CarCatalog.OURS:
		for turn in 3:
			var set_of := []
			for mount in AccessoryCatalog.MOUNTS:
				var list := AccessoryCatalog.choices(mount)
				set_of.append(list[turn % list.size()])
			var car := _car(style, set_of)
			var body: AABB = (car.get_node("Body") as MeshInstance3D).mesh.get_aabb()
			var cabin := car.get_node("Cabin") as MeshInstance3D
			body = body.merge(cabin.transform * cabin.mesh.get_aabb())
			var extras := _extras(car)
			assert_true(extras.size() >= 6, "%s: only %d meshes" % [CarBodyBuilder.style_name(style), extras.size()])
			for mesh: MeshInstance3D in extras:
				var box := mesh.mesh.get_aabb()
				assert_true(box.is_finite() and body.grow(1.2).encloses(box), "%s: %s of %s is at %s" % [CarBodyBuilder.style_name(style), mesh.name, mesh.get_parent().name, box])
			car.free()
			_spawned.clear()


func test_an_effect_goes_with_its_piece() -> void:
	for mount in AccessoryCatalog.MOUNTS:
		var plain := _car(0, [])
		var car := _car(0, [AccessoryCatalog.admit("test/" + mount, HEAVY % mount)])
		plain.global_position.x += 20.0  # in one spot they would crash
		assert_almost(car.mass, plain.mass + 300.0, "weight on the %s" % mount, 0.1)
		assert_almost(car.engine_torque_scale, plain.engine_torque_scale * 1.5, "power on the %s" % mount, 0.001)
		assert_almost(car.grip_scale, plain.grip_scale * 1.2, "grip on the %s" % mount, 0.001)
		assert_true(car.inertia.y > plain.inertia.y, "it turns as easily with 300 kg on the %s" % mount)
		await physics_frames(3)
		var health := PackedByteArray()
		for zone in Car.Zone.size():
			health.append(1 if zone <= Car.Zone.RIGHT else 100)
		car.set_damage_state(health)
		await physics_frames(20)
		assert_almost(car.mass, plain.mass, "weight once the %s is bare" % mount, 0.1)
		assert_almost(car.engine_torque_scale, plain.engine_torque_scale, "power once the %s is bare" % mount, 0.001)
		assert_almost(car.drag_area, plain.drag_area, "drag once the %s is bare" % mount, 0.001)
		assert_true(car.center_of_mass.distance_to(plain.center_of_mass) < 0.001 and car.inertia.distance_to(plain.inertia) < 1.0, "%s: balance %s, was %s; inertia %s, was %s" % [mount, car.center_of_mass, plain.center_of_mass, car.inertia, plain.inertia])
		for zone in Car.Zone.size():
			health[zone] = 100
		car.set_damage_state(health)
		await physics_frames(20)
		assert_almost(car.mass, plain.mass + 300.0, "weight after repairs to the %s" % mount, 0.1)
		for each in [plain, car]:
			each.free()
		_spawned.clear()


func test_a_piece_knocked_off_by_a_hit_is_back_after_repairs() -> void:
	# Arrange
	var car := _car(0, [AccessoryCatalog.admit("test/sides", HEAVY % "sides")])
	var whole := car.mass
	var health := PackedByteArray()
	for zone in Car.Zone.size():
		health.append(100)
	await physics_frames(3)
	var loose: LooseParts = car.find_children("*", "LooseParts", true, false)[0]
	for piece in loose._pieces:
		if (piece.node as Node).name.begins_with("Accessory"):
			piece.drop_at = 101.0
			loose._enter(piece, LooseParts.State.GONE)
	assert_true(car.mass < whole - 299.0, "the pieces are still on")

	# Act
	health[Car.Zone.LEFT] = 50
	health[Car.Zone.RIGHT] = 50
	car.set_damage_state(health)
	await physics_frames(20)
	health[Car.Zone.LEFT] = 100
	health[Car.Zone.RIGHT] = 100
	car.set_damage_state(health)
	await physics_frames(20)

	# Assert
	assert_almost(car.mass, whole, "weight after repairs", 0.1)


func test_what_is_on_a_panel_moves_with_it() -> void:
	var car := _car(0, [AccessoryCatalog.find("blower"), AccessoryCatalog.find("push_bar"), AccessoryCatalog.find("wing"), AccessoryCatalog.find("flag")])
	assert_true(car.get_node("Details/HoodPanel").find_children("Extra*", "", false, false).size() > 0, "the blower isn't on the hood")
	assert_true(car.get_node("Details/FrontBumper").find_children("Extra*", "", false, false).size() > 0, "the push bar isn't on the bumper")
	assert_true(car.get_node("Details/TrunkPanel").find_children("Extra*", "", false, false).size() > 0, "the wing isn't on the trunk")
	assert_true(car.get_node_or_null("Details/Accessory%d" % AccessoryCatalog.find("flag")) != null, "the flag isn't a piece of its own")


func test_a_wagon_wears_its_wing_on_the_roof() -> void:
	var car := _car(CarBodyBuilder.Style.WAGON, [AccessoryCatalog.find("wing")])
	var cabin := car.get_node("Cabin") as MeshInstance3D
	var top := (cabin.transform * cabin.mesh.get_aabb()).end.y
	for mesh: MeshInstance3D in _extras(car):
		assert_true(mesh.mesh.get_aabb().end.y > top, "it's inside")


func test_the_left_side_is_not_inside_out() -> void:
	var car := _car(0, [AccessoryCatalog.find("armor")])
	for mesh: MeshInstance3D in _extras(car):
		var arrays := mesh.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var wrong := 0
		for i in range(0, points.size(), 3):
			var face := (points[i + 1] - points[i]).cross(points[i + 2] - points[i])
			if face.dot(normals[i] + normals[i + 1] + normals[i + 2]) > 1e-9:
				wrong += 1
		assert_true(wrong == 0, "%s of %s: %d of %d triangles face inward" % [mesh.name, mesh.get_parent().name, wrong, points.size() / 3])


func test_they_travel() -> void:
	var made := AccessoryCatalog.admit("test/roof", HEAVY % "roof")
	var look := {"style": 0, "accessories": [made, AccessoryCatalog.find("teeth")]}
	var packed := CarCatalog.pack(look)
	assert_true(packed.accessories[1] == "teeth" and packed.accessories[0].id == "test/roof", "packed as %s" % [packed.accessories])
	var back := CarCatalog.unpack(bytes_to_var(var_to_bytes(packed)))
	assert_true(back.accessories == look.accessories, "came back as %s" % [back.accessories])
	assert_true(NET_SESSION._entry("x", back).accessories == look.accessories, "the roster lost them")
	for bad in [5, "teeth", [1, 2], [{"id": 1}], [{"id": "a", "recipe": "{"}], ["nothing"], [null], [{"id": "a", "recipe": "x".repeat(AccessoryCatalog.MAX_RECIPE + 1)}]]:
		assert_true(AccessoryCatalog.unpack(bad).is_empty(), "took %s" % str(bad).left(60))
	assert_true(AccessoryCatalog.clean([made, AccessoryCatalog.find("flag"), -1, 9999, "x"]) == [AccessoryCatalog.find("flag")], "two on one roof, or worse")


func test_bad_ones_say_what_is_wrong() -> void:
	var box := '{"is": "box", "size": [1, 1, 1]}'
	for pair: Array in [
			['[]', "hold one"], ['{"mount": "roof", "parts": [%s]}' % box, "\"name\""], ['{"name": "x", "mount": "wheel", "parts": [%s]}' % box, "\"mount\""],
			['{"name": "x", "mount": "roof"}', "\"parts\""], ['{"name": "x", "mount": "roof", "parts": [{"is": "cube"}]}', "\"is\""],
			['{"name": "x", "mount": "roof", "parts": [{"is": "box"}]}', "needs \"size\""], ['{"name": "x", "mount": "roof", "parts": [{"is": "box", "size": [1, 1]}]}', "\"size\""],
			['{"name": "x", "mount": "roof", "parts": [{"is": "box", "size": [1, 1, 1e9]}]}', "\"size\""], ['{"name": "x", "mount": "roof", "parts": [{"is": "ball", "size": [1, 1, 1], "color": "blurple"}]}', "\"color\""],
			['{"name": "x", "mount": "roof", "parts": [{"is": "pipe", "radius": 0.1, "points": [[0, 0, 0], [0, 0, 0]]}]}', "\"points\""],
			['{"name": "x", "mount": "roof", "effect": {"weight": -5}, "parts": [%s]}' % box, "effect.weight"], ['{"name": "x", "mount": "roof", "script": 1, "parts": [%s]}' % box, "script"]]:
		var problems := PackedStringArray()
		assert_true(AccessoryCatalog.admit("test/bad", pair[0], problems) == -1, "accepted %s" % pair[0])
		assert_true("; ".join(problems).contains(pair[1]), "%s says only: %s" % [pair[0], "; ".join(problems)])


func test_the_example_mod_brings_some() -> void:
	Mods.folder = "user://test_accessories"
	Mods.add_example()
	Mods.refresh([])
	assert_true(Mods.found.size() == 1 and Mods.found[0].problems.is_empty() and Mods.found[0].accessories.size() == 4, "found %s" % [Mods.found])
	assert_true(AccessoryCatalog.find("example/jet_engine") >= 0, "no jet engine to pick")
	Mods.refresh(["example"])
	assert_true(AccessoryCatalog.find("example/jet_engine") < 0, "it's still there when switched off")
	for kind in Mods.KINDS:
		for file in DirAccess.get_files_at(Mods.folder + "/example/" + kind):
			DirAccess.remove_absolute(Mods.folder + "/example/" + kind + "/" + file)
		DirAccess.remove_absolute(Mods.folder + "/example/" + kind)
	DirAccess.remove_absolute(Mods.folder + "/example/mod.json")
	DirAccess.remove_absolute(Mods.folder + "/example")
	DirAccess.remove_absolute(Mods.folder)
	Mods.folder = "user://mods"
	Mods.found.clear()


func test_the_menu_puts_them_on() -> void:
	var menu = MENU.instantiate()
	spawn(menu)
	await physics_frames(2)
	menu._open("accessories")
	await physics_frames(2)
	var list: OptionButton = menu._accessories._lists[1]
	list.select(1)
	list.item_selected.emit(1)
	assert_true(Net.local_look.accessories.size() == 1, "wearing %s" % [Net.local_look.accessories])
	menu.pick_car(3)
	assert_true(Net.local_look.accessories.size() == 1, "changing cars took it off")
	assert_true(menu._parent("accessories") == "garage", "Back goes somewhere else")
