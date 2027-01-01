# SPDX-License-Identifier: GPL-3.0-or-later
# Compiling shaders behind the loading screen, a few kinds of thing at a time.
extends "res://tests/test_base.gd"


func _box(material: Material, holder: Node) -> MeshInstance3D:
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.material_override = material
	holder.add_child(box)
	return box


func test_one_sample_of_each_kind_hidden_or_not() -> void:
	# Arrange
	var holder := spawn(Node3D.new())
	var red := StandardMaterial3D.new()
	var glass := StandardMaterial3D.new()
	_box(red, holder)
	_box(red, holder)
	_box(glass, holder).visible = false
	holder.add_child(MeshInstance3D.new())  # nothing to draw
	var extra := MeshInstance3D.new()
	extra.mesh = BoxMesh.new()

	# Act
	var samples := ShaderPrep.samples_of(holder, [extra])

	# Assert
	assert_true(samples.size() == 3, "expected 3 kinds, got %d" % samples.size())
	var copy := ShaderPrep.copy_of(samples[1])
	assert_true(copy.visible and copy.material_override == glass, "a hidden thing isn't drawn as it will be")
	copy.free()
	extra.free()


func test_uses_the_paint_for_the_quality() -> void:
	var full := {"material": {"shader": "res://shaders/car_paint.gdshader"}}
	var lite := {"material": {"shader": "res://shaders/car_paint_lite.gdshader"}}
	var any := {"material": {"class": "StandardMaterial3D"}}
	assert_true(ShaderKinds.is_used(full, false) and not ShaderKinds.is_used(full, true), "full paint")
	assert_true(ShaderKinds.is_used(lite, true) and not ShaderKinds.is_used(lite, false), "light paint")
	assert_true(ShaderKinds.is_used(any, true) and ShaderKinds.is_used(any, false), "the rest is for both")


func test_a_kind_comes_back_the_same() -> void:
	# Arrange: every car's own pieces, and a puff of dust.
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.audio_enabled = false
	car.freeze = true
	spawn(car)

	# Act / Assert
	var seen := 0
	for thing in ShaderPrep.samples_of(car):
		for kind in ShaderKinds.kinds_of(thing):
			var again := ShaderKinds.sample(JSON.parse_string(JSON.stringify(kind)))
			var back := ShaderKinds.kinds_of(again)[0]
			if kind.format == "0":
				kind.format = back.format  # Godot's own shapes, by another name
			assert_true(JSON.stringify(back, "", true) == JSON.stringify(kind, "", true), "%s became %s" % [kind, back])
			again.free()
			seen += 1
	assert_true(seen > 10, "only %d kinds in a car" % seen)
	assert_true(ShaderKinds.material_of({"class": "Node"}) == null, "makes anything it's told to")


func test_the_list_of_kinds_is_there_and_usable() -> void:
	var list := ShaderKinds.all()
	assert_true(list.size() > 50, "only %d kinds" % list.size())
	for kind: Dictionary in list:
		var thing := ShaderKinds.sample(kind)
		assert_true(ShaderPrep.mesh_of(thing).get_surface_count() == 1, "can't make %s" % kind)
		thing.free()


func test_kinds_of_the_photoreal_trial_are_only_there_with_it() -> void:
	var usual := ShaderKinds.all(false)
	var trial := ShaderKinds.all(true).slice(usual.size())
	assert_true(trial.size() > 50, "only %d kinds" % trial.size())
	var shaders := trial.map(func(kind: Dictionary) -> String: return str(kind.material.get("shader", "")).get_file())
	for file in ["track_dirt_photo", "track_asphalt_photo", "track_snow_photo", "ground_photo", "grass_photo", "tree_near", "tree_views", "farmland_photo", "snowfield_photo", "snow_cap_photo"]:
		assert_true(shaders.any(func(shader: String) -> bool: return shader == file + ".gdshader"), "%s is compiled in the middle of a round" % file)
	for foggy in [ShaderKinds.FOGGY_PHOTO_GROUND, ShaderKinds.FOGGY_SNOWFIELD]:
		assert_true(shaders.has(foggy), "%s is compiled in the middle of a round" % foggy)
	for kind: Dictionary in trial:
		var thing := ShaderKinds.sample(kind)
		assert_true(ShaderPrep.mesh_of(thing).get_surface_count() == 1, "can't make %s" % kind)
		thing.free()


func test_kinds_on_ultra_have_its_paint_instead() -> void:
	var shaders_of := func(ultra: bool) -> Array:
		return ShaderKinds.all(true, ultra).map(func(kind: Dictionary) -> String: return str(kind.material.get("shader", "")).get_file())
	var high: Array = shaders_of.call(false)
	var ultra: Array = shaders_of.call(true)

	assert_true(high.has("car_paint_photo.gdshader") and not high.has("car_paint_ultra.gdshader"), "High compiles the wrong paint")
	assert_true(ultra.has("car_paint_ultra.gdshader") and not ultra.has("car_paint_photo.gdshader"), "Ultra compiles the wrong paint")


func test_kinds_on_high_leave_out_what_only_ultra_draws() -> void:
	# Act
	var high := ShaderKinds.all(true, false)
	var ultra := ShaderKinds.all(true, true)

	# Assert
	assert_true(not high.any(ShaderKinds.only_ultra), "High waits for shaders it never draws")
	assert_true(ultra.any(func(kind: Dictionary) -> bool: return str(kind.material.get("shader", "")).ends_with("racer.gdshader")),
		"Ultra's drivers aren't prepared")
	var keys := ultra.filter(ShaderKinds.only_ultra).map(func(kind: Dictionary) -> String: return JSON.stringify(kind))
	var once := {}
	for key: String in keys:
		once[key] = true
	assert_true(once.size() == keys.size(), "Ultra prepares a kind twice")


func test_loading_screen_shows_how_far_it_is() -> void:
	# Arrange
	var screen := spawn(LoadingScreen.new()) as LoadingScreen

	# Act
	screen.show_compiling(0.426)

	# Assert
	assert_true(screen._percent.text == "42%", "shows %s" % screen._percent.text)
	assert_almost(screen.progress(), 0.426, "bar is elsewhere", 0.001)


func test_shader_prep_pace_speeds_up_only_while_frames_are_quick() -> void:
	assert_true(ShaderPrep.pace(2, 7) == 4, "stays slow with everything compiled")
	assert_true(ShaderPrep.pace(32, 7) == 32, "draws ever more at once")
	assert_true(ShaderPrep.pace(32, 400) == ShaderPrep.AT_ONCE, "goes on in large steps while compiling")
