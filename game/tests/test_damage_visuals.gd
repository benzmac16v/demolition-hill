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
	# The signal comes before the frame is worked out, so the next one shows it.
	await tree.process_frame
	await tree.process_frame

	# Assert: the wheel's axle is no longer level.
	var wheel := car.get_node("Wheels/FL") as Node3D
	var axle := wheel.transform.basis.x.normalized()
	assert_true(absf(axle.y) > 0.08, "wheel axle tilt %.3f" % axle.y)
	car.free()


func test_bent_front_wheels_are_drawn_pointing_outward() -> void:
	# Regression: the drawn wheel turned inward and undid what the physics did.
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	spawn(ground)
	for only_shown: bool in [true, false]:
		var car := _damaged_car()
		car.freeze = only_shown
		car.set_damage_state(PackedByteArray([100, 100, 100, 100, 100, 100, 20, 20, 100, 100]))
		await physics_frames(30)
		await tree.process_frame
		await tree.process_frame

		# Ahead is -Z: a wheel turned left has its right end forward.
		var left: Vector3 = car.get_node("Wheels/FL").transform.basis.x
		var right: Vector3 = car.get_node("Wheels/FR").transform.basis.x
		var turned := [rad_to_deg(atan2(-left.z, left.x)), rad_to_deg(atan2(-right.z, right.x))]
		assert_true(turned[0] > 2.0 and turned[1] < -2.0, "turned left by %.1f and %.1f degrees" % turned)
		car.free()


func test_a_rub_right_after_a_repaint_still_shows() -> void:
	# Arrange: just repainted, so the next rub has to wait its turn.
	var car := _damaged_car()
	await tree.process_frame
	var visuals: DamageVisuals = car.get_node("DamageVisuals")
	for entry in visuals._meshes:
		entry.rebuilt_at = Time.get_ticks_msec()

	# Act
	car.impacted.emit(Vector3(-0.95, 0.0, 0.0), Vector3(1.0, 0.0, 0.0), 6000.0, 0.0)
	await tree.process_frame
	await tree.process_frame
	assert_true(visuals._meshes.any(func(entry): return not entry.hits.is_empty()), "the rub didn't have to wait")
	OS.delay_msec(DamageVisuals.SCRAPE_INTERVAL_MS)
	for i in 30:
		await tree.process_frame

	# Assert
	assert_true(_mask_peak(_mask(car), 1) > 100, "the rub was forgotten")


func test_a_rub_wears_paint_without_reshading_the_metal() -> void:
	# Arrange
	var car: Car = SEDAN.instantiate()
	car.body_style = 0
	spawn(car)
	await physics_frames(2)
	var visuals: DamageVisuals = car.get_node("DamageVisuals")
	var body: Dictionary = visuals._meshes[0]
	visuals._rebuild(body)
	var normals: PackedVector3Array = body.arrays[Mesh.ARRAY_NORMAL]
	var mask: PackedByteArray = body.arrays[Mesh.ARRAY_CUSTOM0]

	# Act: wear alone changes, as after a rub.
	var worn: PackedFloat32Array = body.wear.duplicate()
	worn.fill(1.0)
	body.wear = worn
	visuals._rebuild(body, false)

	# Assert
	assert_true(body.arrays[Mesh.ARRAY_NORMAL] == normals, "shading changed though nothing bent")
	assert_true(body.arrays[Mesh.ARRAY_CUSTOM0] != mask, "the worn paint doesn't show")


func test_a_pile_up_is_crushed_over_several_frames_and_finishes() -> void:
	# Arrange
	var cars: Array = []
	for i in 6:
		var car: Car = SEDAN.instantiate()
		car.body_style = i % 6
		car.position = Vector3(i * 6.0, 1.0, 0.0)
		spawn(car)
		cars.append(car)
	await physics_frames(2)

	# Act: everyone is hit in the same step.
	for car in cars:
		car.impacted.emit(Vector3(0.0, 0.0, -2.6), Vector3(0.0, 0.0, 1.0), 20000.0, 30.0)
	await physics_frames(240)

	# Assert
	for car in cars:
		for entry in car.get_node("DamageVisuals")._meshes:
			assert_true(entry.hits.is_empty() or not entry.instance.is_visible_in_tree(), "%s was never crushed" % entry.instance.name)
	assert_true(DamageVisuals._waiting.is_empty(), "%d cars still waiting" % DamageVisuals._waiting.size())


func test_car_that_arrives_damaged_looks_it_at_once() -> void:
	# Arrange
	var car := _damaged_car()
	var health := PackedByteArray()
	health.resize(Car.Zone.size())
	health.fill(40)
	var whole := _vertices(car, "Body")

	# Act
	car.arrive_damaged(health)
	var at_once := _vertices(car, "Body")
	for i in 5:
		await tree.process_frame

	# Assert
	assert_true(at_once != whole, "it still looks new")
	assert_true(_vertices(car, "Body") == at_once, "dents turned up later")
	car.free()


func test_fallen_part_keeps_its_shape_when_the_car_is_dented_again() -> void:
	# Arrange: a bumper on the track, and the car's own put back.
	var car := _damaged_car()
	var loose: LooseParts = car.get_node("LooseParts")
	var piece: Dictionary = loose._pieces.filter(func(p): return p.node.name == "FrontBumper")[0]
	loose._enter(piece, LooseParts.State.GONE)
	var fallen := piece.debris.get_child(0) as MeshInstance3D
	var before: PackedVector3Array = fallen.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	loose._enter(piece, LooseParts.State.ATTACHED)

	# Act
	await _ram_front(car, 1)

	# Assert
	var own := piece.node.get_node(str(fallen.name)) as MeshInstance3D
	assert_true(own.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] != before, "the bumper put back didn't bend")
	assert_true(fallen.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == before, "the one on the track bent with it")
	piece.debris.free()


func test_engine_smoke_thins_out_round_the_camera() -> void:
	# Arrange
	var car := _damaged_car()

	# Act
	car.set_damage_state(PackedByteArray([45, 80, 80, 80, 22, 0, 100, 100, 100, 100]))
	await tree.process_frame
	await tree.process_frame

	# Assert
	# Not the glass: a lamp may burst on the same frame.
	var plumes := car.find_children("*", "GPUParticles3D", true, false).filter(
		func(p: GPUParticles3D) -> bool: return p.emitting and not p.one_shot and p.position.z < -1.0)
	assert_true(plumes.size() == 2, "%d plumes from a boiling, smoking engine" % plumes.size())
	for plume: GPUParticles3D in plumes:
		var look := (plume.draw_pass_1 as QuadMesh).material as BaseMaterial3D
		assert_true(look.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED and look.distance_fade_max_distance > 4.0, "smoke hides the track from the driver")
