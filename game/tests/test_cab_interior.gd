# SPDX-License-Identifier: GPL-3.0-or-later
# The cab: a driver who fits, and who is thrown about but not out.
extends "res://tests/test_base.gd"

const ARCH := Vector4(-1.5, 1.5, -0.37, 0.45)


func test_driver_fits_under_the_roof_in_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var at := CabInterior.plan(CarBodyBuilder.profile(style), ARCH)
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(at.hip.y + 0.94 <= at.roof + 0.02, "%s: hat is through the roof" % name)
		assert_true(at.hip.y > at.floor + 0.1, "%s: driver sits in the floor" % name)
		assert_true(at.hip.z > at.front and at.hip.z < at.rear, "%s: seat is outside the cab" % name)


func test_head_sways_away_from_the_push() -> void:
	var braking := CabInterior.sway_for(Vector3(0, 0, 1))
	var pushed_right := CabInterior.sway_for(Vector3(1, 0, 0))
	assert_true(braking.y < 0.0, "head should go forward under braking")
	assert_true(pushed_right.x < 0.0, "head should go left when pushed right")


func test_belts_limit_sway_in_a_crash() -> void:
	var crash := CabInterior.sway_for(Vector3(40, 0, 40))
	assert_true(absf(crash.x) <= 0.1001 and absf(crash.y) <= 0.1201, "driver left the seat: %s" % crash)


func _cab(style: int, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var p := CarBodyBuilder.profile(style)
	var details := Node3D.new()
	var cab := CabInterior.install(details, null, p, ARCH, false, rng)
	var arrays := cab.mesh.surface_get_arrays(0)
	var out := {"p": p, "at": cab.layout, "points": arrays[Mesh.ARRAY_VERTEX], "colors": arrays[Mesh.ARRAY_COLOR], "stuff": arrays[Mesh.ARRAY_TEX_UV2], "part": arrays[Mesh.ARRAY_TEX_UV]}
	cab.driver.finish()
	for figure in cab.driver.figures:
		out.points.append_array(figure.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	details.free()
	return out


func test_nothing_in_the_cab_pokes_through_the_screens() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var cab := _cab(style, 3 + style)
		var c: Dictionary = cab.p.cabin
		var worst := 0.0
		for v: Vector3 in cab.points:
			var f: float = (v.y - cab.at.deck + 0.02) / c.height
			if f < 0.05 or absf(v.x) > CarShape.cabin_side(c, f):
				continue
			worst = maxf(worst, c.z + CarShape.cabin_end(c, -1.0, v.x, f) - v.z)
			worst = maxf(worst, v.z - c.z - CarShape.cabin_end(c, 1.0, v.x, f))
		assert_true(worst < 0.01, "%s: %.0f mm through the glass" % [CarBodyBuilder.STYLE_NAMES[style], worst * 1000.0])


func test_each_decade_has_its_own_dash_and_trim() -> void:
	var dashes := {}
	for style in [CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.FLEET, CarBodyBuilder.Style.CRUISER, CarBodyBuilder.Style.MIDSIZE]:
		var cab := _cab(style, 5)
		assert_true(CabInterior.TRIMS.has(cab.p.era), "no trim colours for %d" % cab.p.era)
		var wheel := 0
		for uv: Vector2 in cab.part:
			if int(uv.x + 0.5) == CabInterior.Part.WHEEL:
				wheel += 1
		dashes[wheel] = true
	assert_true(dashes.size() == 4, "decades share a steering wheel: %s" % [dashes.keys()])


func test_wagons_have_a_load_floor_and_sedans_a_shelf() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var p := CarBodyBuilder.profile(style)
		var at := CabInterior.plan(p, ARCH)
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		if p.trunk:
			assert_true(at.load == INF, "%s has a load floor over its trunk" % name)
		elif not p.get("cab_over", false):
			assert_true(at.load < at.deck - 0.1, "%s: load floor is level with the windows" % name)
			assert_true(at.load > ARCH.z + ARCH.w, "%s: wheels come through the load floor" % name)


func test_bare_metal_takes_the_cars_paint() -> void:
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.body_style = CarBodyBuilder.Style.FLEET
	car.audio_enabled = false
	car.freeze = true
	car.paint = Color(0.1, 0.2, 0.3)
	spawn(car)
	var cab := car.get_node("Details/Cab") as MeshInstance3D
	assert_true(cab.get_instance_shader_parameter("paint") == car.paint, "the cab isn't the car's colour")
	car.free()
