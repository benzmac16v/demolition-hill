# SPDX-License-Identifier: GPL-3.0-or-later
# Steam and engine smoke of the photoreal look.
extends "res://tests/test_base.gd"


func test_steam_flow_grows_with_the_damage() -> void:
	assert_true(PhotoPlume.steam_flow(100.0, 100.0) == 0.0, "a sound radiator steams")
	var weeping := PhotoPlume.steam_flow(20.0, 60.0)
	var holed := PhotoPlume.steam_flow(0.0, 60.0)
	assert_true(weeping > 0.0 and weeping < holed, "a holed radiator steams no more than a weeping one")
	assert_true(PhotoPlume.steam_flow(0.0, 10.0) > holed, "a crushed nose lets out no more steam")


func test_plume_starts_and_stops_with_its_flow() -> void:
	# Arrange
	var plume := PhotoPlume.steam(Vector3.ZERO, DamageVisuals.CLEAR_OF_SMOKE)
	spawn(plume)

	# Act
	plume.flow = 0.6
	await tree.process_frame  # comes before the nodes' own _process
	await tree.process_frame
	var boiling := plume.emitting
	plume.flow = 0.0
	await tree.process_frame
	await tree.process_frame

	# Assert
	assert_true(boiling, "no steam from a holed radiator")
	assert_true(not plume.emitting, "steam from a sound radiator")


func test_steam_is_gone_within_metres_and_thin_round_the_camera() -> void:
	for plume: PhotoPlume in [PhotoPlume.steam(Vector3.ZERO, DamageVisuals.CLEAR_OF_SMOKE), PhotoPlume.smoke(Vector3.ZERO, DamageVisuals.CLEAR_OF_SMOKE)]:
		var look := (plume.draw_pass_1 as QuadMesh).material as ShaderMaterial
		assert_true(look.get_shader_parameter("gone_at") <= 6.0, "a plume as tall as the fence")
		assert_true(look.get_shader_parameter("clear_to") > 4.0, "smoke hides the track from the driver")
		assert_true(look.get_shader_parameter("right_left_up_cover") != null, "a plume has no picture")
		plume.free()


func test_wrecked_photoreal_car_steams_and_smokes_in_wisps() -> void:
	# Arrange
	var before := Photoreal.by_default
	Photoreal.by_default = true
	var car: Car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.audio_enabled = false
	car.show_damage = true
	car.freeze = true
	spawn(car)
	Photoreal.by_default = before

	# Act
	car.set_damage_state(PackedByteArray([45, 80, 80, 80, 22, 0, 100, 100, 100, 100]))
	await tree.process_frame
	await tree.process_frame

	# Assert
	var plumes := car.find_children("*", "GPUParticles3D", true, false).filter(
		func(p: GPUParticles3D) -> bool: return p is PhotoPlume and p.emitting)
	assert_true(plumes.size() == 2, "%d plumes from a boiling, smoking engine" % plumes.size())
