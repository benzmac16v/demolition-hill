# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/test_base.gd"

const InputSetup := preload("res://scripts/autoload/input_setup.gd")


func test_register_default_actions_adds_gamepad_and_keyboard_events() -> void:
	# Arrange
	for action: String in InputSetup.ACTIONS:
		if InputMap.has_action(action):
			InputMap.erase_action(action)

	# Act
	InputSetup.register_default_actions()

	# Assert
	for action: String in InputSetup.ACTIONS:
		var events := InputMap.action_get_events(action)
		var has_key := events.any(func(e: InputEvent) -> bool: return e is InputEventKey)
		var has_pad := events.any(func(e: InputEvent) -> bool:
			return e is InputEventJoypadButton or e is InputEventJoypadMotion)
		assert_true(has_key and has_pad, "%s needs keyboard and gamepad bindings" % action)


func test_register_default_actions_keeps_existing_remap() -> void:
	# Arrange: player remapped throttle to a single custom key.
	if InputMap.has_action("throttle"):
		InputMap.erase_action("throttle")
	InputMap.add_action("throttle")
	var custom := InputEventKey.new()
	custom.physical_keycode = KEY_T
	InputMap.action_add_event("throttle", custom)

	# Act
	InputSetup.register_default_actions()

	# Assert
	var events := InputMap.action_get_events("throttle")
	assert_true(events.size() == 1, "existing remap must not be overwritten")
