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


func test_hdr_arguments_from_steam_on_linux_keep_the_window_steam_knows() -> void:
	assert_true(SETTINGS.hdr_arguments("X11", "wayland-0", "vulkan", false, true).is_empty(), "Steam would lose the game")


func test_hdr_arguments_from_steam_on_windows_still_ask_for_direct3d() -> void:
	assert_true(SETTINGS.hdr_arguments("Windows", "", "vulkan", false, true) == PackedStringArray(["--rendering-driver", "d3d12"]), "HDR lost on Windows")


func test_hdr_held_off_only_where_steam_is_the_reason() -> void:
	assert_true(SETTINGS.hdr_held_off("X11", "wayland-0", "vulkan", false, true), "not told why HDR is off")
	assert_true(not SETTINGS.hdr_held_off("X11", "wayland-0", "vulkan", false, false), "held off without Steam")
	assert_true(not SETTINGS.hdr_held_off("X11", "", "vulkan", false, true), "Steam blamed where HDR can't work anyway")
	assert_true(not SETTINGS.hdr_held_off("Windows", "", "vulkan", false, true), "held off on Windows")


func test_hdr_note_from_steam_names_the_way_round_it() -> void:
	# Act
	var note := SettingsPage._hdr_note(true)

	# Assert
	assert_true(note.visible and note.text.contains("-- --hdr-in-steam"), "says %s" % note.text)
	note.free()


func test_hdr_cost_on_a_monitor_without_hdr_says_how_to_fix_it() -> void:
	assert_true(SETTINGS.hdr_cost(true, "d3d12", false, false).contains("isn't in HDR mode"), "lost ray tracing for nothing, untold")


func test_hdr_cost_with_ray_tracing_wanted_says_it_is_off() -> void:
	assert_true(SETTINGS.hdr_cost(true, "d3d12", true, true).contains("ray tracing is off"), "ray tracing gone, untold")


func test_hdr_cost_when_nothing_is_lost_is_empty() -> void:
	assert_true(SETTINGS.hdr_cost(true, "d3d12", true, false).is_empty(), "ray tracing wasn't wanted")
	assert_true(SETTINGS.hdr_cost(true, "vulkan", true, true).is_empty(), "Vulkan does both")
	assert_true(SETTINGS.hdr_cost(false, "d3d12", false, true).is_empty(), "HDR is off")


func test_hdr_news_comes_once_a_start() -> void:
	# Arrange
	var settings := SETTINGS.new()

	# Act
	settings.hdr_news()

	# Assert
	assert_true(settings._hdr_told and settings.hdr_news().is_empty(), "told again after every round")
	settings.free()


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


func test_ultra_preset_has_all_of_high_and_says_it_is_more() -> void:
	# Arrange
	var settings: Node = SETTINGS.new()

	# Act
	settings.set_quality(SETTINGS.Quality.ULTRA)

	# Assert
	assert_true(settings.high() and settings.ultra(), "Ultra isn't High and more")
	assert_true(settings.shadowed_lights() == 64 and settings.headlights() and settings.motion_blurred(), "Ultra lacks something High has")
	assert_true(is_equal_approx(settings.render_scale, 1.0) and settings.max_fps == 0, "Ultra scales or limits")
	settings.set_quality(SETTINGS.Quality.HIGH)
	assert_true(settings.high() and not settings.ultra(), "High counts as Ultra")
	settings.free()


func test_ultra_number_saved_before_it_existed_stays_what_it_was() -> void:
	assert_true(SETTINGS.Quality.DECK == 3 and SETTINGS.Quality.ULTRA == 4, "saved settings would now mean another preset")
	assert_true(SETTINGS.QUALITY_NAMES.size() == SETTINGS.Quality.size(), "a preset without a name")


func test_photoreal_ultra_asked_on_the_command_line_overrides_the_setting() -> void:
	assert_true(Photoreal.ultra_wanted(PackedStringArray(["--ultra=1"]), false), "asked for, not given")
	assert_true(not Photoreal.ultra_wanted(PackedStringArray(["--ultra=0"]), true), "turned off, still on")
	assert_true(Photoreal.ultra_wanted(PackedStringArray(["--photoreal=all"]), true), "the setting was forgotten")


func test_first_quality_fits_the_machine() -> void:
	assert_true(SETTINGS.first_quality("macOS", false) == SETTINGS.Quality.MEDIUM, "a laptop's built-in graphics get High")
	assert_true(SETTINGS.first_quality("Linux", true) == SETTINGS.Quality.DECK, "the Deck lost its preset")
	assert_true(SETTINGS.first_quality("Windows", false) == SETTINGS.Quality.HIGH and SETTINGS.first_quality("Linux", false) == SETTINGS.Quality.HIGH, "desktops changed")


func test_hdr_arguments_on_a_mac_are_empty() -> void:
	assert_true(SETTINGS.hdr_arguments("macOS", "", "metal", false).is_empty(), "restarted for nothing: Metal has HDR from the start")


func test_rays_hint_says_why_not_for_each_driver() -> void:
	assert_true(SettingsPage.rays_hint(false, "metal").contains("Mac"), "a Mac player is told to look at their driver")
	assert_true(SettingsPage.rays_hint(false, "d3d12").contains("HDR"), "HDR isn't named as the reason")
	assert_true(SettingsPage.rays_hint(true, "vulkan").contains("Needs High or Ultra"), "supported, yet explained away")
