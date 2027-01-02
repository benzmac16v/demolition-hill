# SPDX-License-Identifier: GPL-3.0-or-later
# What the Offroader and the Backwoods have that no other car does: a spare
# wheel outside, a live front axle, a diesel, narrow tyres and, on one of them,
# a top in another colour.
extends "res://tests/test_base.gd"

const CAR := preload("res://scenes/vehicles/sedan.tscn")
const OFFROADERS := [CarBodyBuilder.Style.OFFROADER, CarBodyBuilder.Style.BACKWOODS]


func _car(style: int, modelled := false) -> Car:
	PhotorealCar.forced = modelled
	var car: Car = CAR.instantiate()
	car.body_style = style
	car.number = 9
	car.audio_enabled = false
	car.show_damage = true
	car.position = Vector3(0.0, 0.8, 0.0)
	car.freeze = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _wear(car: Car, zone: int, value: int) -> void:
	var state := car.get_damage_state()
	state[zone] = value
	car.set_damage_state(state)


func _free_debris() -> void:
	for node in tree.root.get_children():
		if node is RigidBody3D and node.name.begins_with("Debris"):
			node.free()


func test_spare_wheel_hangs_behind_the_back_door() -> void:
	for style: int in OFFROADERS:
		for modelled in [false, true]:
			var car := _car(style, modelled)
			var spare := car.get_node("Details/Spare/Tire") as MeshInstance3D

			var box := spare.transform * spare.get_aabb()

			assert_almost(box.size.y * 0.5, car.wheel_radius, "%s's spare isn't the size of its wheels" % CarBodyBuilder.style_name(style), 0.02)
			assert_true(box.position.z > float(CarBodyBuilder.profile(style).length) * 0.5 - 0.09, "%s's spare is inside the car: %s" % [CarBodyBuilder.style_name(style), box])
			car.free()


func test_spare_wheel_worn_tail_drops_it() -> void:
	for modelled in [false, true]:
		var car := _car(CarBodyBuilder.Style.OFFROADER, modelled)

		_wear(car, Car.Zone.REAR, 20)
		await physics_frames(20)

		assert_true((car.get_node("LooseParts") as LooseParts).piece_state("Spare") == LooseParts.State.GONE, "the spare still hangs on a wrecked door")
		car.free()
		_free_debris()


func test_spare_wheel_hurt_nose_leaves_it_on() -> void:
	var car := _car(CarBodyBuilder.Style.OFFROADER)

	_wear(car, Car.Zone.FRONT, 5)
	await physics_frames(20)

	assert_true((car.get_node("LooseParts") as LooseParts).piece_state("Spare") == LooseParts.State.ATTACHED, "the spare fell off a whole tail")
	car.free()
	_free_debris()


func test_spare_wheel_on_the_track_is_round_and_weighs_what_a_wheel_does() -> void:
	for style: int in OFFROADERS:
		for modelled in [false, true]:
			var car := _car(style, modelled)

			_wear(car, Car.Zone.REAR, 20)
			await physics_frames(20)

			var title := CarBodyBuilder.style_name(style)
			var wheels := DroppedParts.beside(car.get_parent()).all().filter(func(part: DroppedParts.Part) -> bool: return part.car == car and part.body.name.begins_with("DebrisSpare"))
			assert_true(wheels.size() == 1, "%s dropped %d spares" % [title, wheels.size()])
			if wheels.size() == 1:
				var wheel: DroppedParts.Part = wheels[0]
				assert_almost(wheel.body.mass, 30.0, "%s's spare, kg" % title, 3.0)
				assert_almost(wheel.size.y * 0.5, car.wheel_radius, "%s's spare, radius" % title, 0.02)
				assert_true(wheel.size.z > 0.15, "%s's spare was flattened to %.2f m" % [title, wheel.size.z])
				var shape := wheel.body.get_children().filter(func(node: Node) -> bool: return node is CollisionShape3D)[0].shape as ConvexPolygonShape3D
				assert_true(shape != null, "%s's spare is a box" % title)
				for point in shape.points if shape != null else PackedVector3Array():
					assert_almost(Vector2(point.x, point.y).length(), wheel.size.x * 0.5, "%s's spare has corners" % title, 0.001)
			car.free()
			_free_debris()


func test_offroader_driver_gets_an_arm_out_through_the_window() -> void:
	var built: Dictionary = WindowArm.sculpt({"skin": 0}, Vector3(0.0, 0.36, -0.45))[2]
	for style: int in OFFROADERS:
		for modelled in [false, true]:
			var car := _car(style, modelled)
			var at: Dictionary = (car.get_node("Details/Cab") as CabInterior).layout
			var opening := WindowArm.window_of(at)
			for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
				var out := WindowArm.joints(built, opening, way, 1.0)
				var share := inverse_lerp(out.elbow.x, out.wrist.x, minf(-opening.side, out.elbow.x))
				var through: Vector3 = out.elbow.lerp(out.wrist, share)

				var title := "%s, to %s" % [CarBodyBuilder.style_name(style), way]
				assert_true(out.wrist.x < -opening.side, "%s: the hand's still inside" % title)
				assert_true(through.y > opening.sill and through.y < at.roof - at.hip.y - 0.08, "%s: through the door or the roof at %.2f, open from %.2f to %.2f" % [title, through.y, opening.sill, at.roof - at.hip.y])
			car.free()


func test_offroader_front_axle_rolls_about_a_higher_point_than_the_suvs() -> void:
	var suv := _car(CarBodyBuilder.Style.SUV)
	for style: int in OFFROADERS:
		var car := _car(style)

		assert_true(car.front_roll_center > suv.front_roll_center, "%s has the SUV's front suspension" % CarBodyBuilder.style_name(style))
		car.free()
	suv.free()


func test_offroader_engines_sound_like_diesels_and_others_do_not() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		for seed_value in 8:
			var voice := CarAudio.voice_for(style, false, seed_value)

			assert_true((voice.diesel > 0.0) == (style in OFFROADERS), "%s's engine burns the wrong fuel" % CarBodyBuilder.style_name(style))


func test_offroader_wheels_are_narrower_than_the_suvs() -> void:
	var widths := {}
	for style: int in OFFROADERS + [CarBodyBuilder.Style.SUV]:
		var car := _car(style, true)
		var wheel := PhotorealCar._wheel_size(car.wheel_radius, CarBodyBuilder.SIZES[style])
		widths[style] = wheel.x / wheel.y
		car.free()

	for style: int in OFFROADERS:
		assert_true(widths[style] < widths[CarBodyBuilder.Style.SUV] - 0.05, "%s has wide tyres: %s" % [CarBodyBuilder.style_name(style), widths])


func test_bolted_top_only_colours_the_cab_behind_the_doors() -> void:
	var style := CarBodyBuilder.Style.BACKWOODS
	var car := _car(style)
	var arrays := (car.get_node("Cabin") as MeshInstance3D).mesh.surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tints: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var shell: Color = CarBodyBuilder.profile(style).shell
	var first := INF
	var steel_last := -INF

	for i: int in arrays[Mesh.ARRAY_INDEX]:
		if absf(tints[i].a - 0.66) < 0.01 and absf(tints[i].b - shell.b) < 0.01:
			first = minf(first, at[i].z)
		elif tints[i].a > 0.9:
			steel_last = maxf(steel_last, at[i].z)

	assert_true(first < INF, "no top")
	assert_true(steel_last <= first + 0.001, "steel at %.2f behind a top from %.2f" % [steel_last, first])
	car.free()
