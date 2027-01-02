# SPDX-License-Identifier: GPL-3.0-or-later
# The Ultra preset's derby drivers.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
## The wheel from the hips, as CabInterior has it, and its rim.
const WHEEL := Vector3(0.0, 0.36, -0.45)
const COLUMN := Vector3(0.0, 0.42, 0.9075)
const RIM := 0.175
const STEERS := 33
const HAND_L := 9
const HAND_R := 13
const SHELL := 5
const WEBBING := 8
const HEAD := 5
const STAYS := 20
## driver_gear.py's, from the hips.
const LAP_END := Vector3(0.225, -0.12, 0.1)


func cleanup() -> void:
	Photoreal.ultra_by_default = false
	PhotorealCar.forced = false
	Photoreal.by_default = false
	super.cleanup()


func _car(style: int, number: int, ultra := true) -> Car:
	PhotorealCar.forced = true
	Photoreal.by_default = true
	Photoreal.ultra_by_default = ultra
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = number
	spawn(car)
	return car


func _cab(car: Car) -> CabInterior:
	return car.get_node("Details/Cab") as CabInterior


## A corner by the rows of one pose.
func _moved(motions: Image, row: int, at: Vector3, bones: Array, shares: Color) -> Vector3:
	var moved := Vector3.ZERO
	for k in 4:
		if shares[k] > 0.001:
			var x: Array[Color] = [motions.get_pixel(bones[k] * 3, row), motions.get_pixel(bones[k] * 3 + 1, row), motions.get_pixel(bones[k] * 3 + 2, row)]
			moved += Vector3(x[0].r * at.x + x[0].g * at.y + x[0].b * at.z + x[0].a, x[1].r * at.x + x[1].g * at.y + x[1].b * at.z + x[1].a, x[2].r * at.x + x[2].g * at.y + x[2].b * at.z + x[2].a) * shares[k]
	return moved / (shares.r + shares.g + shares.b + shares.a)


## Every corner of one's mesh as the shader poses it: [{"at", "kind", "bone",
## "share"}].
func _posed(who: int, row: int, level := 0) -> Array[Dictionary]:
	var one := PhotorealRacer.people()[who]
	var motions: Image = (one.material.get_shader_parameter("motions") as Texture2D).get_image()
	var arrays: Array = one.meshes[level].surface_get_arrays(0)
	var what: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var stride: int = what.size() / arrays[Mesh.ARRAY_VERTEX].size()
	var out: Array[Dictionary] = []
	for i in range(0, arrays[Mesh.ARRAY_VERTEX].size()):
		var packed: Vector2 = (arrays[Mesh.ARRAY_TEX_UV2][i] * 1024.0).floor()
		var bones := [int(packed.x) % 32, int(packed.x) / 32, int(packed.y) % 32, int(packed.y) / 32]
		var shares: Color = arrays[Mesh.ARRAY_COLOR][i]
		var moved := _moved(motions, row, arrays[Mesh.ARRAY_VERTEX][i], bones, shares)
		out.append({"at": moved, "kind": roundi(what[i * stride + 1]), "bone": bones[0] if shares.r > 0.6 else -1, "share": shares.r})
	return out


func test_racer_ultra_only_takes_the_seat_from_the_old_driver() -> void:
	assert_true(_cab(_car(0, 1)).driver is PhotorealRacer, "nobody in a helmet on Ultra")
	assert_true(_cab(_car(0, 1, false)).driver is PhotorealDriver, "High has Ultra's drivers")


func test_racer_every_style_sits_in_the_seat_with_feet_on_its_floor() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var cab := _cab(_car(style, style + 1))
		var driver := cab.driver as PhotorealRacer
		assert_true(driver != null, "%s has somebody else in it" % CarBodyBuilder.STYLE_NAMES[style])
		if driver == null:
			continue
		for figure in driver.figures:
			assert_true(figure.position.is_equal_approx(cab.layout.hip), "%s's driver is out of the seat" % CarBodyBuilder.STYLE_NAMES[style])
		var given: float = driver.figures[0].get_instance_shader_parameter("floor_at")
		assert_almost(given, cab.layout.floor - cab.layout.hip.y, "%s's floor" % CarBodyBuilder.STYLE_NAMES[style], 0.001)


func test_racer_every_style_has_room_over_every_helmet_however_thrown() -> void:
	var tallest := 0.0
	for who in PhotorealRacer.people().size():
		for lean in 5:
			for corner in _posed(who, lean * STEERS + STEERS / 2, 1):
				if corner.kind == SHELL:
					tallest = maxf(tallest, corner.at.y)
	assert_true(tallest > 0.7, "no helmet found")
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var at: Dictionary = _cab(_car(style, 1)).layout
		assert_true(at.hip.y + tallest < at.roof - 0.02, "%s: a helmet %.2f m up is through the roof" % [CarBodyBuilder.STYLE_NAMES[style], tallest])


func test_racer_hands_stay_on_the_rim_all_the_way_round() -> void:
	for who in PhotorealRacer.people().size():
		for block in 5:
			for step: int in [0, 8, 16, 24, 32]:
				var near := {HAND_L: INF, HAND_R: INF}
				for corner in _posed(who, block * STEERS + step, 1):
					if corner.bone in near:
						var out: Vector3 = corner.at - WHEEL
						var along := out.dot(COLUMN)
						near[corner.bone] = minf(near[corner.bone], Vector2((out - COLUMN * along).length() - RIM, along).length())
				for hand: int in near:
					assert_true(near[hand] < 0.03, "driver %d's hand %d is %.0f mm off the wheel in pose %d, step %d" % [who, hand, near[hand] * 1000.0, block, step])


func test_racer_mesh_as_built_is_the_pose_with_the_wheel_straight() -> void:
	# Ray tracing and the box it's culled by know only the mesh.
	for who in PhotorealRacer.people().size():
		var built: PackedVector3Array = PhotorealRacer.people()[who].meshes[2].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var posed := _posed(who, STEERS / 2, 2)
		var worst := 0.0
		for i in built.size():
			worst = maxf(worst, built[i].distance_to(posed[i].at))
		assert_true(worst < 0.004, "driver %d is %.0f mm from where they were built" % [who, worst * 1000.0])


func test_racer_same_number_gives_the_same_driver_and_sixteen_cars_differ() -> void:
	var seen := {}
	for number in range(1, 17):
		var look := PhotorealRacer.look_of(number)
		assert_true(look == PhotorealRacer.look_of(number), "number %d gives two drivers" % number)
		seen[[look.who, look.helmet, look.suit]] = true
	assert_true(seen.size() == 16, "only %d of 16 drivers can be told apart" % seen.size())


func test_racer_any_number_has_a_driver() -> void:
	for number: int in [-7, 0, 99, 4294967295]:
		assert_true(PhotorealRacer.look_of(number).who in range(PhotorealRacer.people().size()), "nobody drives number %d" % number)


func test_racer_levels_take_over_from_each_other_without_a_gap() -> void:
	var figures := _cab(_car(0, 1)).driver.figures
	assert_true(figures.size() == 3, "%d levels" % figures.size())
	assert_true(figures[0].visibility_range_begin == 0.0 and figures[2].visibility_range_end == 0.0, "gone close to or far off")
	for level in 2:
		assert_true(figures[level].visibility_range_end == figures[level + 1].visibility_range_begin, "a gap after level %d" % level)
		var few: int = (figures[level + 1].mesh as ArrayMesh).surface_get_array_index_len(0)
		assert_true(few * 2 < (figures[level].mesh as ArrayMesh).surface_get_array_index_len(0), "level %d isn't simpler" % (level + 1))


func test_racer_rays_know_the_far_one_only() -> void:
	var figures := _cab(_car(0, 1)).driver.figures
	assert_true(figures[0].has_meta(RayScene.FINER) and figures[1].has_meta(RayScene.FINER) and not figures[2].has_meta(RayScene.FINER), "rays meet the wrong ones")
	assert_true(RayScene.look_of(figures[2], figures[2].material_override, Callable()).color != Color.WHITE, "rays see a white driver")


func test_racer_strap_ends_stay_where_they_are_made_fast_however_thrown() -> void:
	var anchors: Array[Vector3] = []
	for side: float in [-1.0, 1.0]:
		anchors.append(PhotorealRacer.SLOT * Vector3(side, 1, 1))
		anchors.append(LAP_END * Vector3(side, 1, 1))
	for who in PhotorealRacer.people().size():
		for level in 3:
			for lean in 5:
				for step: int in [0, 16, 32]:
					var found := [false, false, false, false]
					var astray := 0.0
					var behind := -INF
					for corner in _posed(who, lean * STEERS + step, level):
						if corner.kind != WEBBING or corner.bone == HEAD:
							continue
						behind = maxf(behind, corner.at.z)
						if corner.bone != STAYS or corner.share < 0.99:
							continue
						var nearest := INF
						for k in anchors.size():
							var off: float = corner.at.distance_to(anchors[k])
							nearest = minf(nearest, off)
							found[k] = found[k] or off < 0.03
						astray = maxf(astray, nearest)
					var told := "driver %d, level %d, pose %d, step %d" % [who, level, lean, step]
					assert_true(not false in found, "%s: a strap isn't made fast: %s" % [told, found])
					assert_true(astray < 0.03, "%s: a strap end is %.0f mm from its anchor" % [told, astray * 1000.0])
					assert_true(behind < PhotorealRacer.SLOT.z + 0.02, "%s: webbing %.2f m behind the hips, out of the seat" % [told, behind])


func test_racer_every_style_takes_the_straps_on_from_the_seat_to_the_bar() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var cab := _cab(_car(style, style + 1))
		var points: PackedVector3Array = (cab.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var hip: Vector3 = cab.layout.hip
		var back: float = cab.layout.hoop - hip.z
		for side: float in [-1.0, 1.0]:
			var slot := hip + PhotorealRacer.SLOT * Vector3(side, 1, 1)
			var end := Vector3(slot.x, cab.layout.harness, cab.layout.hoop + 0.027) if back > CabInterior.SEAT_BACK + 0.02 else Vector3(slot.x, hip.y + 0.13, hip.z + CabInterior.SEAT_BACK)
			for place: Vector3 in [slot, end]:
				var nearest := INF
				for point in points:
					nearest = minf(nearest, point.distance_to(place))
				assert_true(nearest < 0.03, "%s: no strap within %.0f mm of %s" % [CarBodyBuilder.STYLE_NAMES[style], nearest * 1000.0, place - hip])
