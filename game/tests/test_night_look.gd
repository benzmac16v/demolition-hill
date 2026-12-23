# SPDX-License-Identifier: GPL-3.0-or-later
# Night lighting and open cabs: what each preset pays for, headlights that
# fail with the nose, and a cab that fits inside every body style.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func test_presets_only_high_and_medium_pay_for_lamp_shadows_and_headlights() -> void:
	var settings := SETTINGS.new()
	for quality in [SETTINGS.Quality.LOW, SETTINGS.Quality.DECK]:
		settings.set_quality(quality)
		assert_true(settings.shadowed_lights() == 0 and not settings.headlights(), "%s pays for lights" % SETTINGS.QUALITY_NAMES[quality])
	for quality in [SETTINGS.Quality.MEDIUM, SETTINGS.Quality.HIGH]:
		settings.set_quality(quality)
		assert_true(settings.shadowed_lights() > 0 and settings.headlights(), "%s has no lamp shadows" % SETTINGS.QUALITY_NAMES[quality])
	settings.free()


func test_headlights_fail_as_the_nose_is_smashed() -> void:
	assert_almost(CarLights.strength(100.0, true), 1.0, "fresh car", 1e-6)
	assert_almost(CarLights.strength(30.0, true), 0.5, "one lamp gone", 1e-6)
	assert_almost(CarLights.strength(5.0, true), 0.0, "nose flattened", 1e-6)
	assert_almost(CarLights.strength(100.0, false), 0.0, "dead car", 1e-6)


func test_cab_stays_under_the_roof_in_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange
		var p := CarBodyBuilder.profile(style)
		var parts := CarParts.new()
		var details := Node3D.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 1

		# Act
		CarBodyBuilder._add_cage(parts, p, Vector4.ZERO, rng)
		var cab := CabInterior.install(details, null, p, Vector4.ZERO, false, rng)
		var bounds := parts.dark.commit().get_aabb().merge(cab.mesh.get_aabb())
		details.free()

		# Assert
		var roof: float = CarBodyBuilder.cabin_position(p).y + p.cabin.height * 0.5 + 0.035
		var back: float = p.cabin.z + p.cabin.length * 0.5
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(bounds.end.y < roof, "%s: cab pokes through the roof (%.2f > %.2f)" % [name, bounds.end.y, roof])
		assert_true(bounds.end.z < back and absf(bounds.position.x) < p.half_width, "%s: cab sticks out of the body" % name)


func test_grass_grows_only_inside_the_oval() -> void:
	# Arrange
	var track := RaceTrack.new()
	spawn(track)
	var grass := InfieldGrass.new()
	spawn(grass)

	# Act
	grass.build(track)

	# Assert: every patch is in reach of the infield, none out on the track's far side.
	assert_true(grass.get_child_count() > 50, "hardly any grass (%d patches)" % grass.get_child_count())
	for patch in grass.get_children():
		var lateral: float = track.track_coords((patch as Node3D).position).y
		assert_true(lateral < -track.track_width * 0.5 + InfieldGrass.PATCH * 0.75, "grass patch on the track (%.1f)" % lateral)
