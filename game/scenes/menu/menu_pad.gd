# SPDX-License-Identifier: GPL-3.0-or-later
# The menu from a gamepad. The d-pad or left stick (sideways the right one,
# if tilting works the left) moves, and keeps moving
# while held; left and right change a list, number or slider without opening
# it; A types into a text box with keys on the screen; the shoulder buttons
# switch tabs. Arrow keys change lists and numbers the same way.
class_name MenuPad
extends Node

## A shoulder button: -1 left, 1 right.
signal tab_turned(step: int)

const FIRST_REPEAT := 0.38
const NEXT_REPEAT := 0.085
## The stick counts from here, and stops counting below the second.
const PUSHED := 0.55
const RELEASED := 0.35
const DPAD := {JOY_BUTTON_DPAD_LEFT: Vector2i.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2i.RIGHT, JOY_BUTTON_DPAD_UP: Vector2i.UP, JOY_BUTTON_DPAD_DOWN: Vector2i.DOWN}
const SIDES := {Vector2i.LEFT: SIDE_LEFT, Vector2i.RIGHT: SIDE_RIGHT, Vector2i.UP: SIDE_TOP, Vector2i.DOWN: SIDE_BOTTOM}
const ACTIONS := {Vector2i.LEFT: &"ui_left", Vector2i.RIGHT: &"ui_right", Vector2i.UP: &"ui_up", Vector2i.DOWN: &"ui_down"}
## A color picker is no fun with a stick: left and right go through these.
const PAINTS := [Color(0.6, 0.1, 0.07), Color(0.75, 0.25, 0.04), Color(0.8, 0.5, 0.05), Color(0.75, 0.68, 0.2), Color(0.25, 0.4, 0.1),
	Color(0.05, 0.25, 0.12), Color(0.06, 0.4, 0.4), Color(0.2, 0.45, 0.65), Color(0.05, 0.12, 0.4), Color(0.25, 0.1, 0.4), Color(0.65, 0.2, 0.4),
	Color(0.35, 0.2, 0.1), Color(0.65, 0.55, 0.4), Color(0.85, 0.83, 0.78), Color(0.45, 0.46, 0.48), Color(0.03, 0.03, 0.035)]

## Where the focus goes when nothing has it.
var fallback := func() -> Control: return null
var _held := Vector2i.ZERO
var _wait := 0.0
var _repeats := 0
var _keyboard: PadKeyboard


func _input(event: InputEvent) -> void:
	if ControlsPage.listening or _in_popup():
		return
	var used := false
	if event is InputEventJoypadMotion:
		used = event.axis <= JOY_AXIS_RIGHT_Y  # see _process
	elif event is InputEventJoypadButton:
		used = DPAD.has(event.button_index) or (event.pressed and _press(event.button_index))
	elif event is InputEventKey and event.pressed and _keyboard == null:
		for side in [Vector2i.LEFT, Vector2i.RIGHT]:
			used = used or (event.is_action(ACTIONS[side], true) and not _is_typing() and _change(side.x))
	if used:
		get_viewport().set_input_as_handled()


## True if it's dealt with.
func _press(button: JoyButton) -> bool:
	if _keyboard != null:
		return _keyboard.press(button)
	var focused := get_viewport().gui_get_focus_owner()
	match button:
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			tab_turned.emit(-1 if button == JOY_BUTTON_LEFT_SHOULDER else 1)
			return true
		JOY_BUTTON_A:
			if focused is ColorPickerButton:
				return _change(1)
			if focused is LineEdit:
				if not focused.get_parent() is SpinBox:
					_type_into(focused)
				return true
			if focused == null:
				_find_focus()
				return true
	return false


func _is_typing() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return focused is LineEdit and focused.is_editing()


func _type_into(edit: LineEdit) -> void:
	_keyboard = PadKeyboard.new(edit)
	_keyboard.closed.connect(func():
		_keyboard = null
		if edit.is_visible_in_tree():
			edit.grab_focus())
	get_parent().add_child(_keyboard)


func _process(delta: float) -> void:
	var way := _pushed() if not ControlsPage.listening else Vector2i.ZERO
	if way != _held:
		_held = way
		_wait = FIRST_REPEAT
		_repeats = 0
		# Lists that have popped open see the first press themselves.
		if way != Vector2i.ZERO and not _in_popup():
			step(way)
		return
	if _held == Vector2i.ZERO:
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = NEXT_REPEAT
		_repeats += 1
		if _in_popup():
			for pressed in [true, false]:
				var again := InputEventAction.new()
				again.action = ACTIONS[_held]
				again.pressed = pressed
				Input.parse_input_event(again)
		else:
			step(_held)


## Which way the d-pad or the stick of any gamepad is held.
func _pushed() -> Vector2i:
	var pads := Input.get_connected_joypads()
	var axes := InputSetup.menu_axes()
	if pads.is_empty():
		pads = [0]
	for pad in pads:
		for button in DPAD:
			if Input.is_joy_button_pressed(pad, button):
				return DPAD[button]
		var stick := Vector2(Input.get_joy_axis(pad, axes[0]), Input.get_joy_axis(pad, axes[1]))
		var along := maxf(absf(stick.x), absf(stick.y))
		if along > (PUSHED if _held == Vector2i.ZERO else RELEASED):
			if absf(stick.x) > absf(stick.y):
				return Vector2i(int(signf(stick.x)), 0)
			return Vector2i(0, int(signf(stick.y)))
	return Vector2i.ZERO


func _in_popup() -> bool:
	return get_viewport().get_embedded_subwindows().any(func(window): return window.visible)


func _find_focus() -> void:
	var to: Control = fallback.call()
	if to != null and to.is_visible_in_tree():
		to.grab_focus()


## One step: changes what's selected if it can be changed that way, or else
## moves on to the next thing.
func step(way: Vector2i) -> void:
	var from := get_viewport().gui_get_focus_owner()
	if from == null or not from.is_visible_in_tree():
		_find_focus()
		return
	if way.x != 0 and _keyboard == null and _change(way.x):
		return
	if way.y != 0 and from is ItemList and _move_in(from, way.y):
		return
	var to := from.find_valid_focus_neighbor(SIDES[way])
	while to != null and _useless(to):
		to = _beside(to) if way.y != 0 and _beside(to) != null else to.find_valid_focus_neighbor(SIDES[way])
	# Off the end: round to the other one, but not while held.
	if to == null and way.y != 0 and _repeats == 0:
		to = from
		for i in 200:
			to = to.find_next_valid_focus() if way.y > 0 else to.find_prev_valid_focus()
			if to == null or not _useless(to):
				break
	if to != null and not _useless(to):
		to.grab_focus()


## Something to select in the same row as one that's greyed out.
func _beside(control: Control) -> Control:
	for other in control.get_parent().get_children():
		if control.get_parent() is HBoxContainer and other is Control and other.focus_mode == Control.FOCUS_ALL and other.is_visible_in_tree() and not _useless(other):
			return other
	return null


func _useless(control: Control) -> bool:
	return (control is BaseButton and control.disabled) or (_keyboard != null and not _keyboard.is_ancestor_of(control)) or control is ScrollContainer


func _move_in(list: ItemList, by: int) -> bool:
	var at := list.get_selected_items()[0] + by if list.is_anything_selected() else 0
	if at < 0 or at >= list.item_count:
		return false
	list.select(at)
	list.ensure_current_is_visible()
	list.item_clicked.emit(at, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	return true


## Turns the selected list, number, slider or paint one up or down.
func _change(by: int) -> bool:
	var control := get_viewport().gui_get_focus_owner()
	if control is LineEdit and control.get_parent() is SpinBox:
		control = control.get_parent()
	if control is OptionButton:
		if control.disabled:
			return false
		var at: int = control.selected
		for i in control.item_count:
			at = posmod(at + by, control.item_count)
			if not control.is_item_disabled(at) and not control.is_item_separator(at):
				break
		if at != control.selected:
			control.select(at)
			control.item_selected.emit(at)
		return true
	if control is Range:
		# Held for a while, or a long way to go: faster.
		var far: float = (control.max_value - control.min_value) / control.step
		var stride := 1.0
		if _repeats > 12:
			stride = clampf(roundf(far / 60.0), 1.0, 500.0)
		control.value += by * control.step * stride
		return true
	if control is ColorPickerButton:
		var nearest := 0
		for i in PAINTS.size():
			if _apart(PAINTS[i], control.color) < _apart(PAINTS[nearest], control.color):
				nearest = i
		control.color = PAINTS[posmod(nearest + by, PAINTS.size())]
		control.color_changed.emit(control.color)
		return true
	return false


static func _apart(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
