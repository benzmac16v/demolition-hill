# SPDX-License-Identifier: GPL-3.0-or-later
# Crush damage: bodies fold, parts bend with them, lamps break, light follows
# the dents, paint cracks and wears through, and battered wheels lean.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const FRONT_HIT_POINT := Vector3(0.0, -0.05, -2.72)


func _damaged_car() -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.number = 5
	car.audio_enabled = false
	car.show_damage = true
	car.position = Vector3(0.0, 0.8, 0.0)
	car.freeze = true
	spawn(car)
	return car


func _vertices(car: Car, path: String) -> PackedVector3Array:
	var mesh := (car.get_node(path) as MeshInstance3D).mesh as ArrayMesh
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


## Hits the nose head-on, hard, and waits for the queued rebuild.
func _ram_front(car: Car, hits: int) -> void:
	for i in hits:
		car.impacted.emit(FRONT_HIT_POINT, Vector3(0.0, 0.0, 1.0), 60000.0, 60.0)
	await tree.process_frame
	await tree.create_timer(0.12).timeout
	await tree.process_frame


func test_frontal_hit_shortens_the_nose() -> void:
	# Arrange
	var car := _damaged_car()
	var before := (car.get_node("Body") as MeshInstance3D).mesh.get_aabb()

	# Act
	await _ram_front(car, 2)

	# Assert
	var after := (car.get_node("Body") as MeshInstance3D).mesh.get_aabb()
	assert_true(after.position.z > before.position.z + 0.3, "nose moved %.2f m" % (after.position.z - before.position.z))
	car.free()


func test_bumper_bends_with_the_body() -> void:
	# Arrange
	var car := _damaged_car()
	var before := _vertices(car, "Details/Chrome")

	# Act
	await _ram_front(car, 2)

	# Assert: the frontmost chrome (the bumper) moved back with the nose.
	var after := _vertices(car, "Details/Chrome")
	var front_before := 0.0
	var front_after := 0.0
	for i in before.size():
		front_before = minf(front_before, before[i].z)
		front_after = minf(front_after, after[i].z)
	assert_true(front_after > front_before + 0.3, "bumper moved %.2f m" % (front_after - front_before))
	car.free()


func test_direct_hit_breaks_the_headlamps() -> void:
	# Arrange
	var car := _damaged_car()

	# Act
	await _ram_front(car, 1)

	# Assert: lamp glow lives in vertex alpha; front lenses go dark.
	var mesh := (car.get_node("Details/Lamps") as MeshInstance3D).mesh as ArrayMesh
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var front_lit := 0
	var front_total := 0
	for i in vertices.size():
		if vertices[i].z < -1.5:
			front_total += 1
			if colors[i].a > 0.01:
				front_lit += 1
	assert_true(front_total > 0 and front_lit < front_total / 4, "%d of %d front lamp vertices still lit" % [front_lit, front_total])
	car.free()


func test_dents_recompute_shading_normals() -> void:
	# Arrange
	var car := _damaged_car()
	var mesh := (car.get_node("Body") as MeshInstance3D).mesh as ArrayMesh
	var before: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]

	# Act
	await _ram_front(car, 1)

	# Assert
	var after: PackedVector3Array = ((car.get_node("Body") as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var turned := 0
	for i in before.size():
		if before[i].dot(after[i]) < 0.95:
			turned += 1
	assert_true(turned > 50, "only %d normals follow the dent" % turned)
	car.free()


func _mask(car: Car) -> PackedByteArray:
	var mesh := (car.get_node("Body") as MeshInstance3D).mesh as ArrayMesh
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]


func _mask_peak(mask: PackedByteArray, channel: int) -> int:
	var peak := 0
	for i in range(channel, mask.size(), 4):
		peak = maxi(peak, mask[i])
	return peak


func test_rub_wears_the_paint_without_denting() -> void:
	# Arrange
	var car := _damaged_car()
	var before := _vertices(car, "Body")

	# Act: a wall rub down the left side, too light to dent.
	for k in 5:
		car.impacted.emit(Vector3(-0.95, -0.1, -1.0 + k * 0.4), Vector3(1.0, 0.0, 0.0), 5000.0, 0.0)
	await tree.create_timer(0.25).timeout
	await tree.process_frame

	# Assert
	assert_true(_mask_peak(_mask(car), 1) > 100, "rub left no wear in the paint mask")
	assert_true(_vertices(car, "Body") == before, "a rub moved the metal")
	car.free()


func test_dent_cracks_the_paint_where_the_metal_bends() -> void:
	# Arrange
	var car := _damaged_car()

	# Act
	await _ram_front(car, 1)

	# Assert
	assert_true(_mask_peak(_mask(car), 0) > 120, "bent metal shows no paint damage")
	car.free()


func test_battered_wheel_leans() -> void:
	# Arrange: front-left wheel zone wrecked, everything else whole.
	var car := _damaged_car()
	var state := PackedByteArray()
	state.resize(10)
	state.fill(100)
	state[6] = 0
	car.set_damage_state(state)

	# Act
	await tree.process_frame

	# Assert: the wheel's axle is no longer level.
	var wheel := car.get_node("Wheels/FL") as Node3D
	var axle := wheel.transform.basis.x.normalized()
	assert_true(absf(axle.y) > 0.08, "wheel axle tilt %.3f" % axle.y)
	car.free()
