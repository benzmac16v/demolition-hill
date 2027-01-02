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
const UPPERARM_L := 7
const HAND_R := 13
const SHELL := 5
const WEBBING := 8
const HEAD := 5
const ARM_L: Array[int] = [6, 7, 8, 9, 20]
const FINGER := 20
const STAYS := 21
const GSTEERS := 9
const GESTURES := 5 * STEERS + 9  # the first row of the arm's ways out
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
## "share"}]. `row` is the steering's; `arm`: how far the left arm is out of
## the window and how it's aimed, as the shader's `gesture`.
func _posed(who: int, row: int, level := 0, arm := Vector2.ZERO) -> Array[Dictionary]:
	var one := PhotorealRacer.people()[who]
	var motions: Image = (one.material.get_shader_parameter("motions") as Texture2D).get_image()
	var arrays: Array = one.meshes[level].surface_get_arrays(0)
	var what: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var stride: int = what.size() / arrays[Mesh.ARRAY_VERTEX].size()
	var at_gesture := float(row % STEERS) / (STEERS - 1) * (GSTEERS - 1)
	var out: Array[Dictionary] = []
	for i in range(0, arrays[Mesh.ARRAY_VERTEX].size()):
		var packed: Vector2 = (arrays[Mesh.ARRAY_TEX_UV2][i] * 1024.0).floor()
		var bones := [int(packed.x) % 32, int(packed.x) / 32, int(packed.y) % 32, int(packed.y) / 32]
		var shares: Color = arrays[Mesh.ARRAY_COLOR][i]
		var at: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		var moved := _moved(motions, row, at, bones, shares)
		var kind := roundi(what[i * stride + 1])
		if arm.x > 0.0 and kind != WEBBING:
			# Bone by bone, as only the left arm's go out.
			var sum := Vector3.ZERO
			var total := shares.r + shares.g + shares.b + shares.a
			for k in 4:
				if shares[k] <= 0.001:
					continue
				var alone := Color(0, 0, 0, 0)
				alone[k] = 1.0
				var here := _moved(motions, row, at, bones, alone)
				if bones[k] in ARM_L:
					var passing := _gesture_row(motions, 0, at_gesture, at, bones, alone)
					var from := mini(floori(arm.y), 3)
					var there := _gesture_row(motions, from + 1, at_gesture, at, bones, alone).lerp(_gesture_row(motions, from + 2, at_gesture, at, bones, alone), arm.y - from)
					here = here.lerp(passing, arm.x * 2.0) if arm.x < 0.5 else passing.lerp(there, arm.x * 2.0 - 1.0)
				sum += here * shares[k] / total
			moved = sum
		out.append({"at": moved, "kind": kind, "bone": bones[0] if shares.r > 0.6 else -1, "share": shares.r})
	return out


## Between the two rows nearest the wheel's turn, as the texture is sampled.
func _gesture_row(motions: Image, block: int, at_gesture: float, at: Vector3, bones: Array, shares: Color) -> Vector3:
	var low := mini(floori(at_gesture), GSTEERS - 2)
	var first := GESTURES + block * GSTEERS + low
	return _moved(motions, first, at, bones, shares).lerp(_moved(motions, first + 1, at, bones, shares), at_gesture - low)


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


## The middle of the corners that go with one bone.
func _middle(posed: Array[Dictionary], bone: int) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for corner in posed:
		if corner.bone == bone and corner.kind != WEBBING:
			sum += corner.at
			count += 1
	return sum / maxi(count, 1)


func test_racer_gesture_puts_the_left_hand_well_outside_every_styles_door() -> void:
	var windows: Array[Dictionary] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		windows.append(_cab(_car(style, 1)).layout)
	for who in PhotorealRacer.people().size():
		for aim: float in [0.0, 1.0, 2.0, 3.0, 4.0]:
			for step: int in [0, 16, 32]:
				var posed := _posed(who, step, 1, Vector2(1.0, aim))
				var hand := _middle(posed, HAND_L)
				var finger := _middle(posed, FINGER)
				assert_true(finger.y > hand.y + 0.04, "driver %d, aim %d: the finger isn't up" % [who, aim])
				for style in windows.size():
					# The outside of the door, as WindowArm.window_of has it.
					var at := windows[style]
					var side: float = at.half + 0.12 + at.hip.x
					assert_true(hand.x < -side - 0.095, "%s, driver %d, aim %d, step %d: the hand is %.0f mm past the door" % [CarBodyBuilder.STYLE_NAMES[style], who, aim, step, (-side - hand.x) * 1000.0])


func test_racer_gesture_takes_the_arm_through_the_window_and_not_the_door() -> void:
	var windows: Array[Dictionary] = []
	for style in CarBodyBuilder.STYLE_NAMES.size():
		windows.append(_cab(_car(style, 1)).layout)
	for who in PhotorealRacer.people().size():
		for arm: Vector2 in [Vector2(0.5, 0.0), Vector2(0.75, 2.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 2.0), Vector2(1.0, 3.0), Vector2(1.0, 4.0)]:
			var posed := _posed(who, STEERS / 2, 1, arm)
			for style in windows.size():
				var at := windows[style]
				var wall: float = -at.half - at.hip.x  # the inner skin of the door
				var sill: float = at.deck - at.hip.y
				var over := -INF  # the top of the arm where it crosses the side
				var lowest := INF  # of the forearm and hand, out there
				var highest := -INF
				for corner in posed:
					if corner.kind == WEBBING:
						continue
					# Whatever's out by the door is arm; near the shoulder few
					# corners go with one bone, so all of them count.
					if absf(corner.at.x - wall) < 0.05:
						over = maxf(over, corner.at.y)
					if not corner.bone in ARM_L.slice(1):
						continue
					# Only what's still inside can meet the roof.
					if corner.at.x > wall - 0.08:
						highest = maxf(highest, corner.at.y)
					if corner.bone != UPPERARM_L and corner.at.x < wall + 0.03:
						lowest = minf(lowest, corner.at.y)
				var told := "%s, driver %d, %s" % [CarBodyBuilder.STYLE_NAMES[style], who, arm]
				# The upper arm lies on the sill, and in the cars where that's
				# highest sinks into its padding; nothing further out touches it.
				assert_true(over > sill, "%s: the arm goes through the door, its top %.0f mm over the sill" % [told, (over - sill) * 1000.0])
				assert_true(lowest > sill, "%s: the forearm is %.0f mm into the door" % [told, (sill - lowest) * 1000.0])
				assert_true(highest < at.roof - at.hip.y - 0.02, "%s: the arm goes through the roof" % told)


func test_racer_finger_is_out_of_sight_with_both_hands_on_the_wheel() -> void:
	for who in PhotorealRacer.people().size():
		var posed := _posed(who, STEERS / 2, 0)
		var hand := _middle(posed, HAND_L)
		var far := 0.0
		for corner in posed:
			if corner.bone == FINGER:
				far = maxf(far, corner.at.distance_to(hand))
		assert_true(far > 0.0 and far < 0.09, "driver %d's finger sticks out %.0f mm" % [who, far * 1000.0])


func test_racer_hand_is_turned_to_where_the_other_car_is() -> void:
	for told: Array in [[Vector3(-1, 0, 0), 2.0], [Vector3(-1, 0, -1.732), 1.0], [Vector3(-1, 0, 1.732), 3.0], [Vector3(1, 0, -1), 0.0], [Vector3(1, 0, 1), 4.0], [Vector3(1, 0, 0), 2.0], [Vector3.ZERO, 2.0]]:
		assert_almost(PhotorealRacer.aim_of(told[0]), told[1], "aim toward %s" % told[0], 0.05)


func test_racer_gesture_reaches_every_level_of_the_driver() -> void:
	var driver := _cab(_car(0, 1)).driver as PhotorealRacer
	driver.gesture_out_of_window(Vector3(-1, 0, 0), 1.5)
	for figure in driver.figures:
		var given: Vector2 = figure.get_instance_shader_parameter("gesture")
		assert_true(given.is_equal_approx(Vector2(1.0, 2.0)), "%s was told %s" % [figure.name, given])


# Through WindowGesture from the horn, as in a round: nothing here calls the
# driver's method.
func test_racer_gesture_follows_the_horn_out_of_the_window_and_back() -> void:
	var car := _car(0, 1)
	car.audio_enabled = false
	car.freeze = true
	var other := _car(0, 2)
	other.freeze = true
	other.global_position = car.global_position + car.global_basis.x * -5.0  # off to the left
	var cab := _cab(car)
	var driver := cab.driver as PhotorealRacer
	var who: int = PhotorealRacer.look_of(driver.number).who
	var side: float = cab.layout.half + 0.12 + cab.layout.hip.x  # the door, from the hips
	await physics_frames(2)
	car.horn = true
	await physics_frames(120)
	var out: Vector2 = driver.figures[1].get_instance_shader_parameter("gesture")
	assert_true(out.x == 1.0, "a second on the horn and the arm is %.2f out" % out.x)
	assert_true(absf(out.y - 2.0) < 0.1, "the car's to the left and the hand is turned %.2f" % out.y)
	var hand := _middle(_posed(who, STEERS / 2, 1, out), HAND_L)
	assert_true(hand.x < -side - 0.095, "the hand is %.0f mm past the door" % ((-side - hand.x) * 1000.0))
	car.horn = false
	await physics_frames(240)
	var back: Vector2 = driver.figures[1].get_instance_shader_parameter("gesture")
	assert_true(back.x == 0.0, "let go and the arm is still %.2f out" % back.x)
	hand = _middle(_posed(who, STEERS / 2, 1, back), HAND_L)
	assert_true(hand.x > -side, "the hand stayed outside")
