# SPDX-License-Identifier: GPL-3.0-or-later
# The track editor: the map, and beside it the track's name and measures, what
# is wrong with it, and buttons to save it and to drive it. All of it works
# with a gamepad: Menu (Start) goes between the map and the page.
class_name TrackEditor
extends Control

const MENU := preload("res://scenes/menu/main_menu.gd")
const PAGE_WIDTH := 430.0
## The full check waits until nothing has moved for this long.
const CHECK_AFTER := 0.12

var draft: TrackDraft
var map := TrackMap.new()

var _pad := MenuPad.new()
var _name_edit: LineEdit
var _width: SpinBox
var _banked: SpinBox
var _facts: Label
var _trouble: Label
var _tool: Label
var _help: Label
var _note: Label
var _drive: Button
var _save: Button
var _open_list: OptionButton
var _delete: Button
## The file it was opened from or last saved to, if that's one of the player's.
var _file := ""
var _saved_text := ""
var _check_in := 0.0
var _filling := false


func _ready() -> void:
	theme = FairTheme.get_theme()
	Mods.refresh(Settings.mods_off)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()
	_restore()
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = MENU.MENU_FPS
		get_window().size_changed.connect(_fit_window)
		_fit_window()
	map.fit.call_deferred()


func _exit_tree() -> void:
	_keep()
	if DisplayServer.get_name() != "headless":
		get_window().content_scale_factor = 1.0
		Engine.max_fps = Settings.max_fps


func _fit_window() -> void:
	var window := Vector2(get_window().size)
	get_window().content_scale_factor = clampf(minf(window.x / MENU.DESIGN.x, window.y / MENU.DESIGN.y), 0.5, 4.0)


func _build() -> void:
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 0)
	row.add_child(left)
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(map)
	map.edited.connect(_on_edited)
	map.said.connect(func(text): _note.text = text)
	var strip := PanelContainer.new()
	left.add_child(strip)
	_help = Label.new()
	_help.theme_type_variation = &"Small"
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	strip.add_child(_help)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PAGE_WIDTH, 0)
	row.add_child(panel)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	panel.add_child(page)
	var heading := Label.new()
	heading.text = "Track editor"
	heading.theme_type_variation = &"Heading"
	page.add_child(heading)
	_tool = ModsPage._line(page, "", &"Strong")
	_name_edit = MENU._labeled(page, "Name", LineEdit.new(), 90.0)
	_name_edit.max_length = CarCatalog.MAX_NAME
	_name_edit.text_changed.connect(func(text): _set_value("name", text))
	_width = MENU._labeled(page, "Width", MENU._spin(int(TrackCatalog.WIDTH[0]), int(TrackCatalog.WIDTH[1]), 16), 90.0)
	_width.suffix = "m"
	_width.value_changed.connect(func(value): _set_value("width", value))
	_banked = MENU._labeled(page, "Banking", MENU._spin(int(TrackCatalog.BANKING[0]), int(TrackCatalog.BANKING[1]), 4), 90.0)
	_banked.suffix = "degrees"
	_banked.value_changed.connect(func(value): _set_value("banking", value))
	_facts = ModsPage._line(page, "", &"Strong")
	_trouble = ModsPage._line(page, "", &"Small")
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(gap)
	_note = ModsPage._line(page, "", &"Small")
	_drive = MENU._button(page, "Test drive", drive)
	_drive.theme_type_variation = &"Go"
	_save = MENU._button(page, "Save", save)
	_open_list = MENU._labeled(page, "Open", OptionButton.new(), 90.0)
	var buttons := HBoxContainer.new()
	page.add_child(buttons)
	for item: Array in [["Open it", _open_chosen], ["New", _start_new], ["Delete", _remove]]:
		var button := MENU._button(buttons, item[0], item[1])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if item[0] == "Delete":
			_delete = button
			button.focus_exited.connect(func(): button.text = "Delete")
	MENU._button(page, "Back to the menu", leave)
	_pad.fallback = func() -> Control: return _drive
	add_child(_pad)
	_list_tracks()
	_use_page(false)


# --- The draft ------------------------------------------------------------------------

## Whatever was on the table last time, saved or not.
func _restore() -> void:
	var last = JSON.parse_string(FileAccess.get_file_as_string(MyTracks.draft_path)) if FileAccess.file_exists(MyTracks.draft_path) else null
	if typeof(last) == TYPE_DICTIONARY and typeof(last.get("track")) == TYPE_STRING:
		var kept := TrackDraft.parse(last.track)
		if kept != null:
			var file := str(last.get("file", ""))
			_take(kept, file if MyTracks.folder() != "" and FileAccess.file_exists(MyTracks.folder().path_join("tracks").path_join(file)) and file.is_valid_filename() else "")
			_saved_text = str(last.get("saved", ""))
			_refresh()
			return
	_take(TrackDraft.fresh(MyTracks.new_name()), "")


func _keep() -> void:
	if draft == null:
		return
	map.cancel()
	var file := FileAccess.open(MyTracks.draft_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"track": draft.text(), "file": _file, "saved": _saved_text}))


func _take(new_draft: TrackDraft, file: String) -> void:
	draft = new_draft
	_file = file
	_saved_text = draft.text() if file != "" else ""
	map.checked = draft.check()
	map.show_draft(draft)
	_refresh()


func is_saved() -> bool:
	return draft.text() == _saved_text


func _set_value(key: String, value) -> void:
	if _filling:
		return
	draft.remember(key)
	draft.track[key] = value
	map.refresh()
	_on_edited(true)


func _on_edited(done: bool) -> void:
	_check_in = CHECK_AFTER
	if done:
		_refresh()


func _process(delta: float) -> void:
	if _check_in > 0.0:
		_check_in -= delta
		if _check_in <= 0.0:
			check()
	# Lines may only break between items, which are three spaces apart.
	_help.text = "   ".join(Array(_help_text().split("   ")).map(func(item): return item.replace(" ", "\u00a0")))


func check() -> void:
	_check_in = 0.0
	map.checked = draft.check()
	map.queue_redraw()
	_refresh()


func _refresh() -> void:
	_filling = true
	if _name_edit.text != str(draft.track.name):
		_name_edit.text = str(draft.track.name)
	_width.value = draft.track.width
	_banked.value = draft.track.get("banking", 4.0)
	_filling = false
	_tool.text = "Adding: %s" % TrackMap.TOOL_NAMES[map.tool]
	_facts.text = "Lap %d m, %d corners" % [roundi(draft.lap_length()), draft.track.corners.size()]
	var problems: PackedStringArray = map.checked.problems
	var dips: bool = problems.is_empty() and not map.checked.recipe.sags.is_empty()
	_trouble.text = "Ready to race." if problems.is_empty() else "\n".join(Array(problems.slice(0, 4)).map(func(p): return p.left(1).to_upper() + p.substr(1)))
	if dips:
		_trouble.text += " But " + TrackCatalog.sag_warning(map.checked.recipe) + "."
	_trouble.add_theme_color_override("font_color", FairTheme.GREEN if problems.is_empty() and not dips else FairTheme.MUSTARD)
	_drive.disabled = not problems.is_empty()
	_save.text = "Saved" if is_saved() else "Save"
	_delete.disabled = _file == ""


# --- Saving and opening -----------------------------------------------------------------

func save() -> bool:
	map.cancel()
	check()
	if not map.checked.problems.is_empty():
		_note.text = "It can't be raced yet, so it isn't saved as a track. The editor keeps it for next time."
		return false
	var title: String = draft.track.name
	var file := MyTracks.file_of(title)
	if file != _file and MyTracks.exists(title):
		_note.text = "You already have a track called that. Give this one another name."
		return false
	var id := MyTracks.save(title, draft.text())
	if id == "":
		_note.text = "Couldn't write to the mods folder."
		return false
	_file = file
	_saved_text = draft.text()
	Game.layout = maxi(TrackCatalog.find(id), 0)
	_note.text = "Saved. It's in the list of tracks now, and friends can race it in your lobby."
	_list_tracks()
	_refresh()
	return true


## Every track that has a file: the player's own first.
func _list_tracks() -> void:
	_open_list.clear()
	var numbers := TrackCatalog.choices().filter(func(n): return not TrackCatalog.is_ours(n))
	numbers.sort_custom(func(a, b): return int(MyTracks.is_mine(TrackCatalog.id_of(a))) > int(MyTracks.is_mine(TrackCatalog.id_of(b))))
	for number: int in numbers:
		_open_list.add_item(TrackCatalog.name_of(number) + ("" if MyTracks.is_mine(TrackCatalog.id_of(number)) else " (a copy)"), number)
	if numbers.is_empty():
		_open_list.add_item("Nothing saved yet", 0)
	_open_list.disabled = numbers.is_empty()


func _open_chosen() -> void:
	if _open_list.disabled or not _may_replace():
		return
	open(_open_list.get_selected_id())


func open(number: int) -> void:
	var recipe := TrackCatalog.recipe(number)
	var opened := TrackDraft.parse(recipe.get("text", ""))
	if opened == null:
		return
	var id := str(recipe.id)
	_take(opened, id.get_slice("/", 1) + ".json" if MyTracks.is_mine(id) else "")
	_note.text = "Opened %s." % draft.track.name


func _start_new() -> void:
	if _may_replace():
		_take(TrackDraft.fresh(MyTracks.new_name()), "")
		_note.text = "A new track."


## Asks once before something unsaved is lost.
var _warned := ""

func _may_replace() -> bool:
	if is_saved() or _warned == draft.text():
		return true
	_warned = draft.text()
	_note.text = "This one has changes that aren't saved. Press again to drop them."
	return false


func _remove() -> void:
	if _file == "" or MyTracks.folder() == "":
		return
	if _delete.text == "Delete":
		_delete.text = "Sure?"
		return
	var path := MyTracks.folder().path_join("tracks").path_join(_file)
	var error := Mods.remove({"path": path})
	if error != OK:
		_note.text = "Couldn't delete it: %s." % error_string(error)
		return
	Mods.refresh(Settings.mods_off)
	if not TrackCatalog.is_ours(Game.layout) and not TrackCatalog.recipe(Game.layout).listed:
		Game.layout = 0
	_list_tracks()
	var title: String = draft.track.name
	_take(TrackDraft.fresh(MyTracks.new_name()), "")
	_note.text = "%s is in the trash." % title


## A lap or two with a few bots; leaving the round comes back here.
func drive() -> void:
	map.cancel()
	check()
	if not map.checked.problems.is_empty():
		_note.text = "It can't be raced yet."
		return
	var number := TrackCatalog.admit("test/%s" % Mods.tidy_id(draft.track.name), draft.text())
	if number < 0:
		_note.text = "It can't be raced yet."
		return
	_keep()
	Game.test_drive(number)


func leave() -> void:
	Game.open_page = "home"
	get_tree().change_scene_to_file(Game.MENU_SCENE)


# --- Gamepad, keys and help -----------------------------------------------------------------

## The gamepad and keys work either the page or the map.
func _use_page(yes: bool) -> void:
	map.active = not yes
	_pad.process_mode = Node.PROCESS_MODE_INHERIT if yes else Node.PROCESS_MODE_DISABLED
	if yes:
		_drive.grab_focus()
		if _drive.disabled:
			_name_edit.grab_focus()
	elif get_viewport().gui_get_focus_owner() != null:
		get_viewport().gui_release_focus()


func _input(event: InputEvent) -> void:
	# A click on the page gives it the keys; the map takes them back itself.
	if event is InputEventMouseButton and event.pressed:
		var on_map := map.get_global_rect().has_point(event.position)
		if on_map != map.active:
			map.active = on_map
			_pad.process_mode = Node.PROCESS_MODE_DISABLED if on_map else Node.PROCESS_MODE_INHERIT
			if on_map:
				get_viewport().gui_release_focus()
		return
	if not event.is_pressed() or event.is_echo() or _pad._keyboard != null:
		return
	var used := true
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_START or event is InputEventKey and event.keycode == KEY_F1:
		_use_page(map.active)
	elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_X and map.active or event is InputEventKey and event.keycode == KEY_F5:
		drive()
	elif event is InputEventKey and event.keycode == KEY_S and event.is_command_or_control_pressed():
		save()
	elif event.is_action_pressed("ui_cancel"):
		if _pad._in_popup():
			return
		if not map.active:
			_use_page(false)
		elif not map.cancel():
			_use_page(true)
	else:
		used = false
	if used:
		get_viewport().set_input_as_handled()


func _help_text() -> String:
	var holding := not map.held.is_empty()
	if not InputSetup.using_pad:
		if not map.active:
			return "Click the map to draw, or press Esc"
		return "Drag to move   Click an empty spot to add   Right-click to remove   Q / E radius or turn   Tab what to add   Wheel zoom   Arrows pan   %s+Z undo   F5 test drive" % ("Cmd" if OS.get_name() == "macOS" else "Ctrl")
	var b := func(button: JoyButton) -> String:
		var names: Array = InputSetup.PAD_BUTTONS[button]
		return names[-1] if InputSetup._playstation else names[0]
	if not map.active:
		return "%s  back to the map" % b.call(JOY_BUTTON_START)
	return "   ".join(["%s  %s" % [b.call(JOY_BUTTON_A), "put down" if holding else "pick up / add"], "%s  %s" % [b.call(JOY_BUTTON_B), "cancel" if holding else "page"], "%s  remove" % b.call(JOY_BUTTON_Y),
		"D-pad left / right  radius or turn", "%s / %s  what to add" % [b.call(JOY_BUTTON_LEFT_SHOULDER), b.call(JOY_BUTTON_RIGHT_SHOULDER)], "D-pad down / up  undo / redo", "Triggers  zoom", "Right stick  pan",
		"%s  test drive" % b.call(JOY_BUTTON_X), "%s  name and save" % b.call(JOY_BUTTON_START)])
