# SPDX-License-Identifier: GPL-3.0-or-later
# The one shape that casts the photoreal sedan's shadow.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _sedan(photoreal := true, accessories: Array = []) -> Car:
	PhotorealCar.forced = photoreal
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.accessories = accessories
	car.audio_enabled = false
	car.show_damage = true
	car.freeze = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _shape(car: Car) -> AABB:
	return (car.get_node("Shadow") as CarShadow).mesh.get_aabb()


func test_car_shadow_sound_car_has_no_panel_casting_its_own() -> void:
	var car := _sedan()
	for path in ["Body", "Cabin", "Details"]:
		for mesh: MeshInstance3D in car.get_node(path).find_children("*", "MeshInstance3D", true, false) + [car.get_node(path)].filter(func(node): return node is MeshInstance3D):
			assert_true(mesh.cast_shadow != ON, "%s still casts" % mesh.name)


func _panels(car: Car) -> AABB:
	var whole := AABB()
	for entry in (car.get_node("DamageVisuals") as DamageVisuals)._meshes:
		whole = whole.merge(entry.to_car * entry.instance.mesh.get_aabb())
	return whole


func _assert_fits(car: Car) -> void:
	var shape := _shape(car)
	var whole := _panels(car)
	assert_true((shape.position - whole.position).length() < 0.05 and (shape.end - whole.end).length() < 0.05, "shadow %s of a car %s" % [shape, whole])


func test_car_shadow_covers_what_the_panels_did() -> void:
	_assert_fits(_sedan())


func test_car_shadow_every_extra_from_the_shop_is_covered() -> void:
	for extra in AccessoryCatalog.count():
		# Act
		var car := _sedan(true, [extra])

		# Assert
		var casting := AABB()
		for entry in (car.get_node("DamageVisuals") as DamageVisuals)._meshes:
			if entry.instance.has_meta(CarShadow.CASTS_FOR):
				casting = casting.merge(entry.to_car * entry.instance.mesh.get_aabb())
		var shape := _shape(car)
		assert_true((shape.position - casting.position).length() < 0.05 and (shape.end - casting.end).length() < 0.05, "%s: shadow %s of %s" % [AccessoryCatalog.recipe(extra).name, shape, casting])
		car.free()


func test_car_shadow_dented_nose_shortens_the_shadow() -> void:
	# Arrange
	var car := _sedan()
	var before := _shape(car)

	# Act: undented by the physics, the nose would be drawn back out later on.
	car.crumple_zones = false
	for i in 2:
		car.impacted.emit(Vector3(0.0, -0.05, -2.72), Vector3(0.0, 0.0, 1.0), 60000.0, 60.0)
	await tree.create_timer(0.5).timeout

	# Assert
	assert_true(_shape(car).position.z > before.position.z + 0.2, "the shadow kept its nose")
	assert_true(absf(_shape(car).position.z - _panels(car).position.z) < 0.02, "the shadow's nose isn't where the car's is")


func test_car_shadow_loose_bumper_casts_for_itself_until_put_back() -> void:
	# Arrange
	var car := _sedan()
	var loose: LooseParts = car.get_node("LooseParts")
	var piece: Dictionary = loose._pieces.filter(func(p): return p.node.name == "FrontBumper")[0]
	var bumper: MeshInstance3D = piece.node.get_node("PaintTrim")
	var whole := _shape(car)

	# Act and assert
	loose._enter(piece, LooseParts.State.DANGLING)
	assert_true(bumper.cast_shadow == ON, "a hanging bumper has no shadow")
	assert_true(_shape(car).position.z > whole.position.z + 0.02, "its shadow is still in its old place as well")
	loose._enter(piece, LooseParts.State.GONE)
	assert_true((piece.debris.get_child(0) as MeshInstance3D).cast_shadow == ON, "it lies on the track without a shadow")
	loose._enter(piece, LooseParts.State.ATTACHED)
	assert_true(bumper.cast_shadow != ON and _shape(car).is_equal_approx(whole), "put back, it isn't in the car's shadow")
	piece.debris.free()


func test_car_shadow_torn_off_wing_leaves_debris_that_casts() -> void:
	var car := _sedan()
	var loose: LooseParts = car.get_node("LooseParts")
	var piece: Dictionary = loose._pieces.filter(func(p): return p.node.name == "WingFL")[0]
	loose._enter(piece, LooseParts.State.GONE)
	assert_true((piece.debris.get_child(0) as MeshInstance3D).cast_shadow == ON, "the wing lies there without a shadow")
	piece.debris.free()


func test_car_shadow_ordinary_car_is_left_as_it_was() -> void:
	var car := _sedan(false)
	assert_true(car.get_node_or_null("Shadow") == null, "the shape is on a car that wasn't asked for")
	assert_true((car.get_node("Body") as MeshInstance3D).cast_shadow == ON, "its body lost its shadow")
