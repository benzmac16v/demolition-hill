# SPDX-License-Identifier: GPL-3.0-or-later
# Keys on the screen, for typing a name or a lobby code with a gamepad.
class_name PadKeyboard
extends CanvasLayer

signal closed

const ROWS := ["1234567890", "QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM.:'"]

var _edit: LineEdit
var _shown: Label
var _small := false
var _keys: Array[Button] = []


func _init(edit: LineEdit) -> void:
	_edit = edit
	layer = 20


func _ready() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.theme = FairTheme.get_theme()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	_shown = Label.new()
	_shown.theme_type_variation = &"Heading"
	_shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_shown)
	for row: String in ROWS:
		var line := HBoxContainer.new()
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_child(line)
		for letter in row:
			var key := _key(line, letter, func(): pass)
			key.custom_minimum_size = Vector2(64, 56)
			key.pressed.connect(func(): _type(key.text))
			_keys.append(key)
	var last := HBoxContainer.new()
	last.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(last)
	_key(last, "abc / ABC", _swap_case)
	_key(last, "Space (Y)", _type.bind(" "))
	_key(last, "Delete (X)", _delete)
	_key(last, "Paste", func(): _type(DisplayServer.clipboard_get()))
	_key(last, "Enter", _enter)
	_key(last, "Close (B)", _close)
	_refresh()
	_keys[10].grab_focus()


func _key(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## Shortcuts. True if it was one.
func press(button: JoyButton) -> bool:
	match button:
		JOY_BUTTON_B:
			_close()
		JOY_BUTTON_X:
			_delete()
		JOY_BUTTON_Y:
			_type(" ")
		JOY_BUTTON_START:
			_enter()
		JOY_BUTTON_A:
			return false
	return true


func _type(text: String) -> void:
	var longer := _edit.text + text.replace("\n", " ")
	_put(longer.left(_edit.max_length) if _edit.max_length > 0 else longer)


func _delete() -> void:
	_put(_edit.text.left(-1))


func _put(text: String) -> void:
	_edit.text = text
	_edit.text_changed.emit(text)
	_refresh()


func _swap_case() -> void:
	_small = not _small
	for key in _keys:
		key.text = key.text.to_lower() if _small else key.text.to_upper()


func _refresh() -> void:
	_shown.text = _edit.text + "_"


func _enter() -> void:
	_close()
	_edit.text_submitted.emit(_edit.text)


func _close() -> void:
	queue_free()
	closed.emit()
