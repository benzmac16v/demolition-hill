# SPDX-License-Identifier: GPL-3.0-or-later
# Autoload "Settings": graphics quality, display and volume, saved to
# user://settings.cfg (next to the player's name and car, which Net keeps).
#
# On a Steam Deck the first launch picks the DECK preset: 60 fps cap, FSR
# upscaling from ~77% resolution and the costly effects off, so a full
# 16-car round holds a locked 60.
extends Node

# Saved by number: new ones go at the end.
enum Quality { LOW, MEDIUM, HIGH, DECK, ULTRA }

const QUALITY_NAMES := ["Low", "Medium", "High", "Steam Deck", "Ultra"]
const PATH := "user://settings.cfg"
const CONTROL_DEFAULTS := {"look_speed": 110.0, "camera_shake": 0.6, "vibration": 0.7, "engine_vibration": 0.5,
	"steering_deadzone": 0.15, "steering_curve": 1.0, "gyro_degrees": 35.0}
const CONTROL_RANGES := {"look_speed": [30.0, 360.0], "camera_shake": [0.0, 1.0], "vibration": [0.0, 1.0],
	"steering_deadzone": [0.0, 0.5], "steering_curve": [1.0, 2.5], "engine_vibration": [0.0, 1.0], "gyro_degrees": [15.0, 70.0]}
## Set for the copy of the game that _restart_for_hdr() starts.
const RESTARTED := "DEMO_HILL_RESTARTED"
## After a "--": HDR on Linux also when started from Steam.
const HDR_IN_STEAM := "--hdr-in-steam"
## Mix at full sliders, dB: leaves room for a crash to stand out before the
## master limiter steps in.
const BUS_TRIM := {&"Engines": 0.0, &"Pack": -7.0, &"Effects": -6.0, &"Mechanical": -6.0, &"Impacts": -2.0, &"Crowd": -14.0}

var quality := Quality.HIGH
var fullscreen := false
var vsync := true
## 3D render scale (FSR 1 upscales below 1.0).
var render_scale := 1.0
var max_fps := 0
## Reflections and bounced light traced by the graphics card (RayLighting).
## Only means something where ray_traced() says so.
var ray_tracing := false
## Lamps, sparks and the moon brighter than the menu's white, on a monitor
## that can show it. See hdr_offer().
var hdr := false
## Streaks on what moves across the screen. See motion_blurred().
var motion_blur := true
## What a real lens adds: darker corners, a little grain, and dirt that shows
## round bright lamps.
var lens_effects := true
## Shift gears yourself instead of leaving it to the automatic.
var manual_gearbox := false
## A monster truck's back wheels steer by themselves at low speed.
var auto_rear_steer := true
## Ease off spinning wheels and locked brakes for the player. Adds no grip.
var driving_help := true
## Keys and buttons the player has picked (see InputSetup.apply_bindings).
var bindings := {}
## Degrees a second the camera turns at most while looking around.
var look_speed := 110.0
## How much a crash jolts the camera and the gamepad, 0-1.
var camera_shake := 0.6
var vibration := 0.7
## How much of the engine is felt in the gamepad, as a share of `vibration`.
var engine_vibration := 0.5
## Steer by tilting the gamepad, and the degrees that make full lock.
var gyro_steering := false
var gyro_degrees := 35.0
## Share of the stick's travel that does nothing, and how gently it starts
## after that: 1 is straight, higher is finer near the middle.
var steering_deadzone := 0.15
var steering_curve := 1.0
## Which versions the menu offers: "stable", "beta", or "" until chosen.
var update_channel := ""
## Mods in the folder that the player has switched off, by id.
var mods_off: Array = []
## Friends in this player's lobby may get the mods that are on.
var share_mods := true
## The mod that holds the tracks this player draws (MyTracks), by id.
var tracks_folder := ""
var master_volume := 0.8
var engine_volume := 1.0
var pack_volume := 1.0
var effects_volume := 1.0
var crowd_volume := 1.0


## Whether this copy was started by _restart_for_hdr().
var _restarted := false
var _from_steam := SteamLaunch.here()
var _hdr_told := false


func _ready() -> void:
	ThemeDB.fallback_font = FairTheme.BOLD  # everything outside the menu too
	ShaderClock.start()
	_build_buses()
	_load()
	_restarted = not OS.get_environment(RESTARTED).is_empty()
	OS.unset_environment(RESTARTED)  # or the copy an update starts would have it too
	if hdr and not _hdr_arguments().is_empty():
		_restart_for_hdr()
		return
	# The tests draw nothing, and ask for the photoreal parts they're about.
	Photoreal.by_default = high() and DisplayServer.get_name() != "headless"
	Photoreal.ultra_by_default = ultra() and DisplayServer.get_name() != "headless"
	apply()
	apply_controls()


func apply_controls() -> void:
	InputSetup.apply_bindings(bindings, steering_deadzone)


static func is_steam_deck() -> bool:
	if OS.get_environment("SteamDeck") == "1":
		return true
	var os_release := FileAccess.get_file_as_string("/etc/os-release")
	return os_release.contains("ID=steamos")


## The preset for a first launch. Macs share their memory with the graphics, and
## most have no fan to speak of: the photorealistic look is for the player to try.
static func first_quality(os_name: String, steam_deck: bool) -> Quality:
	if steam_deck:
		return Quality.DECK
	return Quality.MEDIUM if os_name == "macOS" else Quality.HIGH


## Sets quality and the values that come with it (scale, fps cap).
func set_quality(value: Quality) -> void:
	quality = value
	match quality:
		Quality.DECK:
			render_scale = 0.85
			max_fps = 60
		Quality.LOW:
			render_scale = 0.85
			max_fps = 0
		_:
			render_scale = 1.0
			max_fps = 0


## The photorealistic look: High, and Ultra, which spends twice the time on a
## frame (60 frames a second where High aims for 120).
func high() -> bool:
	return quality == Quality.HIGH or quality == Quality.ULTRA


func ultra() -> bool:
	return quality == Quality.ULTRA


## Whether rounds should be lit by ray tracing: asked for, on High or Ultra,
## and the graphics card can.
func ray_traced() -> bool:
	return ray_tracing and high() and RayLighting.is_supported()


## Whether rounds get motion blur: it costs too much for the lower presets.
func motion_blurred() -> bool:
	return motion_blur and (high() or quality == Quality.MEDIUM)


## What the HDR setting can do here.
enum HdrOffer { NO, AFTER_RESTART, YES, NOT_FROM_STEAM }


func hdr_offer() -> HdrOffer:
	if DisplayServer.has_feature(DisplayServer.FEATURE_HDR_OUTPUT) and DisplayServer.window_is_hdr_output_supported():
		return HdrOffer.YES
	if _hdr_held_off():
		return HdrOffer.NOT_FROM_STEAM
	return HdrOffer.NO if _hdr_arguments().is_empty() else HdrOffer.AFTER_RESTART


func _hdr_arguments() -> PackedStringArray:
	return hdr_arguments(DisplayServer.get_name(), OS.get_environment("WAYLAND_DISPLAY"),
		RenderingServer.get_current_rendering_driver_name(), _restarted, _stays_with_steam())


func _stays_with_steam() -> bool:
	return _from_steam and not HDR_IN_STEAM in OS.get_cmdline_user_args()


## Whether HDR would work here, if the game hadn't been started from Steam.
func _hdr_held_off() -> bool:
	return hdr_held_off(DisplayServer.get_name(), OS.get_environment("WAYLAND_DISPLAY"),
		RenderingServer.get_current_rendering_driver_name(), _restarted, _stays_with_steam())


static func hdr_held_off(display: String, wayland_display: String, graphics_driver: String, restarted: bool, stay_with_steam: bool) -> bool:
	return hdr_arguments(display, wayland_display, graphics_driver, restarted, stay_with_steam).is_empty() \
		and not hdr_arguments(display, wayland_display, graphics_driver, restarted, false).is_empty()


## Whether this run is to be HDR: what the player chose, unless that has to
## wait for a start without Steam.
func hdr_this_run() -> bool:
	return hdr and not _hdr_held_off()


## What the game has to be started with before it can be HDR; empty if it is
## already, or never can be. On Linux only Wayland windows can, and Godot opens
## X11 ones unless told otherwise. On Windows only Direct3D 12 can, and it
## can't trace rays, so the game starts on Vulkan. `restarted` stops a second
## try when the first didn't work out. `stay_with_steam` keeps the X11 window:
## Steam can't stream the Wayland one, and its controller layout is lost.
static func hdr_arguments(display: String, wayland_display: String, graphics_driver: String, restarted: bool, stay_with_steam := false) -> PackedStringArray:
	if restarted:
		return []
	if display == "X11" and not wayland_display.is_empty() and not stay_with_steam:
		return ["--display-driver", "wayland"]
	if display == "Windows" and graphics_driver == "vulkan":
		return ["--rendering-driver", "d3d12"]
	return []


## What HDR costs this player, for the menu to say once after a start.
func hdr_news() -> String:
	if _hdr_told:
		return ""
	_hdr_told = true
	if hdr and _hdr_held_off():
		return "HDR is off this time, because the game was started from Steam. Settings says more."
	return hdr_cost(hdr, RenderingServer.get_current_rendering_driver_name(), hdr_offer() == HdrOffer.YES,
		ray_tracing and high())


## `showing` is whether the monitor is in HDR mode. Only Direct3D 12 costs
## anything: ray tracing.
static func hdr_cost(wanted: bool, graphics_driver: String, showing: bool, wants_rays: bool) -> String:
	if not wanted or graphics_driver != "d3d12":
		return ""
	if not showing:
		return "Your monitor isn't in HDR mode. Switch HDR on in Windows' display settings, or off in this game's settings: ray tracing doesn't work with it."
	return "HDR is on, so ray tracing is off. You can change that in Settings." if wants_rays else ""


func _restart_for_hdr() -> void:
	OS.set_environment(RESTARTED, "1")
	var arguments := _hdr_arguments()
	if OS.has_feature("editor"):  # run from source: the engine keeps --path to itself
		arguments.append_array(["--path", ProjectSettings.globalize_path("res://")])
	arguments.append_array(OS.get_cmdline_args())
	if not OS.get_cmdline_user_args().is_empty():
		arguments.append("--")
		arguments.append_array(OS.get_cmdline_user_args())
	OS.set_restart_on_exit(true, arguments)
	get_tree().quit()


## Applies everything that isn't per-scene (window, viewport, audio).
func apply() -> void:
	# Dust and smoke overdraw is the costliest effect at handheld resolutions.
	CarEffects.density = 0.5 if quality == Quality.DECK or quality == Quality.LOW else 1.0
	CarBodyBuilder.lite_paint = quality == Quality.DECK or quality == Quality.LOW
	RenderingServer.global_shader_parameter_set("dh_terrain_detail", 0.0 if quality == Quality.DECK or quality == Quality.LOW else 1.0)
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps
	var viewport := get_viewport()
	# The engine drops back to a normal picture by itself while the monitor
	# isn't in HDR mode, and follows it when that changes.
	viewport.use_hdr_2d = hdr_this_run()
	get_window().hdr_output_requested = hdr and DisplayServer.has_feature(DisplayServer.FEATURE_HDR_OUTPUT) \
		and _hdr_arguments().is_empty()  # else not before the restart
	print_verbose("Display: %s, HDR %s" % [DisplayServer.get_name(), "asked for" if hdr else "off"])
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if render_scale < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = clampf(render_scale, 0.5, 1.0)
	var multisampled := high() and not ray_traced()  # rays start from single samples
	viewport.msaa_3d = Viewport.MSAA_2X if multisampled else Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if multisampled \
		else (Viewport.SCREEN_SPACE_AA_SMAA if high() else Viewport.SCREEN_SPACE_AA_FXAA)
	# Fences, wheels and leaves are thinner than a pixel: only pictures taken a
	# little apart and put together show them whole.
	viewport.use_taa = Photoreal.on("light") and ray_traced()
	if viewport.use_taa:
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.anisotropic_filtering_level = anisotropy()
	var shadow_size := 4096 if high() else 2048
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, high())
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if high() else RenderingServer.SHADOW_QUALITY_HARD)
	# The floodlights share this one; soft edges, as from a rack of big lamps.
	viewport.positional_shadow_atlas_size = 8192 if high() else 4096
	viewport.positional_shadow_atlas_quad_0 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4
	viewport.positional_shadow_atlas_quad_1 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4
	viewport.positional_shadow_atlas_quad_2 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4
	viewport.positional_shadow_atlas_quad_3 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4
	RenderingServer.positional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if high() else RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(clampf(master_volume, 0.0, 1.0)))
	AudioServer.set_bus_mute(bus, master_volume <= 0.001)
	_set_bus_level(&"Engines", engine_volume)
	_set_bus_level(&"Pack", pack_volume)
	_set_bus_level(&"Effects", effects_volume)
	_set_bus_level(&"Mechanical", effects_volume)
	_set_bus_level(&"Impacts", effects_volume)
	_set_bus_level(&"Crowd", crowd_volume)
	# Sixteen engines and a pile-up next to the camera add up: limit rather
	# than clip.
	var limited := false
	for i in AudioServer.get_bus_effect_count(bus):
		limited = limited or AudioServer.get_bus_effect(bus, i) is AudioEffectHardLimiter
	if not limited:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		limiter.release = 0.12
		AudioServer.add_bus_effect(bus, limiter)


## Engines, tyres, machinery, crashes and the crowd get a bus each. Engines and crowd
## duck for a moment under a crash, so a hit punches through a full pack.
## Built before any scene loads: players fall back to Master if a bus is
## missing.
static func _build_buses() -> void:
	for bus_name: StringName in [&"Impacts", &"Effects", &"Mechanical", &"Engines", &"Pack", &"Crowd"]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		# Not add_bus() or set_bus_send(): those change the list without stopping
		# the audio thread, which is mixing already and now and then reads a bus
		# that isn't there yet (#105). This one waits for it, and sends the new
		# bus to Master by itself.
		var index := AudioServer.bus_count
		AudioServer.bus_count = index + 1
		AudioServer.set_bus_name(index, bus_name)
		if bus_name == &"Pack":
			# Other cars lose their rasp, which is what piles up into a buzz,
			# and leave the lowest octave to the followed car.
			var soften := AudioEffectLowPassFilter.new()
			soften.cutoff_hz = 2200.0
			soften.db = AudioEffectFilter.FILTER_12DB
			AudioServer.add_bus_effect(index, soften)
			var thin := AudioEffectHighPassFilter.new()
			thin.cutoff_hz = 70.0
			AudioServer.add_bus_effect(index, thin)
		if bus_name == &"Impacts":
			# A bang comes back off the grandstand.
			var slap := AudioEffectDelay.new()
			slap.tap1_delay_ms = 140.0
			slap.tap1_level_db = -17.0
			slap.tap1_pan = 0.3
			slap.tap2_delay_ms = 260.0
			slap.tap2_level_db = -23.0
			slap.tap2_pan = -0.4
			AudioServer.add_bus_effect(index, slap)
		if bus_name in [&"Engines", &"Pack", &"Crowd"]:
			var duck := AudioEffectCompressor.new()
			duck.sidechain = &"Impacts"
			duck.threshold = -12.0
			duck.ratio = 2.0
			duck.attack_us = 2000.0
			duck.release_ms = 220.0
			AudioServer.add_bus_effect(index, duck)


static func _set_bus_level(bus_name: StringName, level: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_volume_db(index, linear_to_db(clampf(level, 0.0001, 1.0)) + BUS_TRIM[bus_name])
	AudioServer.set_bus_mute(index, level <= 0.001)


## Per-scene effects: called by a scene once its environment is final.
func apply_to_environment(env: Environment) -> void:
	if env == null:
		return
	var fine := high()
	# SSAO costs about a sixth of the Deck's GPU frame for little at 800p.
	env.ssao_enabled = env.ssao_enabled and quality != Quality.LOW and quality != Quality.DECK
	env.ssil_enabled = env.ssil_enabled and fine
	env.ssr_enabled = env.ssr_enabled and fine
	env.volumetric_fog_enabled = env.volumetric_fog_enabled and (fine or quality == Quality.MEDIUM)
	env.glow_enabled = env.glow_enabled and quality != Quality.LOW
	env.sdfgi_enabled = false
	if quality == Quality.MEDIUM:
		env.ssao_intensity = minf(env.ssao_intensity, 1.2)


## Hides costly per-scene lights beyond what the preset allows.
func light_budget() -> int:
	match quality:
		Quality.LOW:
			return 4
		Quality.DECK:
			return 6
	return 64


## Filtering of ground seen at a slant. The clay fills half the picture, and
## on the Deck the step from 2x to 4x cost over 2 ms a frame for no visible gain.
func anisotropy() -> Viewport.AnisotropicFiltering:
	return Viewport.ANISOTROPY_2X if quality == Quality.DECK or quality == Quality.LOW else Viewport.ANISOTROPY_4X


## Floodlights that cast shadows: each one redraws the cars in its beam.
func shadowed_lights() -> int:
	match quality:
		Quality.HIGH, Quality.ULTRA:
			return 64
		Quality.MEDIUM:
			return 4
	return 0


## Whether to offer beta versions. Until the player chooses, whoever runs a
## beta stays on them.
func wants_betas() -> bool:
	if update_channel.is_empty():
		return Updater.is_beta(str(ProjectSettings.get_setting("application/config/version", "")))
	return update_channel == "beta"


## Whether every car lights the road ahead of it, or only the one
## the camera follows.
func headlights() -> bool:
	return high() or quality == Quality.MEDIUM


func save() -> void:
	var config := ConfigFile.new()
	config.load(PATH)  # keep the player section Net writes
	config.set_value("graphics", "quality", quality)
	config.set_value("graphics", "fullscreen", fullscreen)
	config.set_value("graphics", "vsync", vsync)
	config.set_value("graphics", "render_scale", render_scale)
	config.set_value("graphics", "max_fps", max_fps)
	config.set_value("graphics", "ray_tracing", ray_tracing)
	config.set_value("graphics", "hdr", hdr)
	config.set_value("graphics", "motion_blur", motion_blur)
	config.set_value("graphics", "lens_effects", lens_effects)
	config.set_value("driving", "manual_gearbox", manual_gearbox)
	config.set_value("driving", "auto_rear_steer", auto_rear_steer)
	config.set_value("driving", "driving_help", driving_help)
	config.set_value("controls", "bindings", bindings)
	config.set_value("controls", "gyro_steering", gyro_steering)
	for value in CONTROL_RANGES:
		config.set_value("controls", value, get(value))
	config.set_value("updates", "channel", update_channel)
	config.set_value("mods", "off", mods_off)
	config.set_value("mods", "share", share_mods)
	config.set_value("mods", "tracks_folder", tracks_folder)
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("audio", "engine_volume", engine_volume)
	config.set_value("audio", "pack_volume", pack_volume)
	config.set_value("audio", "effects_volume", effects_volume)
	config.set_value("audio", "crowd_volume", crowd_volume)
	config.save(PATH)


## The render scale from a settings file. The Deck preset was 77% up to 0.5.1:
## whoever still has exactly that gets the preset's sharper picture.
static func saved_scale(preset: Quality, saved: float) -> float:
	if preset == Quality.DECK and is_equal_approx(saved, 0.77):
		return 0.85
	return clampf(saved, 0.5, 1.0)


func _load() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) != OK or not config.has_section("graphics"):
		set_quality(first_quality(OS.get_name(), is_steam_deck()))
		fullscreen = is_steam_deck()
		return
	var q = config.get_value("graphics", "quality", Quality.HIGH)
	quality = clampi(q, 0, Quality.size() - 1) if typeof(q) == TYPE_INT else Quality.HIGH
	fullscreen = bool(config.get_value("graphics", "fullscreen", false))
	vsync = bool(config.get_value("graphics", "vsync", true))
	render_scale = saved_scale(quality, float(config.get_value("graphics", "render_scale", 1.0)))
	max_fps = clampi(int(config.get_value("graphics", "max_fps", 0)), 0, 360)
	ray_tracing = bool(config.get_value("graphics", "ray_tracing", false))
	hdr = bool(config.get_value("graphics", "hdr", false))
	motion_blur = bool(config.get_value("graphics", "motion_blur", true))
	lens_effects = bool(config.get_value("graphics", "lens_effects", true))
	manual_gearbox = bool(config.get_value("driving", "manual_gearbox", false))
	auto_rear_steer = bool(config.get_value("driving", "auto_rear_steer", true))
	driving_help = bool(config.get_value("driving", "driving_help", true))
	var off = config.get_value("mods", "off", [])
	mods_off = off if typeof(off) == TYPE_ARRAY else []
	share_mods = bool(config.get_value("mods", "share", true))
	var mine := str(config.get_value("mods", "tracks_folder", ""))
	tracks_folder = mine if mine == "" or mine == Mods.tidy_id(mine) else ""
	gyro_steering = bool(config.get_value("controls", "gyro_steering", false))
	var chosen = config.get_value("controls", "bindings", {})
	bindings = chosen if typeof(chosen) == TYPE_DICTIONARY else {}
	for value in CONTROL_RANGES:
		var saved = config.get_value("controls", value, get(value))
		if typeof(saved) in [TYPE_INT, TYPE_FLOAT] and is_finite(saved):
			set(value, clampf(saved, CONTROL_RANGES[value][0], CONTROL_RANGES[value][1]))
	var channel = config.get_value("updates", "channel", "")
	update_channel = channel if channel in ["stable", "beta"] else ""
	master_volume = clampf(float(config.get_value("audio", "master_volume", 0.8)), 0.0, 1.0)
	engine_volume = clampf(float(config.get_value("audio", "engine_volume", 1.0)), 0.0, 1.0)
	pack_volume = clampf(float(config.get_value("audio", "pack_volume", 1.0)), 0.0, 1.0)
	effects_volume = clampf(float(config.get_value("audio", "effects_volume", 1.0)), 0.0, 1.0)
	crowd_volume = clampf(float(config.get_value("audio", "crowd_volume", 1.0)), 0.0, 1.0)
