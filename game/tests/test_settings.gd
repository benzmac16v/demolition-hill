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


func test_needs_wayland_only_for_an_x11_window_on_a_wayland_desktop() -> void:
	assert_true(SETTINGS.needs_wayland(true, "X11", "wayland-0", ""), "HDR can't work without the restart")
	assert_true(not SETTINGS.needs_wayland(false, "X11", "wayland-0", ""), "restarted with HDR off")
	assert_true(not SETTINGS.needs_wayland(true, "X11", "", ""), "restarted without a Wayland desktop")
	assert_true(not SETTINGS.needs_wayland(true, "Wayland", "wayland-0", ""), "restarted from Wayland")
	assert_true(not SETTINGS.needs_wayland(true, "Windows", "", ""), "restarted on Windows")


func test_needs_wayland_gives_up_after_one_restart() -> void:
	assert_true(not SETTINGS.needs_wayland(true, "X11", "wayland-0", "1"), "would restart forever")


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
