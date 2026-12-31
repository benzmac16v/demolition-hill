# SPDX-License-Identifier: GPL-3.0-or-later
# The Christmas level: what the tyres stand on, what they throw up, and that
# the decorations stay off the other tracks.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PACKED_SNOW := 8
const LOOSE_SNOW := 9
const ICE := 10


func _round(paving: int) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = 0
	Game.round_config = {"paving": paving}
	spawn(round_node)
	Game.round_config = {}
	return round_node


func test_snow_track_has_only_snow_and_ice_under_the_wheels() -> void:
	# Arrange
	var track := RaceTrack.new()
	track.paving = RaceTrack.Paving.SNOW
	spawn(track)
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var seen := {}

	# Act: set the car down in 40 places round the lap.
	for i in 40:
		var place := track.transform_at(track.lap_length() * i / 40.0, [-6.0, -2.0, 2.0, 6.0][i % 4])
		car.global_transform = place.translated(Vector3.UP * 0.6)
		car.linear_velocity = Vector3.ZERO
		car.angular_velocity = Vector3.ZERO
		await physics_frames(40)
		for wheel in 4:
			if car.is_wheel_in_contact(wheel):
				seen[car.get_wheel_surface(wheel)] = true

	# Assert
	for surface in [PACKED_SNOW, LOOSE_SNOW, ICE]:
		assert_true(seen.has(surface), "never stood on surface %d (saw %s)" % [surface, seen.keys()])
	assert_true(seen.size() == 3, "expected 3, got %s" % seen.size())


func test_snow_round_is_decorated_for_christmas() -> void:
	# Act
	var round_node := _round(RaceTrack.Paving.SNOW)
	await physics_frames(3)

	# Assert
	assert_true(round_node.find_child("ChristmasTree", true, false) != null, "no tree")
	assert_true(round_node.rig.truck.find_child("RedNose", true, false) != null, "no red nose")
	round_node.free()


func test_dirt_round_has_no_christmas_decorations() -> void:
	# Act
	var round_node := _round(RaceTrack.Paving.DIRT)
	await physics_frames(3)

	# Assert
	assert_true(round_node.find_child("ChristmasTree", true, false) == null, "a tree in summer")
	assert_true(round_node.rig.truck.find_child("RedNose", true, false) == null, "a red nose in summer")
	round_node.free()


func test_spinning_on_snow_throws_powder_but_no_mud_or_smoke() -> void:
	# Act
	var thrown := CarEffects.thrown_up(LOOSE_SNOW, 10.0, Vector2(1.0, 0.0))

	# Assert
	assert_true(thrown.y > 0.5, "no powder")
	assert_true(thrown.x == 0.0, "expected 0.0, got %s" % thrown.x)
	assert_true(thrown.z == 0.0, "expected 0.0, got %s" % thrown.z)


func test_spinning_on_snow_throws_white_clumps_that_drop() -> void:
	# Arrange
	var track := RaceTrack.new()
	track.paving = RaceTrack.Paving.SNOW
	spawn(track)
	var car: Car = SEDAN.instantiate()
	spawn(car)
	car.global_transform = track.transform_at(40.0, 6.0).translated(Vector3.UP * 0.6)
	await physics_frames(60)

	# Act
	car.set_driver_input(1.0, 0.0, 0.0, false)
	await physics_frames(180)

	# Assert
	var effects := car.find_children("*", "CarEffects", true, false)[0] as CarEffects
	var clods: GPUParticles3D = effects.get_node("Clods")
	var powder: GPUParticles3D = effects.get_node("Dust")
	var shade: Color = ((clods.process_material as ParticleProcessMaterial).color_initial_ramp as GradientTexture1D).gradient.get_color(0)
	assert_true(clods.emitting, "no clumps")
	assert_true(shade.get_luminance() > 0.5, "the snow is mud coloured")
	assert_true((powder.process_material as ParticleProcessMaterial).gravity.y < 0.0, "powder rises like dust")
	assert_true(powder.amount_ratio < clods.amount_ratio, "more powder than clumps")
