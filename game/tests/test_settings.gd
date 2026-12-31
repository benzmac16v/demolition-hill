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


func test_handheld_presets_filter_the_ground_less() -> void:
	# Arrange
	var settings := SETTINGS.new()

	# Act
	settings.set_quality(SETTINGS.Quality.DECK)
	var deck := settings.anisotropy()
	settings.set_quality(SETTINGS.Quality.HIGH)
	var high := settings.anisotropy()

	# Assert
	assert_true(deck == Viewport.ANISOTROPY_2X, "deck filters at level %d" % deck)
	assert_true(high == Viewport.ANISOTROPY_4X, "high filters at level %d" % high)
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


func test_hdr_arguments_x11_window_on_a_wayland_desktop_asks_for_wayland() -> void:
	assert_true(SETTINGS.hdr_arguments("X11", "wayland-0", "vulkan", false) == PackedStringArray(["--display-driver", "wayland"]),
		"HDR can't work without the restart")


func test_hdr_arguments_vulkan_on_windows_asks_for_direct3d() -> void:
	assert_true(SETTINGS.hdr_arguments("Windows", "", "vulkan", false) == PackedStringArray(["--rendering-driver", "d3d12"]),
		"HDR can't work without the restart")


func test_hdr_arguments_where_a_restart_changes_nothing_are_empty() -> void:
	assert_true(SETTINGS.hdr_arguments("X11", "", "vulkan", false).is_empty(), "restarted without a Wayland desktop")
	assert_true(SETTINGS.hdr_arguments("Wayland", "wayland-0", "vulkan", false).is_empty(), "restarted from Wayland")
	assert_true(SETTINGS.hdr_arguments("Windows", "", "d3d12", false).is_empty(), "restarted from Direct3D 12")
	assert_true(SETTINGS.hdr_arguments("Windows", "", "opengl3", false).is_empty(), "restarted without Vulkan or Direct3D 12")


func test_hdr_arguments_after_one_restart_are_empty() -> void:
	assert_true(SETTINGS.hdr_arguments("X11", "wayland-0", "vulkan", true).is_empty(), "would restart forever on Linux")
	assert_true(SETTINGS.hdr_arguments("Windows", "", "vulkan", true).is_empty(), "would restart forever on Windows")


func test_hdr_is_off_by_default_and_not_offered_without_a_screen() -> void:
	# Arrange
	var settings := SETTINGS.new()

	# Assert
	assert_true(not settings.hdr, "on by default")
	assert_true(settings.hdr_offer() == SETTINGS.HdrOffer.NO, "offered on a headless run")
	settings.free()


func test_an_old_deck_preset_gets_the_sharper_picture() -> void:
	assert_true(is_equal_approx(SETTINGS.saved_scale(SETTINGS.Quality.DECK, 0.77), 0.85), "old preset kept")
	assert_true(is_equal_approx(SETTINGS.saved_scale(SETTINGS.Quality.DECK, 0.6), 0.6), "player's own scale lost")
	assert_true(is_equal_approx(SETTINGS.saved_scale(SETTINGS.Quality.HIGH, 0.77), 0.77), "another preset changed")
