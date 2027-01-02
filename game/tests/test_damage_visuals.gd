# SPDX-License-Identifier: GPL-3.0-or-later
# Crush damage: bodies fold, parts bend with them, lamps break, light follows
# the dents, paint cracks and wears through, and battered wheels lean.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const FRONT_HIT_POINT := Vector3(0.0, -0.05, -2.72)


func _damaged_car(style := CarBodyBuilder.Style.SEDAN) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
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
	var plumes := car.find_children("*", "GPUParticles3D", true, false).filter(
		func(p: GPUParticles3D) -> bool: return p.emitting and p.get_parent() is DamageVisuals)
	assert_true(plumes.size() == 2, "%d plumes from a boiling, smoking engine" % plumes.size())
	for plume: GPUParticles3D in plumes:
		var look := (plume.draw_pass_1 as QuadMesh).material as BaseMaterial3D
		assert_true(look.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED and look.distance_fade_max_distance > 4.0, "smoke hides the track from the driver")


## Everything that reshapes a car in an online arcade race, in an order that only
## depends on `order`: hits of all sizes from every side, the host's word on the
## damage, patching up and the tow truck.
func _wreck_at_random(car: Car, order: int, hits: int) -> void:
	var visuals: DamageVisuals = car.get_node("DamageVisuals")
	var rng := RandomNumberGenerator.new()
	rng.seed = order
	for n in hits:
		var along := rng.randf_range(-0.9, 0.9)
		var end := rng.randf() < 0.5
		var out := (Vector3.FORWARD if end else Vector3.LEFT) * (1.0 if rng.randf() < 0.5 else -1.0)
		var point := Vector3(along, 0.0, out.z * 2.7) if end else Vector3(out.x * 0.98, 0.0, along * 2.7)
		var push := (-out + Vector3(rng.randf_range(-0.4, 0.4), 0.0, rng.randf_range(-0.4, 0.4))).normalized()
		var impulse := rng.randf_range(3000.0, 15000.0) if rng.randf() < 0.9 else 90000.0
		car.impacted.emit(point, push, impulse, maxf(car.apply_impact(point, impulse), 1.0))
		while visuals._apply_next():
			pass
		var state := car.get_damage_state()
		var least := 35 if not car.is_alive() else 0
		for zone in state.size():
			state[zone] = clampi(state[zone] + (30 if n % 9 == 8 else 0), least, 100)
		car.set_damage_state(state)
		visuals._fit()
		while visuals._apply_next():
			pass


func test_wrecked_car_hit_again_and_again_keeps_every_point_near_its_place() -> void:
	# Regression (#166): the fit to the metal deepened the same dents by up to 1.6
	# times after every hit, and a wreck threw its bodywork across the track.
	for photoreal: bool in [true, false]:
		for style: int in [CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.MUSCLE, CarBodyBuilder.Style.VAN]:
			# Arrange
			PhotorealCar.forced = photoreal
			var car := _damaged_car(style)
			PhotorealCar.forced = false
			var visuals: DamageVisuals = car.get_node("DamageVisuals")

			# Act
			_wreck_at_random(car, 1 + style, 60)

			# Assert: and the last resort had nothing to do.
			var title := "%s%s" % [CarBodyBuilder.style_name(style), ", modelled" if photoreal else ""]
			assert_true(not visuals._reported, "%s: only the last resort held it together" % title)
			for entry in visuals._meshes:
				assert_true(DHCrush.hold_near(entry.current, entry.original, 1.2).is_empty(), "%s: %s is out of shape" % [title, entry.instance.name])
				var box := (entry.instance as MeshInstance3D).mesh.get_aabb()
				assert_true(box.is_finite() and box.size.length() < 8.0, "%s: %s is %s across" % [title, entry.instance.name, box.size])
			car.free()


func test_impossible_hits_leave_the_car_as_it_was() -> void:
	# Arrange
	var car := _damaged_car()
	var visuals: DamageVisuals = car.get_node("DamageVisuals")
	var before := _vertices(car, "Body")

	# Act
	for hit: Array in [
		[Vector3(NAN, 0.0, 0.0), Vector3.BACK, 9000.0, 20.0],
		[FRONT_HIT_POINT, Vector3(0.0, INF, 0.0), 9000.0, 20.0],
		[FRONT_HIT_POINT, Vector3.BACK, NAN, 20.0],
		[FRONT_HIT_POINT, Vector3.BACK, 9000.0, INF],
		[FRONT_HIT_POINT * 1000.0, Vector3.BACK, 9000.0, 20.0],
		[FRONT_HIT_POINT, Vector3.BACK, 9000.0, 1e30]]:
		visuals._on_impacted(hit[0], hit[1], hit[2], hit[3])
	while visuals._apply_next():
		pass

	# Assert
	assert_true(_vertices(car, "Body") == before, "an impossible hit dented it")
	assert_true(visuals._reported, "nothing in the log says so")


func test_shape_gone_wrong_is_brought_back_before_it_is_drawn() -> void:
	# Arrange: as if something had thrown two points off the body.
	var car := _damaged_car()
	var visuals: DamageVisuals = car.get_node("DamageVisuals")
	var body: Dictionary = visuals._meshes[0]
	var thrown: PackedVector3Array = body.current
	thrown[0] += Vector3(500.0, 0.0, 0.0)
	thrown[1] = Vector3(NAN, 0.0, 0.0)
	body.current = thrown

	# Act
	car.impacted.emit(Vector3(0.0, 0.0, 2.7), Vector3.FORWARD, 9000.0, 20.0)
	while visuals._apply_next():
		pass

	# Assert
	var box := (car.get_node("Body") as MeshInstance3D).mesh.get_aabb()
	assert_true(box.is_finite() and box.size.length() < 8.0, "the body is %s across" % box.size)
	assert_true(visuals._reported, "nothing in the log says so")


func test_crushing_waits_out_a_lone_frame_with_an_extra_tick() -> void:
	assert_true(DamageVisuals.budget_for(2, 1) == 0, "adds to a frame that's late already")


func test_crushing_goes_on_when_every_frame_has_extra_ticks() -> void:
	assert_true(DamageVisuals.budget_for(2, 2) == DamageVisuals.BUDGET_USEC, "dents never show on a slow computer")


func test_crushing_gets_more_time_in_a_frame_without_a_tick() -> void:
	assert_true(DamageVisuals.budget_for(0, 1) > DamageVisuals.budget_for(1, 1), "no use made of the easy frames")
