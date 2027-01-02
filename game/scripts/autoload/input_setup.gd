# SPDX-License-Identifier: GPL-3.0-or-later
# Registers default input actions at startup. Gamepad is the primary input
# (Steam Deck included); keyboard is the fallback. The player's own choices
# (Settings.bindings) go on top: one key and one pad button or stick each.
extends Node

const STICK_DEADZONE := 0.15
## A Deck with another gamepad plugged in has two, and the first may be idle.
const ANY_PAD := -1
const TRIGGER_DEADZONE := 0.05
## Only the direction counts for looking around, so it takes a real push.
const LOOK_DEADZONE := 0.35
## The steering stick, pulled well back: not by accident in a turn.
const AIM_DEADZONE := 0.7
## Steam already leaves out the smallest tilts.
const TILT_DEADZONE := 0.05

## action name -> {deadzone, keys: [Key], buttons: [JoyButton], axes: [[JoyAxis, direction]]}
const ACTIONS := {
	"throttle": {
		"deadzone": TRIGGER_DEADZONE,
		"keys": [KEY_W, KEY_UP],
		"axes": [[JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	},
	"brake": {
		"deadzone": TRIGGER_DEADZONE,
		"keys": [KEY_S, KEY_DOWN],
		"axes": [[JOY_AXIS_TRIGGER_LEFT, 1.0]],
	},
	"steer_left": {
		"deadzone": STICK_DEADZONE,
		"keys": [KEY_A, KEY_LEFT],
		"axes": [[JOY_AXIS_LEFT_X, -1.0]],
	},
	"steer_right": {
		"deadzone": STICK_DEADZONE,
		"keys": [KEY_D, KEY_RIGHT],
		"axes": [[JOY_AXIS_LEFT_X, 1.0]],
	},
	"handbrake": {
		"keys": [KEY_SPACE],
		"buttons": [JOY_BUTTON_A],
	},
	"use_item": {
		"keys": [KEY_F],
		"buttons": [JOY_BUTTON_B],
	},
	"horn": {
		"keys": [KEY_H],
		"buttons": [JOY_BUTTON_RIGHT_STICK],
	},
	"throw_back": {
		"deadzone": AIM_DEADZONE,
		"keys": [KEY_CTRL],
		"axes": [[JOY_AXIS_LEFT_Y, 1.0]],
	},
	"shift_up": {
		"keys": [KEY_E],
		"buttons": [JOY_BUTTON_RIGHT_SHOULDER],
	},
	"shift_down": {
		"keys": [KEY_Q],
		"buttons": [JOY_BUTTON_LEFT_SHOULDER],
	},
	"rear_left": {
		"deadzone": STICK_DEADZONE,
		"keys": [KEY_Z],
		"buttons": [JOY_BUTTON_DPAD_LEFT],
	},
	"rear_right": {
		"deadzone": STICK_DEADZONE,
		"keys": [KEY_X],
		"buttons": [JOY_BUTTON_DPAD_RIGHT],
	},
	"rear_auto": {
		"keys": [KEY_V],
		"buttons": [JOY_BUTTON_DPAD_DOWN],
	},
	"gearbox": {
		"keys": [KEY_G],
		"buttons": [JOY_BUTTON_DPAD_UP],
	},
	"reset_car": {
		"keys": [KEY_R],
		"buttons": [JOY_BUTTON_Y],
	},
	"camera": {
		"keys": [KEY_C],
		"buttons": [JOY_BUTTON_BACK],
	},
	"look_left": {
		"deadzone": LOOK_DEADZONE,
		"keys": [KEY_J],
		"axes": [[JOY_AXIS_RIGHT_X, -1.0]],
	},
	"look_right": {
		"deadzone": LOOK_DEADZONE,
		"keys": [KEY_L],
		"axes": [[JOY_AXIS_RIGHT_X, 1.0]],
	},
	"look_ahead": {
		"deadzone": LOOK_DEADZONE,
		"keys": [KEY_I],
		"axes": [[JOY_AXIS_RIGHT_Y, -1.0]],
	},
	"look_back": {
		"deadzone": LOOK_DEADZONE,
		"keys": [KEY_K],
		"axes": [[JOY_AXIS_RIGHT_Y, 1.0]],
	},
	"debug_overlay": {
		"keys": [KEY_F3],
		"buttons": [JOY_BUTTON_LEFT_STICK],
	},
	"restart_round": {
		"keys": [KEY_ENTER],
		"buttons": [JOY_BUTTON_X],
	},
	"pause": {
		"keys": [KEY_ESCAPE],
		"buttons": [JOY_BUTTON_START],
	},
}


## What the player is told each one does, in the order they're listed.
const NAMES := {
	"throttle": "Throttle", "brake": "Brake / reverse", "steer_left": "Steer left", "steer_right": "Steer right",
	"handbrake": "Handbrake", "horn": "Horn", "use_item": "Use item (arcade)", "throw_back": "Hold to throw it back",
	"shift_up": "Shift up", "shift_down": "Shift down", "gearbox": "Automatic / manual",
	"rear_left": "Rear wheels: turn left", "rear_right": "Rear wheels: turn right", "rear_auto": "Rear wheels: automatic / by hand",
	"camera": "Change camera", "look_left": "Look left", "look_right": "Look right", "look_back": "Look back",
	"look_ahead": "Look ahead", "reset_car": "Put me back on the track", "restart_round": "Restart / go again",
	"pause": "Leave the round", "debug_overlay": "Technical readout",
}
const PAD_BUTTONS := {
	JOY_BUTTON_A: ["A", "Cross"], JOY_BUTTON_B: ["B", "Circle"], JOY_BUTTON_X: ["X", "Square"], JOY_BUTTON_Y: ["Y", "Triangle"],
	JOY_BUTTON_LEFT_SHOULDER: ["LB", "L1"], JOY_BUTTON_RIGHT_SHOULDER: ["RB", "R1"], JOY_BUTTON_BACK: ["View", "Create"],
	JOY_BUTTON_START: ["Menu", "Options"], JOY_BUTTON_LEFT_STICK: ["Left stick click", "L3"], JOY_BUTTON_RIGHT_STICK: ["Right stick click", "R3"],
	JOY_BUTTON_DPAD_UP: ["D-pad up"], JOY_BUTTON_DPAD_DOWN: ["D-pad down"], JOY_BUTTON_DPAD_LEFT: ["D-pad left"], JOY_BUTTON_DPAD_RIGHT: ["D-pad right"],
	JOY_BUTTON_PADDLE1: ["Paddle 1"], JOY_BUTTON_PADDLE2: ["Paddle 2"], JOY_BUTTON_PADDLE3: ["Paddle 3"], JOY_BUTTON_PADDLE4: ["Paddle 4"],
}
const PAD_AXES := {
	JOY_AXIS_LEFT_X: ["Left stick left", "Left stick right"], JOY_AXIS_LEFT_Y: ["Left stick up", "Left stick down"],
	JOY_AXIS_RIGHT_X: ["Right stick left", "Right stick right"], JOY_AXIS_RIGHT_Y: ["Right stick up", "Right stick down"],
	JOY_AXIS_TRIGGER_LEFT: ["LT", "LT"], JOY_AXIS_TRIGGER_RIGHT: ["RT", "RT"],
}

## Whether the player's hands are on a gamepad: prompts name its buttons and
## the mouse pointer keeps out of the way.
static var using_pad := false
static var _playstation := false
## Whether Steam turns tilting into the left stick (a Steam Deck's gyro can't
## be had any other way). Left and right on it then only steer: the menus and
## everything else would jump about with every move of the hands. Up and down
## are still the thumb's, with Steam's gyro set to horizontal only.
static var tilts_stick := false
var _until_look := 0.0


func _enter_tree() -> void:
	register_default_actions()
	_let_pads_into_menus()
	process_mode = Node.PROCESS_MODE_ALWAYS
	using_pad = not Input.get_connected_joypads().is_empty()


## Gyro steering is on, but no gamepad tells how it's held: it comes as the
## left stick, if at all. Gamepads come and go, so this keeps looking.
func _process(delta: float) -> void:
	_until_look -= delta
	if _until_look > 0.0:
		return
	_until_look = 0.5
	PadFeel.sense(Settings.gyro_steering)
	var tilts := Settings.gyro_steering and not Input.get_connected_joypads().is_empty() and PadFeel.gravity() == Vector3.ZERO
	if tilts != tilts_stick:
		tilts_stick = tilts
		Settings.apply_controls()


static func is_tilt(event: InputEvent) -> bool:
	return tilts_stick and event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_X


## Gives the menus the stick axes that aren't tilted.
static func _pick_menu_stick() -> void:
	for entry in [["ui_left", 0, -1.0], ["ui_right", 0, 1.0], ["ui_up", 1, -1.0], ["ui_down", 1, 1.0]]:
		for old in InputMap.action_get_events(entry[0]):
			if old is InputEventJoypadMotion:
				InputMap.action_erase_event(entry[0], old)
		var motion := InputEventJoypadMotion.new()
		motion.device = ANY_PAD
		motion.axis = menu_axes()[entry[1]]
		motion.axis_value = entry[2]
		InputMap.action_add_event(entry[0], motion)


## What moves through menus: [sideways, up and down].
static func menu_axes() -> Array[JoyAxis]:
	if tilts_stick:
		return [JOY_AXIS_RIGHT_X, JOY_AXIS_LEFT_Y]
	return [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]


## Godot binds the d-pad and stick to its menus, but no button to press or go
## back with.
static func _let_pads_into_menus() -> void:
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var button := InputEventJoypadButton.new()
		button.device = ANY_PAD
		button.button_index = pair[1]
		if not InputMap.action_has_event(pair[0], button):
			InputMap.action_add_event(pair[0], button)


func _input(event: InputEvent) -> void:
	if is_tilt(event):
		return  # says nothing about which device is in use
	var pad := using_pad
	if (event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		pad = true
		var pad_name := Input.get_joy_name(event.device).to_lower()
		_playstation = pad_name.contains("ps4") or pad_name.contains("ps5") or pad_name.contains("dualsense") or pad_name.contains("dualshock") or pad_name.contains("sony")
	elif event is InputEventKey or event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 2.0):
		pad = false
	if pad != using_pad:
		using_pad = pad
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pad else Input.MOUSE_MODE_VISIBLE


# --- The player's own choices ---------------------------------------------------

## A binding as it's saved: {"key": physical keycode} or {"button": n} or
## {"axis": n, "way": 1 or -1}. {} if the event is no use for one.
static func describe(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		return {"key": event.physical_keycode if event.physical_keycode != 0 else event.keycode}
	if event is InputEventJoypadButton:
		return {"button": event.button_index}
	if event is InputEventJoypadMotion:
		return {"axis": event.axis, "way": 1 if event.axis_value > 0.0 else -1}
	return {}


## The event behind a saved binding, or null: settings files get edited.
static func event_from(binding) -> InputEvent:
	if typeof(binding) != TYPE_DICTIONARY:
		return null
	for key in binding:
		if typeof(binding[key]) not in [TYPE_INT, TYPE_FLOAT]:
			return null
	if binding.has("key") and binding.key > 0:
		var key := InputEventKey.new()
		key.physical_keycode = int(binding.key) as Key
		return key
	if binding.has("button") and binding.button >= 0 and binding.button < JOY_BUTTON_MAX:
		var button := InputEventJoypadButton.new()
		button.device = ANY_PAD
		button.button_index = int(binding.button) as JoyButton
		return button
	if binding.has("axis") and binding.axis >= 0 and binding.axis < JOY_AXIS_MAX:
		var motion := InputEventJoypadMotion.new()
		motion.device = ANY_PAD
		motion.axis = int(binding.axis) as JoyAxis
		motion.axis_value = 1.0 if binding.get("way", 1) > 0 else -1.0
		return motion
	return null


static func is_pad(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


## Puts every action back to how we ship it, with the player's choices on top:
## action -> {"keyboard": binding, "pad": binding}, either or neither.
static func apply_bindings(bindings: Dictionary, steering_deadzone := STICK_DEADZONE) -> void:
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
	register_default_actions()
	for action: String in ACTIONS:
		var chosen = bindings.get(action)
		if typeof(chosen) != TYPE_DICTIONARY:
			continue
		for device in ["keyboard", "pad"]:
			var event := event_from(chosen.get(device))
			if event == null or is_pad(event) != (device == "pad"):
				continue
			for old in InputMap.action_get_events(action):
				if is_pad(old) == is_pad(event):
					InputMap.action_erase_event(action, old)
			InputMap.action_add_event(action, event)
	_make_way(bindings)
	for action in ["steer_left", "steer_right"]:
		InputMap.action_set_deadzone(action, minf(steering_deadzone, TILT_DEADZONE) if tilts_stick else steering_deadzone)
	_pick_menu_stick()


## An action that's newer than the player's choices may come with a button
## they gave to something else. Theirs stays; the new one goes without.
static func _make_way(bindings: Dictionary) -> void:
	for action: String in ACTIONS:
		var chosen = bindings.get(action)
		if typeof(chosen) != TYPE_DICTIONARY:
			continue
		for device in ["keyboard", "pad"]:
			var mine := event_from(chosen.get(device))
			if mine == null or is_pad(mine) != (device == "pad"):
				continue
			for event in InputMap.action_get_events("horn"):
				if action != "horn" and describe(event) == describe(mine):
					InputMap.action_erase_event("horn", event)


## Gives an action a new key or pad button. Whatever else had it gets this
## one's old one in exchange, so nothing ends up without. Returns that other
## action, or "".
static func rebind(bindings: Dictionary, action: String, event: InputEvent) -> String:
	var device := "pad" if is_pad(event) else "keyboard"
	var wanted := describe(event)
	var before := _first(action, device == "pad")
	var other := ""
	for candidate: String in ACTIONS:
		if candidate != action and InputMap.action_get_events(candidate).any(func(e): return describe(e) == wanted):
			other = candidate
	if other != "" and before != null:
		_choose(bindings, other, device, describe(before))
	_choose(bindings, action, device, wanted)
	return other


static func _choose(bindings: Dictionary, action: String, device: String, binding: Dictionary) -> void:
	if typeof(bindings.get(action)) != TYPE_DICTIONARY:
		bindings[action] = {}
	bindings[action][device] = binding


static func _first(action: String, pad: bool) -> InputEvent:
	for event in InputMap.action_get_events(action):
		if is_pad(event) == pad:
			return event
	return null


# --- Names --------------------------------------------------------------------------

## What to press for an action on the device in use: "RB", "E".
static func hint(action: String) -> String:
	return name_of(action, using_pad)


## Everything that does it on one kind of device: "W / Up".
static func name_of(action: String, pad: bool) -> String:
	var names := PackedStringArray()
	for event in InputMap.action_get_events(action):
		if is_pad(event) == pad:
			names.append(event_name(event))
	return " / ".join(names) if not names.is_empty() else "-"


static func event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var here: Key = event.physical_keycode
		if DisplayServer.get_name() != "headless":
			here = DisplayServer.keyboard_get_keycode_from_physical(event.physical_keycode)  # as printed on this keyboard
		return OS.get_keycode_string(here)
	if event is InputEventJoypadButton:
		var names: Array = PAD_BUTTONS.get(event.button_index, ["Button %d" % event.button_index])
		return names[-1] if _playstation else names[0]
	if event is InputEventJoypadMotion:
		if _playstation and event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			return "L2" if event.axis == JOY_AXIS_TRIGGER_LEFT else "R2"
		return PAD_AXES.get(event.axis, ["Axis %d" % event.axis, "Axis %d" % event.axis])[1 if event.axis_value > 0.0 else 0]
	return "?"


static func register_default_actions() -> void:
	for action: String in ACTIONS:
		if InputMap.has_action(action):
			continue
		var spec: Dictionary = ACTIONS[action]
		InputMap.add_action(action, spec.get("deadzone", 0.5))
		for keycode: Key in spec.get("keys", []):
			var key := InputEventKey.new()
			key.physical_keycode = keycode
			InputMap.action_add_event(action, key)
		for button: JoyButton in spec.get("buttons", []):
			var joy_button := InputEventJoypadButton.new()
			joy_button.device = ANY_PAD
			joy_button.button_index = button
			InputMap.action_add_event(action, joy_button)
		for axis_spec: Array in spec.get("axes", []):
			var motion := InputEventJoypadMotion.new()
			motion.device = ANY_PAD
			motion.axis = axis_spec[0]
			motion.axis_value = axis_spec[1]
			InputMap.action_add_event(action, motion)
