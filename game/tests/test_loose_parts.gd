# SPDX-License-Identifier: GPL-3.0-or-later
# Bumpers, mirrors and tailpipes working loose, hoods and trunk lids
# popping open: hanging or flapping as their zone wears, breaking off as
# debris that wheels roll through.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _wreck() -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = "LooseTest"
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.number = 9
	car.audio_enabled = false
	car.show_damage = true
	car.position = Vector3(0.0, 0.8, 0.0)
	car.freeze = true
	spawn(car)
	return car


func _set_health(car: Car, zone: int, value: int) -> void:
	var state := car.get_damage_state()
	state[zone] = value
	car.set_damage_state(state)


func _loose(car: Car) -> LooseParts:
	return car.get_node("LooseParts") as LooseParts


func _free_debris() -> void:
	for node in tree.root.get_children():
		if node is RigidBody3D and node.name.begins_with("Debris"):
			node.free()


func test_worn_front_lets_the_bumper_hang() -> void:
	# Arrange
	var car := _wreck()

	# Act
	_set_health(car, Car.Zone.FRONT, 40)
	await physics_frames(30)

	# Assert: hanging, and swung away from where it was bolted.
	var bumper := car.get_node("Details/FrontBumper") as Node3D
	assert_true(_loose(car).piece_state("FrontBumper") == LooseParts.State.DANGLING, "bumper is not hanging")
	assert_true(not bumper.transform.is_equal_approx(Transform3D.IDENTITY), "hanging bumper never moved")
	car.free()


func test_untouched_zone_keeps_its_parts_on() -> void:
	# Arrange
	var car := _wreck()

	# Act: only the front is hurt.
	_set_health(car, Car.Zone.FRONT, 40)
	await physics_frames(10)

	# Assert
	assert_true(_loose(car).piece_state("RearBumper") == LooseParts.State.ATTACHED, "rear bumper came loose")
	assert_true((car.get_node("Details/RearBumper") as Node3D).transform.is_equal_approx(Transform3D.IDENTITY), "rear bumper moved")
	car.free()


func _debris(prefix: String) -> Array[RigidBody3D]:
	var found: Array[RigidBody3D] = []
	for node in tree.root.get_children():
		if node is RigidBody3D and node.name.begins_with(prefix):
			found.append(node)
	return found


func test_wrecked_front_drops_the_bumper_as_debris() -> void:
	# Arrange
	var car := _wreck()

	# Act
	_set_health(car, Car.Zone.FRONT, 0)
	await physics_frames(5)

	# Assert: gone from the car, lying loose beside it.
	var bumpers := _debris("DebrisFrontBumper")
	assert_true(not (car.get_node("Details/FrontBumper") as Node3D).visible, "dropped bumper still on the car")
	assert_true(bumpers.size() == 1, "expected one bumper on the track, got %d" % bumpers.size())
	assert_true(bumpers.size() == 1 and bumpers[0].collision_layer == LooseParts.DEBRIS_LAYER, "debris is on the wrong layer")
	car.free()
	_free_debris()


func test_big_hit_knocks_a_hanging_bumper_off() -> void:
	# Arrange
	var car := _wreck()
	_set_health(car, Car.Zone.FRONT, 40)
	await physics_frames(5)

	# Act
	car.impacted.emit(Vector3(0.2, 0.0, -2.7), Vector3(0.0, 0.0, 1.0), 50000.0, 40.0)

	# Assert
	assert_true(_loose(car).piece_state("FrontBumper") == LooseParts.State.GONE, "hanging bumper survived a big hit")
	car.free()
	_free_debris()


func test_wheels_roll_through_debris() -> void:
	# Arrange / Act
	var car := _wreck()

	# Assert
	assert_true(car.wheel_collision_mask & LooseParts.DEBRIS_LAYER == 0, "wheel raycasts hit debris")
	car.free()


func test_sedan_hood_and_trunk_are_cut_from_the_body() -> void:
	# Arrange / Act
	var car := _wreck()

	# Assert
	assert_true(car.has_node("Details/HoodPanel/Hood"), "no hood panel")
	assert_true(car.has_node("Details/TrunkPanel/TrunkLid"), "no trunk lid")
	car.free()


func test_wagon_has_no_trunk_lid() -> void:
	# Arrange
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.WAGON
	car.audio_enabled = false
	car.show_damage = true
	car.freeze = true

	# Act
	spawn(car)

	# Assert
	assert_true(car.has_node("Details/HoodPanel/Hood"), "wagon lost its hood")
	assert_true(not car.has_node("Details/TrunkPanel"), "wagon grew a trunk lid")
	car.free()


func test_popped_hood_rests_ajar() -> void:
	# Arrange
	var car := _wreck()

	# Act
	_set_health(car, Car.Zone.FRONT, 45)
	await physics_frames(120)

	# Assert: unlatched, and too bent to shut.
	var hood := car.get_node("Details/HoodPanel") as Node3D
	assert_true(_loose(car).piece_state("HoodPanel") == LooseParts.State.DANGLING, "hood did not pop")
	assert_true(absf(hood.transform.basis.z.y) > 0.03, "popped hood lies flat (tilt %.3f)" % hood.transform.basis.z.y)
	car.free()


func test_torn_off_hood_keeps_the_car_paint() -> void:
	# Arrange
	var car := _wreck()
	car.paint = Color(0.1, 0.3, 0.6)

	# Act
	_set_health(car, Car.Zone.FRONT, 0)
	await physics_frames(5)

	# Assert
	var hoods := _debris("DebrisHoodPanel")
	assert_true(hoods.size() == 1, "expected the hood on the track, got %d" % hoods.size())
	if hoods.size() == 1:
		var hood := hoods[0].get_node("Hood") as MeshInstance3D
		var kept: Variant = hood.get_instance_shader_parameter("paint")
		assert_true(kept == car.paint, "torn-off hood lost its paint: %s vs %s" % [kept, car.paint])
	car.free()
	_free_debris()


func test_hard_corner_hit_tears_the_fender_off_and_bares_the_gear() -> void:
	# Arrange
	var car := _wreck()
	await physics_frames(5)

	# Act
	_set_health(car, Car.Zone.LEFT, 50)
	car.impacted.emit(Vector3(-0.98, 0.0, -1.5), Vector3.RIGHT, 24000.0, 50.0)
	await physics_frames(30)
	await tree.process_frame

	# Assert: that fender only, and there's something to see behind it.
	assert_true(_loose(car).piece_state("WingFL") == LooseParts.State.GONE, "fender is still on")
	assert_true(_loose(car).piece_state("WingFR") == LooseParts.State.ATTACHED, "far fender went too")
	assert_true(_debris("DebrisWingFL").size() == 1, "no fender on the track")
	assert_true((car.get_node("Details/RunningGear") as Node3D).visible, "running gear is hidden")
	car.free()
	_free_debris()


func test_light_hit_leaves_the_fender_on() -> void:
	assert_true(not LooseParts.tears_off(Vector3(-0.98, 0, -1.5), Vector3(-0.99, 0, -0.9), Vector3(0, 0, -1.8), 15.0), "a nudge tore the fender off")


func test_flattened_nose_drops_both_front_fenders() -> void:
	# Arrange
	var car := _wreck()

	# Act
	_set_health(car, Car.Zone.FRONT, 10)
	await physics_frames(10)

	# Assert
	for wing in ["WingFL", "WingFR"]:
		assert_true(_loose(car).piece_state(wing) == LooseParts.State.GONE, "%s is still on" % wing)
	assert_true(_loose(car).piece_state("WingRL") == LooseParts.State.ATTACHED, "rear quarter went too")
	car.free()
	_free_debris()


func test_every_style_has_four_panels_over_its_wheels() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		var car: Car = SEDAN.instantiate()
		car.body_style = style
		car.audio_enabled = false
		car.freeze = true
		spawn(car)
		var wings := CarBodyBuilder.panels_of(car).size() - CarBodyBuilder.lids_of(car).size()
		assert_true(wings == 4, "%s has %d" % [CarBodyBuilder.STYLE_NAMES[style], wings])
		car.free()


func test_car_that_arrives_damaged_has_its_loose_parts_hanging_already() -> void:
	# Arrange
	var car := _wreck()
	var health := PackedByteArray()
	health.resize(Car.Zone.size())
	health.fill(100)
	health[Car.Zone.FRONT] = 40

	# Act
	car.arrive_damaged(health)
	var bumper := car.get_node("Details/FrontBumper") as Node3D
	var at_once := bumper.transform
	await physics_frames(30)

	# Assert
	assert_true(_loose(car).piece_state("FrontBumper") == LooseParts.State.DANGLING, "bumper is not hanging")
	assert_true(not at_once.is_equal_approx(Transform3D.IDENTITY), "the bumper starts out straight")
	var turned := rad_to_deg(at_once.basis.get_rotation_quaternion().angle_to(bumper.transform.basis.get_rotation_quaternion()))
	assert_true(turned < 5.0, "the bumper swung another %.0f degrees" % turned)
	car.free()
