# SPDX-License-Identifier: GPL-3.0-or-later
# Picking keys and buttons, the menu from a gamepad, and what a hit does.
extends "res://tests/test_base.gd"

const InputScript := preload("res://scripts/autoload/input_setup.gd")
const PlayerDriver := preload("res://scripts/vehicle/player_driver.gd")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")

var _was := {}


func _keep_settings() -> void:
	for value in ["bindings", "manual_gearbox", "driving_help", "gyro_steering"] + Settings.CONTROL_DEFAULTS.keys():
		_was[value] = Settings.get(value)
	Settings.bindings = {}


func cleanup() -> void:
	super()
	for value in _was:
		Settings.set(value, _was[value])
	if not _was.is_empty():
		Settings.apply_controls()
	_was.clear()
	ControlsPage.listening = false


func _button(index: JoyButton, pressed := true) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = pressed
	return event


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return event


## A tap on a real gamepad: down for a few frames, then up.
func _tap(index: JoyButton, frames := 3) -> void:
	Input.parse_input_event(_button(index))
	for i in frames:
		await tree.process_frame
	Input.parse_input_event(_button(index, false))
	for i in 3:
		await tree.process_frame


func _menu(page: String) -> Control:
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)
	await tree.process_frame
	menu._open(page)
	await tree.process_frame
	return menu


func _focus() -> Control:
	return tree.root.gui_get_focus_owner()


func test_a_new_button_works_and_the_old_one_stops() -> void:
	_keep_settings()
	InputScript.rebind(Settings.bindings, "handbrake", _button(JOY_BUTTON_DPAD_DOWN))
	Settings.apply_controls()
	assert_true(_button(JOY_BUTTON_DPAD_DOWN).is_action("handbrake") and not _button(JOY_BUTTON_A).is_action("handbrake"), "still on A")
	assert_true(_key(KEY_SPACE).is_action("handbrake"), "the keyboard lost its handbrake")


func test_taking_a_button_in_use_swaps_the_two() -> void:
	_keep_settings()
	var other := InputScript.rebind(Settings.bindings, "handbrake", _button(JOY_BUTTON_RIGHT_SHOULDER))
	Settings.apply_controls()
	assert_true(other == "shift_up", "it was taken from %s" % other)
	assert_true(_button(JOY_BUTTON_RIGHT_SHOULDER).is_action("handbrake") and _button(JOY_BUTTON_A).is_action("shift_up"), "not swapped")
	assert_true(not _button(JOY_BUTTON_RIGHT_SHOULDER).is_action("shift_up"), "one button does both")


func test_choices_survive_a_settings_file_and_junk_does_no_harm() -> void:
	_keep_settings()
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_RIGHT_Y
	trigger.axis_value = -0.9
	InputScript.rebind(Settings.bindings, "throttle", trigger)
	var config := ConfigFile.new()
	config.set_value("controls", "bindings", Settings.bindings)
	var again := ConfigFile.new()
	again.parse(config.encode_to_text())
	InputScript.apply_bindings(again.get_value("controls", "bindings"))
	assert_true(InputScript.name_of("throttle", true) == "Right stick up", "throttle is on %s" % InputScript.name_of("throttle", true))
	for junk in [{"throttle": 5}, {"throttle": {"pad": "x"}}, {"throttle": {"pad": {"button": "A"}}}, {"throttle": {"pad": {"axis": 99}}}, {"throttle": {"pad": {"key": 65}}}, {"nothing": {}}]:
		InputScript.apply_bindings(junk)
		assert_true(InputScript.name_of("throttle", true) == "RT", "%s left throttle on %s" % [junk, InputScript.name_of("throttle", true)])


func test_the_controls_page_listens_for_a_button() -> void:
	_keep_settings()
	var menu := await _menu("controls")
	var page: ControlsPage = menu.find_children("*", "ControlsPage", true, false)[0] if not menu.find_children("*", "ControlsPage", true, false).is_empty() else menu._pages.controls[0].get_child(0).get_child(1)
	page._keys.camera[1].pressed.emit()
	assert_true(ControlsPage.listening, "isn't listening")
	await _tap(JOY_BUTTON_LEFT_STICK)
	assert_true(_button(JOY_BUTTON_LEFT_STICK).is_action("camera"), "camera is on %s" % InputScript.name_of("camera", true))
	assert_true(page._keys.camera[1].text == "Left stick click", "the page says %s" % page._keys.camera[1].text)
	for i in 40:
		await tree.process_frame
	assert_true(not ControlsPage.listening, "still listening")


func test_every_action_can_be_seen_and_changed() -> void:
	for action in InputScript.ACTIONS:
		assert_true(InputScript.NAMES.has(action), "%s isn't on the page" % action)


func test_the_pad_walks_through_the_menu_and_back() -> void:
	var menu := await _menu("home")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	assert_true(menu._nav_buttons.play.has_focus(), "down went to %s" % _focus())
	await _tap(JOY_BUTTON_DPAD_UP)
	await _tap(JOY_BUTTON_DPAD_UP)
	assert_true(_focus() is Button and _focus().text == "Quit", "up from the top went to %s" % _focus())
	menu._open("play")
	await _tap(JOY_BUTTON_B)
	assert_true(menu._page == "home" and menu._nav_buttons.play.has_focus(), "B went to %s, %s" % [menu._page, _focus()])


func test_every_control_on_every_page_can_be_reached_with_the_pad() -> void:
	var menu := await _menu("home")
	for page in ["home", "play", "host", "join", "garage", "settings", "controls"]:
		menu._open(page)
		await tree.process_frame
		var reached := {_focus(): true}
		var ends := [_focus()]
		# Everywhere the four ways lead from everywhere they've led.
		while not ends.is_empty():
			var from: Control = ends.pop_back()
			for way in MenuPad.SIDES:
				if way.x != 0 and (from is OptionButton or from is Range or from is LineEdit or from is ColorPickerButton):
					continue  # these change instead
				from.grab_focus()
				menu._pad.step(way)
				if not reached.has(_focus()):
					reached[_focus()] = true
					ends.append(_focus())
		for control in menu._pages[page][0].find_children("*", "Control", true, false):
			if control.is_visible_in_tree() and control.focus_mode == Control.FOCUS_ALL and (control is Button or control is Slider or control is LineEdit) \
					and not (control is BaseButton and control.disabled):
				assert_true(reached.has(control), "%s: can't get to %s %s" % [page, control.get_class(), control.get("text")])


func test_left_and_right_change_lists_numbers_and_paint() -> void:
	var menu := await _menu("play")
	var before := Game.paving
	var list: OptionButton = menu._round_lists.filter(func(entry): return entry[1] == "paving")[0][0]
	list.grab_focus()
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	assert_true(Game.paving == posmod(before + 1, 3) and list.has_focus(), "surface %d after %d" % [Game.paving, before])
	Game.paving = before
	var bots: float = menu._bots_spin.value
	menu._bots_spin.get_line_edit().grab_focus()
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	assert_true(menu._bots_spin.value == bots + 1.0, "%d bots after %d" % [menu._bots_spin.value, bots])
	var look := Net.local_look.duplicate()
	menu._open("garage")
	menu._paint_button.grab_focus()
	var paint: Color = menu._paint_button.color
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	assert_true(menu._paint_button.color != paint, "the paint didn't change")
	Net.local_look = look


func test_holding_a_direction_keeps_going() -> void:
	var menu := await _menu("play")
	menu._bots_spin.value = 0
	menu._bots_spin.get_line_edit().grab_focus()
	menu._pad.step(Vector2i.RIGHT)
	menu._pad._held = Vector2i.ZERO
	Input.parse_input_event(_button(JOY_BUTTON_DPAD_RIGHT))
	for i in 120:
		await tree.process_frame
	Input.parse_input_event(_button(JOY_BUTTON_DPAD_RIGHT, false))
	for i in 3:
		await tree.process_frame
	assert_true(menu._bots_spin.value >= 5.0, "only %d bots after a second" % menu._bots_spin.value)


func test_typing_with_the_pad() -> void:
	var menu := await _menu("join")
	menu._address_edit.text = ""
	menu._address_edit.grab_focus()
	await _tap(JOY_BUTTON_A)
	assert_true(menu._pad._keyboard != null, "no keys came up")
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_A)
	assert_true(menu._address_edit.text == "W", "typed %s" % menu._address_edit.text)
	await _tap(JOY_BUTTON_X)
	await _tap(JOY_BUTTON_B)
	assert_true(menu._address_edit.text == "" and menu._pad._keyboard == null and menu._page == "join", "%s, on %s" % [menu._address_edit.text, menu._page])


func test_the_gearbox_can_be_switched_while_driving() -> void:
	_keep_settings()
	Settings.manual_gearbox = false
	var car: Car = SEDAN.instantiate()
	car.audio_enabled = false
	var driver := PlayerDriver.new()
	car.add_child(driver)
	car.position.y = 5.0
	spawn(car)
	await physics_frames(2)
	Input.action_press("gearbox")
	await physics_frames(2)
	Input.action_release("gearbox")
	assert_true(Settings.manual_gearbox and car.get_gear_request() == 1, "gear asked for: %d" % car.get_gear_request())
	Input.action_press("shift_up")
	await physics_frames(2)
	Input.action_release("shift_up")
	assert_true(car.get_gear_request() == 2, "after a shift up: %d" % car.get_gear_request())


func test_finer_steering_keeps_full_lock() -> void:
	assert_almost(PlayerDriver.eased(-1.0, 2.0), -1.0, "full lock", 0.001)
	assert_almost(PlayerDriver.eased(0.5, 2.0), 0.25, "half way", 0.001)


# --- Hits ---------------------------------------------------------------------------

func _box(at: Vector3, size: Vector3, turn := 0.0) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = at
	body.rotation.y = turn
	body.set_meta("dh_surface", 1)
	spawn(body)


func _car(at: Vector3, yaw := 0.0) -> Car:
	var car: Car = SEDAN.instantiate()
	car.audio_enabled = false
	car.position = at
	car.rotation.y = yaw
	spawn(car)
	return car


func test_sliding_along_a_wall_at_speed_costs_something() -> void:
	_box(Vector3(0, -1, 0), Vector3(400, 2, 400))
	_box(Vector3(0, 1, -20), Vector3(200, 4, 2), PI / 2 - deg_to_rad(20.0))
	var car := _car(Vector3(0, 0.62, 0))
	await physics_frames(40)
	car.linear_velocity = Vector3(0, 0, -20)
	await physics_frames(200)
	var lost := 0.0
	for zone in 4:
		lost += 100.0 - car.get_zone_health(zone)
	assert_true(lost > 20.0 and car.is_alive(), "lost %.0f" % lost)


func test_landing_flat_is_not_hitting_a_wall() -> void:
	_box(Vector3(0, -1, 0), Vector3(400, 2, 400))
	var car := _car(Vector3(0, 1.4, 0))
	await physics_frames(200)
	assert_true(car.get_zone_health(Car.Zone.FRONT) == 100.0 and car.get_zone_health(Car.Zone.ENGINE) == 100.0, "a small drop did damage")


func test_a_hit_in_the_rear_quarter_turns_a_car_round_and_it_settles() -> void:
	_box(Vector3(0, -1, 0), Vector3(600, 2, 600))
	var hit := _car(Vector3(0, 0.62, 0))
	var other := _car(Vector3(6, 0.62, 1.9), PI / 2)
	await physics_frames(40)
	hit.linear_velocity = Vector3(0, 0, -14)
	other.linear_velocity = Vector3(-6, 0, -14)
	var spin := 0.0
	for i in 240:
		await physics_frames(1)
		spin = maxf(spin, absf(hit.angular_velocity.y))
	assert_true(spin > 1.55, "it only turned at %.2f rad/s" % spin)
	await physics_frames(300)
	assert_true(absf(hit.angular_velocity.y) < 0.3, "still spinning at %.2f rad/s" % hit.angular_velocity.y)


func test_driving_help_can_be_turned_off() -> void:
	_keep_settings()
	Settings.driving_help = false
	var car: Car = SEDAN.instantiate()
	car.audio_enabled = false
	car.add_child(PlayerDriver.new())
	car.position.y = 5.0
	spawn(car)
	await physics_frames(2)
	assert_true(not car.get_driving_help(), "still helping")
	Settings.driving_help = true
	await physics_frames(2)
	assert_true(car.get_driving_help(), "not helping")


func test_the_engine_is_felt_but_never_drowns_a_crash() -> void:
	assert_true(PadFeel.engine_level(0.0, 1.0) == 0.0, "a dead engine shakes")
	var most := 0.0
	var before := 0.0
	for rpm in range(2000, 5001, 500):
		var level := PadFeel.engine_level(rpm, 1.0)
		assert_true(level > before, "no stronger at %d rpm" % rpm)
		before = level
		most = maxf(most, level)
	assert_true(most <= PadFeel.ENGINE_MOST + 0.001, "the engine shakes %.2f" % most)
	assert_true(PadFeel.engine_level(3000.0, 0.0) < PadFeel.engine_level(3000.0, 1.0), "the same with the foot off")
	assert_true(PadFeel.mix(1.0, most) == Vector2(0.6, 1.0), "the engine changes a big crash")


func test_tilting_steers_the_way_it_is_tilted() -> void:
	# Held flat, leant back and upright, with the right side 20 degrees down.
	for lean: float in [0.0, 45.0, 90.0]:
		var level := Basis(Vector3.RIGHT, deg_to_rad(lean)) * Vector3(0.0, -9.8, 0.0)
		assert_almost(PadFeel.tilt(level), 0.0, "level, leant %d" % lean, 0.01)
		var down := Vector3(9.8 * sin(deg_to_rad(20.0)), level.y * cos(deg_to_rad(20.0)), level.z * cos(deg_to_rad(20.0)))
		assert_almost(PadFeel.tilt(down), 20.0, "right side down, leant %d" % lean, 0.01)
	assert_true(PadFeel.tilt(Vector3.ZERO) == 0.0, "no sensor steers")

	assert_true(PadFeel.tilt_steer(1.0, 35.0) == 0.0 and PadFeel.tilt_steer(-1.5, 35.0) == 0.0, "steers when held straight")
	assert_true(PadFeel.tilt_steer(35.0, 35.0) == 1.0 and PadFeel.tilt_steer(-60.0, 35.0) == -1.0, "no full lock")
	assert_true(PadFeel.tilt_steer(15.0, 20.0) > PadFeel.tilt_steer(15.0, 50.0), "the setting does nothing")


func test_gyro_steering_explains_a_gamepad_without_a_gyro() -> void:
	_keep_settings()
	Settings.gyro_steering = false
	var page := ControlsPage.new()
	spawn(page)
	await tree.process_frame
	assert_true(not page._tilt_note.visible, "advice nobody asked for")
	page._gyro.button_pressed = true
	await tree.process_frame
	await tree.process_frame
	assert_true(Settings.gyro_steering, "not switched on")
	assert_true(page._tilt_note.visible == (PadFeel.gravity() == Vector3.ZERO), "no word about the missing gyro")
	page._reset()
	assert_true(not Settings.gyro_steering, "still on after a reset")


func _stick(axis: JoyAxis, to: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = to
	for i in 3:  # every frame, or a real gamepad's stick has the last word
		Input.parse_input_event(event.duplicate())
		await tree.process_frame


func test_a_gyro_that_comes_as_the_stick_leaves_the_menus_alone() -> void:
	_keep_settings()
	var menu := await _menu("home")
	InputSetup.set_process(false)
	InputSetup.tilts_stick = true
	Settings.apply_controls()
	InputSetup.using_pad = false
	menu._nav_buttons.play.grab_focus()
	await _stick(JOY_AXIS_LEFT_X, 1.0)
	assert_true(menu._nav_buttons.play.has_focus() and menu._pad._held == Vector2i.ZERO, "tilting moved to %s" % _focus())
	assert_true(not InputSetup.using_pad, "tilting counts as picking up the gamepad")
	assert_true(not Input.is_action_pressed("ui_right"), "tilting presses things")
	await _stick(JOY_AXIS_RIGHT_X, 1.0)
	assert_true(menu._pad._held == Vector2i.RIGHT and Input.is_action_pressed("ui_right"), "the right stick doesn't move sideways")
	await _stick(JOY_AXIS_RIGHT_X, 0.0)
	await _stick(JOY_AXIS_LEFT_X, 0.5)
	assert_true(Input.get_axis("steer_left", "steer_right") > 0.4, "it doesn't steer")
	await _stick(JOY_AXIS_LEFT_X, 0.0)
	menu._nav_buttons.play.grab_focus()
	await _stick(JOY_AXIS_LEFT_Y, 1.0)
	assert_true(not menu._nav_buttons.play.has_focus() and Input.is_action_pressed("throw_back"), "up and down are gone from the stick")
	await _stick(JOY_AXIS_LEFT_Y, 0.0)

	InputSetup.tilts_stick = false
	Settings.apply_controls()
	await _stick(JOY_AXIS_LEFT_X, 1.0)
	assert_true(menu._pad._held == Vector2i.RIGHT, "the stick didn't come back")
	await _stick(JOY_AXIS_LEFT_X, 0.0)
	InputSetup.set_process(true)


func test_tires_letting_go_tremble_and_holes_knock() -> void:
	# Arrange
	var pad := PadFeel.new()
	var was := Settings.vibration
	Settings.vibration = 1.0

	# Act
	pad.feel_road(0.6, 0.2, 0.01)
	pad.update(0.0, 0.0, 0.1)
	var gripping := pad.sent
	pad.feel_road(3.0, 0.2, 0.01)
	pad.update(0.0, 0.0, 0.1)
	var sliding := pad.sent
	pad.feel_road(0.6, 2.0, 0.01)
	pad.update(0.0, 0.0, 0.01)
	var knocked := pad.sent
	pad.feel_road(0.6, 0.0, 0.2)
	pad.update(0.0, 0.0, 0.1)
	var after := pad.sent
	Settings.vibration = was

	# Assert
	assert_true(gripping == Vector2.ZERO, "gripping tires shake it: %s" % gripping)
	assert_true(sliding.x > 0.3 and sliding.y == 0.0, "sliding feels like %s" % sliding)
	assert_true(knocked.y > 0.3 and knocked.x == 0.0, "a hole feels like %s" % knocked)
	assert_true(after == Vector2.ZERO, "the knock stays: %s" % after)


func test_tests_never_shake_a_real_gamepad() -> void:
	assert_true(not PadFeel.may_shake, "whoever holds this computer feels the tests")


## [thumps in two seconds, hardest, weakest (light motor), hardest on the heavy one]
func _two_seconds_at(rpm: float, redline := 5000.0) -> Array:
	var before_test := [Settings.vibration, Settings.engine_vibration]
	Settings.vibration = Settings.CONTROL_DEFAULTS.vibration
	Settings.engine_vibration = Settings.CONTROL_DEFAULTS.engine_vibration
	var pad := PadFeel.new()
	var thumps := 0
	var hardest := 0.0
	var weakest := 1.0
	var heavy := 0.0
	var before := 1.0
	for frame in 120:
		pad.update(rpm, 1.0, 1.0 / 60.0, redline)
		thumps += 1 if pad.sent.x > before + 0.02 else 0
		before = pad.sent.x
		hardest = maxf(hardest, pad.sent.x)
		weakest = minf(weakest, pad.sent.x)
		heavy = maxf(heavy, pad.sent.y)
	Settings.vibration = before_test[0]
	Settings.engine_vibration = before_test[1]
	return [thumps, hardest, weakest, heavy]


func test_the_engine_beats_faster_with_the_revs() -> void:
	var last := 0
	for rpm: float in [700.0, 1800.0, 3000.0, 4300.0]:
		var felt := _two_seconds_at(rpm)
		assert_true(felt[0] >= last + 3, "%d thumps at %.0f rpm after %d" % [felt[0], rpm, last])
		last = felt[0]


func test_the_redline_kicks() -> void:
	var under := _two_seconds_at(4500.0)
	var over := _two_seconds_at(5000.0)
	assert_true(over[0] >= 16 and over[0] <= 20, "%d kicks in two seconds" % over[0])
	assert_true(over[2] == 0.0, "no pause between kicks")
	assert_true(over[1] > under[1] * 1.5 and over[3] > under[3] * 3.0, "kicks %s, below the redline %s" % [over, under])
	assert_true(_two_seconds_at(5200.0, 6800.0)[2] > 0.0, "an engine that revs to 6800 kicks at 5200")
	assert_true(_two_seconds_at(4400.0, 4400.0)[2] == 0.0, "one that stops at 4400 doesn't kick there")
