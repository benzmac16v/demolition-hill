# SPDX-License-Identifier: GPL-3.0-or-later
# Registers default input actions at startup. Gamepad is the primary input
# (Steam Deck included); keyboard is the fallback. Actions already defined in
# the project or remapped by the player are left untouched.
extends Node

const STICK_DEADZONE := 0.15
const TRIGGER_DEADZONE := 0.05
## Only the direction counts for looking around, so it takes a real push.
const LOOK_DEADZONE := 0.35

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
	"shift_up": {
		"keys": [KEY_E],
		"buttons": [JOY_BUTTON_RIGHT_SHOULDER],
	},
	"shift_down": {
		"keys": [KEY_Q],
		"buttons": [JOY_BUTTON_LEFT_SHOULDER],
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


func _enter_tree() -> void:
	register_default_actions()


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
			joy_button.button_index = button
			InputMap.action_add_event(action, joy_button)
		for axis_spec: Array in spec.get("axes", []):
			var motion := InputEventJoypadMotion.new()
			motion.axis = axis_spec[0]
			motion.axis_value = axis_spec[1]
			InputMap.action_add_event(action, motion)
