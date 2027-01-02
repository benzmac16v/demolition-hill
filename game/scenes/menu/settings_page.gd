# SPDX-License-Identifier: GPL-3.0-or-later
# The settings page of the menu. Changes take effect, and are saved, at once.
class_name SettingsPage
extends VBoxContainer

## Something the player should be told.
signal note(text: String)
signal controls_wanted

const HDR_AND_STEAM := "HDR stays off when the game is started from Steam on Linux: with it on, Steam can't stream the game to a Steam Deck or another screen, and the controller goes wrong. Start the game without Steam and HDR works. If you don't stream, you can have both: add  -- %s  to the game's launch options in Steam."

var controls: Button


func _init() -> void:
	controls = Button.new()
	controls.text = "Controls, camera and transmission"
	controls.pressed.connect(func(): controls_wanted.emit())
	add_child(controls)
	var quality := OptionButton.new()
	for quality_name in Settings.QUALITY_NAMES:
		quality.add_item(quality_name)
	quality.select(Settings.quality)
	_row("Quality", quality)
	var scale := HSlider.new()
	scale.min_value = 0.5
	scale.max_value = 1.0
	scale.step = 0.05
	scale.value = Settings.render_scale
	_row("Render scale", scale)
	var rays := CheckBox.new()
	rays.text = "Ray tracing"
	rays.button_pressed = Settings.ray_tracing
	rays.disabled = not Settings.high() or not RayLighting.is_supported()
	rays.tooltip_text = rays_hint(RayLighting.is_supported(), RenderingServer.get_current_rendering_driver_name())
	rays.toggled.connect(func(on):
		Settings.ray_tracing = on
		_apply())
	var blur := CheckBox.new()
	blur.text = "Motion blur"
	blur.button_pressed = Settings.motion_blur
	blur.disabled = not _can_blur(Settings.quality)
	blur.tooltip_text = "Streaks at speed. Needs Medium quality or better."
	blur.toggled.connect(func(on):
		Settings.motion_blur = on
		_apply())
	var lens := CheckBox.new()
	lens.text = "Lens effects"
	lens.button_pressed = Settings.lens_effects
	lens.tooltip_text = "Slightly darker corners, a little film grain, and dirt round bright lamps."
	lens.toggled.connect(func(on):
		Settings.lens_effects = on
		_apply())
	quality.item_selected.connect(func(index):
		Settings.set_quality(index)
		rays.disabled = not Settings.high() or not RayLighting.is_supported()
		blur.disabled = not _can_blur(index)
		scale.set_value_no_signal(Settings.render_scale)
		_apply()
		if Settings.high() != Photoreal.by_default:
			note.emit("The photorealistic cars, track and fairground come with High and Ultra. %s the next time you open the game." \
				% ("They appear" if Settings.high() else "They go away"))
		elif Settings.ultra() != Photoreal.ultra_by_default:
			note.emit("%s the next time you open the game." % ("Ultra's finer light and detail appear" if Settings.ultra() \
				else "Ultra's finer light and detail go away")))
	scale.value_changed.connect(func(value):
		Settings.render_scale = value
		_apply())
	for entry in [["Volume", &"master_volume"], ["Your engine", &"engine_volume"], ["Other engines", &"pack_volume"],
			["Crashes, tyres and horns", &"effects_volume"], ["Crowd", &"crowd_volume"]]:
		var volume := HSlider.new()
		volume.max_value = 1.0
		volume.step = 0.05
		volume.value = Settings.get(entry[1])
		volume.value_changed.connect(func(value):
			Settings.set(entry[1], value)
			_apply())
		_row(entry[0], volume)
	var toggles := HBoxContainer.new()
	var fullscreen := CheckBox.new()
	fullscreen.text = "Fullscreen"
	fullscreen.button_pressed = Settings.fullscreen
	fullscreen.toggled.connect(func(on):
		Settings.fullscreen = on
		_apply())
	toggles.add_child(fullscreen)
	var vsync := CheckBox.new()
	vsync.text = "VSync"
	vsync.button_pressed = Settings.vsync
	vsync.toggled.connect(func(on):
		Settings.vsync = on
		_apply())
	toggles.add_child(vsync)
	toggles.add_child(rays)
	var hdr := CheckBox.new()
	hdr.text = "HDR"
	hdr.button_pressed = Settings.hdr
	var offer := Settings.hdr_offer()
	hdr.disabled = offer == Settings.HdrOffer.NO and not Settings.hdr  # always possible to turn off
	hdr.tooltip_text = "Brighter lights on an HDR monitor." if offer != Settings.HdrOffer.NO \
		else "Needs an HDR monitor, with HDR switched on in the system's display settings."
	hdr.toggled.connect(func(on):
		Settings.hdr = on
		_apply()
		if on and offer == Settings.HdrOffer.AFTER_RESTART:
			var trade := " Ray tracing is off while HDR is on." if OS.get_name() == "Windows" else ""
			note.emit("HDR starts the next time you open the game. The monitor's HDR has to be on in the system's display settings." + trade))
	toggles.add_child(hdr)
	add_child(toggles)
	if offer == Settings.HdrOffer.NOT_FROM_STEAM:
		add_child(_hdr_note(Settings.hdr))
		hdr.toggled.connect(func(on): get_node("HdrNote").visible = on)
	var camera := HBoxContainer.new()
	camera.add_child(blur)
	camera.add_child(lens)
	add_child(camera)


## What ray tracing is, or why it can't be had with this graphics driver.
static func rays_hint(supported: bool, graphics_driver: String) -> String:
	if supported:
		return "Real reflections and bounced light. Needs High or Ultra quality."
	match graphics_driver:
		"d3d12":
			return "Not together with HDR on Windows. Switch HDR off and open the game again."
		"metal":
			return "The game can't do this on a Mac."
	return "Your graphics card or its driver can't do this."


## Adds the choice between stable and beta versions, once they're known.
func offer_channels(updater: Updater) -> void:
	var channel := OptionButton.new()
	channel.name = "Channel"
	channel.add_item("Stable: %s" % updater.stable.get("version", "none"))
	channel.add_item("Beta: %s" % updater.beta.get("version", "none right now"))
	channel.select(1 if Settings.wants_betas() else 0)
	channel.tooltip_text = "Betas are newer but less tested. Everyone in a game needs the same version."
	channel.item_selected.connect(func(index):
		Settings.update_channel = "beta" if index == 1 else "stable"
		Settings.save()
		updater.choose(index == 1))
	_row("Version", channel)


## Under the switch and not in its tooltip, which a gamepad never shows.
static func _hdr_note(shown: bool) -> Label:
	var words := Label.new()
	words.name = "HdrNote"
	words.theme_type_variation = &"Small"
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.text = HDR_AND_STEAM % Settings.HDR_IN_STEAM
	words.visible = shown
	return words


static func _can_blur(quality: int) -> bool:
	return quality in [Settings.Quality.HIGH, Settings.Quality.ULTRA, Settings.Quality.MEDIUM]


func _row(text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	add_child(row)


func _apply() -> void:
	Settings.apply()
	Settings.save()
