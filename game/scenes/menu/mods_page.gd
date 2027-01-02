# SPDX-License-Identifier: GPL-3.0-or-later
# The mods page of the menu: what's in the mods folder, switched on or off,
# and what's wrong with the ones that don't work.
class_name ModsPage
extends VBoxContainer

const MENU := preload("res://scenes/menu/main_menu.gd")

## What there is to pick from is different now.
signal changed
## The player wants to see the community's.
signal more_wanted

var first_control: Control
var _list: VBoxContainer
var _hint: Label
var _example: Button


func _init() -> void:
	add_theme_constant_override("separation", 10)
	_hint = _line(self, "", &"Small")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	var buttons := HBoxContainer.new()
	add_child(buttons)
	first_control = MENU._button(buttons, "Look again", reload)
	MENU._button(buttons, "Open the folder", Mods.open_folder)
	MENU._button(buttons, "Find more", func(): more_wanted.emit())
	_example = MENU._button(buttons, "Add examples", func():
		var error := Mods.add_example()
		reload()
		if error != OK:
			_hint.text = "Couldn't write the example: %s." % error_string(error)
		first_control.grab_focus())
	var share := CheckBox.new()
	share.text = "Friends in my lobby can get my mods"
	share.button_pressed = Settings.share_mods
	share.toggled.connect(func(on):
		Settings.share_mods = on
		if DisplayServer.get_name() != "headless":
			Settings.save())
	add_child(share)


func reload() -> void:
	Mods.refresh(Settings.mods_off)
	show_mods()
	changed.emit()


func show_mods() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_hint.text = "Put a mod's folder, .zip or .json in the mods folder. Its cars, tracks, accessories, paint jobs and horns join ours, online too. Friends don't need the mod." \
		if not Mods.found.is_empty() else "No mods yet. Add the examples to try some, then copy one and change it: they're all text files."
	_example.visible = not Mods.found.any(func(mod): return mod.id == "example")
	for mod in Mods.found:
		var box := CheckBox.new()
		box.text = mod.name + (" %s" % mod.version if mod.version != "" else "") + (", by %s" % mod.author if mod.author != "" else "")
		box.button_pressed = mod.on
		box.toggled.connect(_switch.bind(mod))
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.clip_text = true
		var row := HBoxContainer.new()
		_list.add_child(row)
		row.add_child(box)
		var out := Button.new()
		out.text = "Remove"
		row.add_child(out)
		out.pressed.connect(_remove.bind(mod, out))
		out.focus_exited.connect(func(): out.text = "Remove")
		if mod.about != "":
			_line(_list, mod.about, &"Small")
		if not mod.cars.is_empty():
			_line(_list, "Cars: %s" % ", ".join(mod.cars.map(CarBodyBuilder.style_name)), &"Small")
		if not mod.tracks.is_empty():
			_line(_list, "Tracks: %s" % ", ".join(mod.tracks.map(TrackCatalog.name_of)), &"Small")
		if not mod.accessories.is_empty():
			_line(_list, "Accessories: %s" % ", ".join(mod.accessories.map(func(n): return AccessoryCatalog.recipe(n).name)), &"Small")
		if not mod.paint.is_empty():
			_line(_list, "Paint jobs: %s" % ", ".join(mod.paint.map(PaintCatalog.name_of)), &"Small")
		if not mod.horns.is_empty():
			_line(_list, "Horns: %s" % ", ".join(mod.horns.map(HornCatalog.name_of)), &"Small")
		for problem in mod.problems.slice(0, 8):
			_line(_list, problem, &"Small").add_theme_color_override("font_color", FairTheme.MUSTARD)


## Asks once more on the button itself.
func _remove(mod: Dictionary, button: Button) -> void:
	if button.text == "Remove":
		button.text = "Sure?"
		return
	var error := Mods.remove(mod)
	reload()
	_hint.text = "%s is in the trash." % mod.name if error == OK else "Couldn't remove %s: %s." % [mod.name, error_string(error)]
	first_control.grab_focus()


func _switch(on: bool, mod: Dictionary) -> void:
	Settings.mods_off.erase(mod.id)
	if not on:
		Settings.mods_off.append(mod.id)
	if DisplayServer.get_name() != "headless":
		Settings.save()
	Mods.refresh(Settings.mods_off)
	changed.emit()


static func _line(parent: Node, text: String, kind: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = kind
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label
