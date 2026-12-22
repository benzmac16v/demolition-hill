# SPDX-License-Identifier: GPL-3.0-or-later
# Procedural car bodies, player car settings and synthesized sounds.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const NET_SESSION := preload("res://scripts/net/net_session.gd")


func _styled_car(style: int) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = 42
	car.audio_enabled = false
	car.position = Vector3(0.0, 0.8, 0.0)
	car.freeze = true
	spawn(car)
	return car


func test_every_body_style_builds_a_dense_painted_body() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange / Act
		var car := _styled_car(style)
		var arrays := (car.get_node("Body") as MeshInstance3D).mesh.surface_get_arrays(0)

		# Assert
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		assert_true(vertices.size() > 500, "style %d body too coarse to crush (%d vertices)" % [style, vertices.size()])
		assert_true(arrays[Mesh.ARRAY_COLOR] != null, "style %d body has no panel colours" % style)
		assert_true(car.has_node("Details"), "style %d has no details" % style)
		car.free()


func test_styled_body_crushes_and_keeps_its_panel_colours() -> void:
	# Arrange
	var car := _styled_car(CarBodyBuilder.Style.WAGON)
	car.freeze = false
	await physics_frames(2)
	var body := car.get_node("Body") as MeshInstance3D
	var hit := Vector3(0.0, 0.0, -2.7)
	var before: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var nearest := 0
	for i in before.size():
		if before[i].distance_to(hit) < before[nearest].distance_to(hit):
			nearest = i

	# Act: the signal a nose hit produces.
	car.impacted.emit(hit, Vector3(0.0, 0.0, 1.0), 20000.0, 40.0)

	# Assert: the nose pushed back (toward +Z), colours intact.
	var arrays := body.mesh.surface_get_arrays(0)
	var after: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	assert_true(after[nearest].z > before[nearest].z + 0.05, "styled body was not crushed")
	assert_true(arrays[Mesh.ARRAY_COLOR] != null, "crushing lost the panel colours")


func test_body_style_is_cosmetic_only() -> void:
	# Arrange / Act
	var plain: Car = SEDAN.instantiate()
	plain.audio_enabled = false
	spawn(plain)
	var van := _styled_car(CarBodyBuilder.Style.VAN)

	# Assert: same mass and colliders whatever the look.
	assert_almost(van.mass, plain.mass, "style changed the mass")
	assert_true(van.get_node("LowerCollider").shape.size == plain.get_node("LowerCollider").shape.size, "style changed the collider")


func test_player_look_from_the_network_is_clamped() -> void:
	# Arrange
	var hostile := {"paint": Color(5, -2, 0.5, 0.1), "style": 99, "number": -7}

	# Act
	var entry := NET_SESSION._entry("x", hostile)

	# Assert
	assert_true(entry.paint == Color(1, 0, 0.5, 1), "paint not clamped to an opaque colour: %s" % entry.paint)
	assert_true(entry.style == NET_SESSION.STYLE_COUNT - 1, "style not clamped: %d" % entry.style)
	assert_true(entry.number == 0, "number not clamped: %d" % entry.number)


func test_player_look_with_wrong_types_falls_back_to_defaults() -> void:
	# Arrange / Act
	var entry := NET_SESSION._entry("x", {"paint": "red", "style": "van", "number": 4.5})

	# Assert
	assert_true(entry.paint == Color.WHITE and entry.style == 0 and entry.number == 0, "bad types kept: %s" % entry)


func test_sound_bank_synthesizes_looping_engine_and_crashes() -> void:
	# Arrange / Act
	var engine := SoundBank.engine()
	var crash := SoundBank.crash(1)

	# Assert
	assert_true(engine.loop_mode == AudioStreamWAV.LOOP_FORWARD, "engine sound must loop")
	assert_true(engine.data.size() > SoundBank.MIX_RATE, "engine loop too short")
	assert_true(crash.loop_mode == AudioStreamWAV.LOOP_DISABLED, "crash sound must not loop")
	assert_true(SoundBank.crash(0) != SoundBank.crash(2), "crash variants should differ")


func test_engine_loop_holds_whole_firing_cycles() -> void:
	# Arrange
	var firing := SoundBank.ENGINE_BASE_RPM / 60.0 * SoundBank.CYLINDERS * 0.5

	# Act
	var samples := SoundBank.engine().data.size() / 2
	var cycles := samples * firing / SoundBank.MIX_RATE

	# Assert: a whole number of cycles, so the loop seam doesn't click.
	assert_true(absf(cycles - roundf(cycles)) < 0.05, "loop holds %.3f firing cycles" % cycles)
