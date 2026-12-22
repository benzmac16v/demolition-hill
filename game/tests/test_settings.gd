# SPDX-License-Identifier: GPL-3.0-or-later
# Graphics presets and the settings file.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")


func test_deck_preset_caps_at_60_and_upscales() -> void:
	# Arrange
	var settings := SETTINGS.new()

	# Act
	settings.set_quality(SETTINGS.Quality.DECK)

	# Assert
	assert_true(settings.max_fps == 60, "deck cap is %d" % settings.max_fps)
	assert_true(settings.render_scale < 1.0, "deck preset should upscale")
	assert_true(settings.light_budget() < 16, "deck preset should trim lights")
	settings.free()


func test_high_preset_renders_native_and_uncapped() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.set_quality(SETTINGS.Quality.DECK)

	# Act
	settings.set_quality(SETTINGS.Quality.HIGH)

	# Assert
	assert_true(settings.max_fps == 0 and settings.render_scale == 1.0, "high preset not native/uncapped")
	settings.free()


func test_environment_effects_follow_the_preset() -> void:
	# Arrange
	var settings := SETTINGS.new()
	settings.set_quality(SETTINGS.Quality.LOW)
	var env := Environment.new()
	env.glow_enabled = true
	env.ssao_enabled = true

	# Act
	settings.apply_to_environment(env)

	# Assert
	assert_true(not env.ssao_enabled and not env.glow_enabled, "low preset kept costly effects")
	settings.free()
