# SPDX-License-Identifier: GPL-3.0-or-later
# Motion blur and the lens: when they're on, and that they can be turned off.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")


func _world() -> WorldEnvironment:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.glow_enabled = true
	spawn(world)
	return world


func test_motion_blur_only_runs_on_the_higher_presets_and_when_wanted() -> void:
	var settings := SETTINGS.new()
	for quality in SETTINGS.Quality.values():
		settings.set_quality(quality)
		settings.motion_blur = true
		var able: bool = quality in [SETTINGS.Quality.HIGH, SETTINGS.Quality.ULTRA, SETTINGS.Quality.MEDIUM]
		assert_true(settings.motion_blurred() == able, "%s" % SETTINGS.QUALITY_NAMES[quality])
		settings.motion_blur = false
		assert_true(not settings.motion_blurred(), "can't be turned off on %s" % SETTINGS.QUALITY_NAMES[quality])
	settings.free()


func test_blur_looks_the_same_at_any_frame_rate() -> void:
	# Movement per frame times frames' worth is movement in a fixed time.
	for fps in [30.0, 60.0, 100.0]:
		assert_almost(MotionBlur.shutter_for(1.0 / fps) / fps, MotionBlur.SHUTTER_SECONDS, "%d fps" % fps, 1e-5)
	assert_true(MotionBlur.shutter_for(0.0) <= 1.0, "more than a frame of movement")


func test_lens_can_be_switched_off() -> void:
	var before: bool = Settings.lens_effects
	for on in [true, false]:
		Settings.lens_effects = on
		var world := _world()
		var effects := CameraEffects.new(world)
		spawn(effects)
		assert_true(effects.has_node("Lens") == on, "lens %s" % on)
		assert_true((world.environment.glow_map != null) == on, "dirt %s" % on)
	Settings.lens_effects = before


func test_lens_follows_the_picture_into_hdr_and_back() -> void:
	# Arrange
	var before: bool = Settings.lens_effects
	Settings.lens_effects = true
	var effects := CameraEffects.new(_world())
	spawn(effects)
	var view := effects.get_viewport()
	var was := view.use_hdr_2d
	var lens: ShaderMaterial = effects.get_node("Lens").material
	for on in [true, false]:
		# Act
		view.use_hdr_2d = on
		effects._process(0.01)

		# Assert
		assert_true(lens.get_shader_parameter("linear_light") == on, "HDR %s" % on)
	view.use_hdr_2d = was
	Settings.lens_effects = before


func test_blur_shader_compiles_wherever_there_is_a_graphics_card() -> void:
	if RenderingServer.get_rendering_device() == null:
		return  # headless
	assert_true(MotionBlur.attach(_world()) != null, "did not start")
