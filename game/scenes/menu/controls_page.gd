# SPDX-License-Identifier: GPL-3.0-or-later
# The controls page of the menu: the gearbox, how the stick and the camera
# behave, and which key or button does what. Everything's saved at once.
class_name ControlsPage
extends VBoxContainer

## Something the player should be told.
signal note(text: String)

const LISTEN_SECONDS := 6.0
## name, Settings property, smallest, largest, step, how it's shown
const SLIDERS := [
	["Camera speed", &"look_speed", 30.0, 360.0, 10.0, "%d°/s"],
	["Camera shake", &"camera_shake", 0.0, 1.0, 0.1, "%d%%"],
	["Vibration", &"vibration", 0.0, 1.0, 0.1, "%d%%"],
	["Stick dead zone", &"steering_deadzone", 0.0, 0.5, 0.05, "%d%%"],
	["Finer steering", &"steering_curve", 1.0, 2.5, 0.1, "%d%%"],
]

## Waiting for the key or button to use: nothing else may act on it.
static var listening := false

var _gearbox: OptionButton
var _help: CheckButton
var _sliders := {}
var _keys := {}  # action -> [keyboard button, pad button]
var _action := ""
var _for_pad := false
var _time := 0.0


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_gearbox = gearbox_option()
	_row(self, "Transmission", _gearbox)
	_help = CheckButton.new()
	_help.text = "Eases spinning wheels and locked brakes"
	_help.toggled.connect(func(on):
		Settings.driving_help = on
		_save())
	_row(self, "Driving help", _help)
	for entry in SLIDERS:
		var slider := HSlider.new()
		slider.min_value = entry[2]
		slider.max_value = entry[3]
		slider.step = entry[4]
		var value := Label.new()
		value.custom_minimum_size = Vector2(70, 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_row(self, entry[0], slider).add_child(value)
		slider.value_changed.connect(func(now):
			Settings.set(entry[1], now)
			value.text = _in_words(entry, now)
			_save())
		_sliders[entry[1]] = [slider, value, entry]
	var hint := Label.new()
	hint.theme_type_variation = &"Small"
	hint.text = "Choose one, then press the key or button you want for it."
	add_child(hint)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	add_child(grid)
	for heading in ["", "Keyboard", "Gamepad"]:
		var label := Label.new()
		label.text = heading
		label.theme_type_variation = &"Strong"
		grid.add_child(label)
	for action: String in InputSetup.NAMES:
		var label := Label.new()
		label.text = InputSetup.NAMES[action]
		label.custom_minimum_size = Vector2(215, 0)
		grid.add_child(label)
		_keys[action] = []
		for pad in [false, true]:
			var button := Button.new()
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.clip_text = true
			button.custom_minimum_size = Vector2(170, 0)
			button.pressed.connect(_listen.bind(action, pad))
			grid.add_child(button)
			_keys[action].append(button)
	var reset := Button.new()
	reset.text = "Put everything on this page back"
	reset.pressed.connect(_reset)
	add_child(reset)
	visibility_changed.connect(show_controls)
	show_controls()


func _exit_tree() -> void:
	_stop()


## A list to pick the gearbox from; it's on the car's page as well.
static func gearbox_option() -> OptionButton:
	var list := OptionButton.new()
	list.add_item("Automatic")
	list.add_item("Manual")
	list.item_selected.connect(func(index):
		Settings.manual_gearbox = index == 1
		_save())
	list.visibility_changed.connect(func(): list.select(1 if Settings.manual_gearbox else 0))
	list.select(1 if Settings.manual_gearbox else 0)
	return list


func show_controls() -> void:
	_help.set_pressed_no_signal(Settings.driving_help)
	_gearbox.select(1 if Settings.manual_gearbox else 0)
	for property in _sliders:
		var entry: Array = _sliders[property]
		(entry[0] as HSlider).set_value_no_signal(Settings.get(property))
		(entry[1] as Label).text = _in_words(entry[2], Settings.get(property))
	for action in _keys:
		for pad in 2:
			_keys[action][pad].text = InputSetup.name_of(action, pad == 1)


static func _in_words(entry: Array, value: float) -> String:
	if entry[1] == &"look_speed":
		return entry[5] % roundi(value)
	return entry[5] % roundi((value - (1.0 if entry[1] == &"steering_curve" else 0.0)) * 100.0)


func _row(parent: Node, text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	parent.add_child(row)
	return row


# --- Picking a key --------------------------------------------------------------------

func _listen(action: String, pad: bool) -> void:
	_action = action
	_for_pad = pad
	_time = LISTEN_SECONDS
	listening = true
	_keys[action][int(pad)].text = "Press a button..." if pad else "Press a key..."


func _stop() -> void:
	if _action != "":
		_action = ""
		listening = false


func _process(delta: float) -> void:
	if _action == "":
		return
	_time -= delta
	if _time <= 0.0 or not is_visible_in_tree():
		_stop()
		show_controls()


func _input(event: InputEvent) -> void:
	if _action == "":
		return
	if event is InputEventMouseButton:
		if event.pressed:
			_stop()
			show_controls()
		return
	get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and (_for_pad or event.physical_keycode == KEY_ESCAPE):
		_stop()  # a key while waiting for the gamepad, or Esc: never mind
		show_controls()
	elif (event is InputEventKey and event.pressed and not event.echo) or (_for_pad and ((event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.7))):
		take(event)


## The key or button for the action that's waiting.
func take(event: InputEvent) -> void:
	var action := _action
	var other := InputSetup.rebind(Settings.bindings, action, event)
	Settings.apply_controls()
	_save()
	# Not before its release has gone by, or it would press something here.
	get_tree().create_timer(0.15).timeout.connect(_stop)
	_time = LISTEN_SECONDS
	show_controls()
	if other != "":
		note.emit("%s was on that: it's now on %s." % [InputSetup.NAMES[other], InputSetup.name_of(other, _for_pad)])


func _reset() -> void:
	Settings.bindings = {}
	for value in Settings.CONTROL_DEFAULTS:
		Settings.set(value, Settings.CONTROL_DEFAULTS[value])
	Settings.manual_gearbox = false
	Settings.driving_help = true
	Settings.apply_controls()
	_save()
	show_controls()
	note.emit("The controls are back to how they came.")


static func _save() -> void:
	Settings.apply_controls()
	if DisplayServer.get_name() != "headless":
		Settings.save()
