# SPDX-License-Identifier: GPL-3.0-or-later
# The horn: pressing it, which one sounds, mods' sounds, telling others, and
# the arm out of the window that goes with it.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const InputScript := preload("res://scripts/autoload/input_setup.gd")
const FOLDER := "user://test_horn_mods"
const GOOSE := '{"name": "Goose", "file": "goose.wav", "loop": [0.1, 0.4], "release": 0.1}'


## As much of a round as RoundNet asks about one car.
class FakeRound:
	extends Node
	var cars: Array
	var round_id := 5

	func _init(cars_: Array) -> void:
		cars = cars_

	func ruts() -> TrackRuts:
		return null


func cleanup() -> void:
	super()
	Input.action_release("horn")
	InputScript.apply_bindings({})
	if Mods.folder == FOLDER:
		_wipe(FOLDER)
		Mods.folder = "user://mods"
		Mods.found.clear()
		HornCatalog.unlist()


func _wipe(path: String) -> void:
	for sub in DirAccess.get_directories_at(path):
		_wipe(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _car(at := Vector3.ZERO, style := CarBodyBuilder.Style.SEDAN, audio := false) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.audio_enabled = audio
	car.position = at
	car.freeze = true
	spawn(car)
	return car


func _wav(seconds := 0.5, rate := 22050, channels := 1, bits := 16, coding := 1, level := 8000) -> PackedByteArray:
	var frames := roundi(seconds * rate)
	var data := PackedByteArray()
	data.resize(frames * channels * bits / 8)
	if bits == 16:
		for i in frames * channels:
			data.encode_s16(i * 2, level if (i / channels / 25) % 2 == 0 else -level)
	var buf := StreamPeerBuffer.new()
	buf.put_data("RIFF".to_ascii_buffer())
	buf.put_u32(36 + data.size())
	buf.put_data("WAVEfmt ".to_ascii_buffer())
	buf.put_u32(16)
	buf.put_u16(coding)
	buf.put_u16(channels)
	buf.put_u32(rate)
	buf.put_u32(rate * channels * bits / 8)
	buf.put_u16(channels * bits / 8)
	buf.put_u16(bits)
	buf.put_data("data".to_ascii_buffer())
	buf.put_u32(data.size())
	buf.put_data(data)
	return buf.data_array


func _mod(recipe: String, sound: PackedByteArray) -> Dictionary:
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER + "/Farm/horns")
	FileAccess.open(FOLDER + "/Farm/horns/goose.json", FileAccess.WRITE).store_string(recipe)
	if not sound.is_empty():
		FileAccess.open(FOLDER + "/Farm/horns/goose.wav", FileAccess.WRITE).store_buffer(sound)
	Mods.refresh([])
	return Mods.found[0]


# --- The button ---------------------------------------------------------------

func test_horn_action_has_a_key_and_a_button_nothing_else_uses() -> void:
	for event in InputMap.action_get_events("horn"):
		for action: String in InputScript.ACTIONS:
			assert_true(action == "horn" or not InputMap.action_get_events(action).any(func(e): return InputScript.describe(e) == InputScript.describe(event)),
				"%s does the horn and %s" % [InputScript.event_name(event), action])
	assert_true(InputScript.name_of("horn", true) != "-" and InputScript.name_of("horn", false) != "-", "no key or no button")


func test_horn_action_can_be_given_another_button() -> void:
	var bindings := {}
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_DPAD_LEFT
	InputScript.rebind(bindings, "horn", button)
	InputScript.apply_bindings(bindings)
	assert_true(button.is_action("horn"), "the new button doesn't do it")


func test_horn_action_leaves_a_button_the_player_gave_away_before() -> void:
	InputScript.apply_bindings({"handbrake": {"keyboard": {"key": KEY_H}}})
	assert_true(InputScript.name_of("horn", false) == "-", "H does both")
	assert_true(InputScript.name_of("horn", true) != "-", "the pad's went with it")


func test_horn_held_by_the_player_sounds_until_released() -> void:
	var car := _car()
	var driver := Node.new()
	driver.set_script(PLAYER_DRIVER)
	car.add_child(driver)
	Input.action_press("horn")
	await physics_frames(3)
	assert_true(car.is_honking(), "pressed, and nothing")
	Input.action_release("horn")
	await physics_frames(3)
	assert_true(not car.is_honking(), "still going")


# --- Which horn -----------------------------------------------------------------

func test_horn_catalog_ours_all_load_and_stay_in_their_sound() -> void:
	assert_true(HornCatalog.count() >= 6, "only %d" % HornCatalog.count())
	for number in HornCatalog.OURS.size():
		var sound := HornCatalog.stream(number)
		assert_true(sound != null, "%s has no sound" % HornCatalog.OURS[number])
		assert_true(sound.format == AudioStreamWAV.FORMAT_16_BITS, "%s isn't plain samples, so the loop's seam clicks" % HornCatalog.OURS[number])
		assert_true(sound.loop_mode == AudioStreamWAV.LOOP_FORWARD and sound.loop_begin < sound.loop_end and sound.loop_end <= HornCatalog.frames_of(sound),
			"%s repeats %d to %d of %d" % [HornCatalog.OURS[number], sound.loop_begin, sound.loop_end, HornCatalog.frames_of(sound)])


func test_horn_default_every_style_has_one_of_its_own() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		assert_true(HornCatalog.suits(HornCatalog.default_for(style), style), "nothing suits a %s" % CarBodyBuilder.STYLE_NAMES[style])
	assert_true(HornCatalog.default_for(CarBodyBuilder.Style.SEDAN) != HornCatalog.default_for(CarBodyBuilder.Style.HATCH), "a sedan beeps like a hatchback")


func test_horn_choice_travels_by_name_and_junk_is_the_cars_own() -> void:
	var look := {"style": 0, "color": 0, "name": "x", "horn": 4}
	assert_true(CarCatalog.unpack(CarCatalog.pack(look)).horn == 4, "arrived as %s" % CarCatalog.unpack(CarCatalog.pack(look)).horn)
	for junk in ["kazoo", 7, null, {"id": 3}, {"id": "a", "recipe": "{"}]:
		assert_true(HornCatalog.unpack(junk) == -1, "%s became a horn" % [junk])


func test_horn_choice_is_offered_and_kept_by_the_menu() -> void:
	var look: Dictionary = Net.local_look.duplicate()
	var menu = spawn(preload("res://scenes/menu/main_menu.tscn").instantiate())
	await tree.process_frame
	assert_true(menu._horn_option.item_count == HornCatalog.choices().size() + 1, "%d listed" % menu._horn_option.item_count)
	menu._horn_option.select(3)
	menu._horn_option.item_selected.emit(3)
	assert_true(Net.local_look.horn == 2, "picked %d" % Net.local_look.horn)
	Net.local_look = look


# --- Its sound ------------------------------------------------------------------

func test_horn_on_a_car_plays_while_held_and_then_stops() -> void:
	var car := _car(Vector3.ZERO, CarBodyBuilder.Style.SEDAN, true)
	var horn: CarHorn = car.get_node("Horn")
	assert_true(not horn.is_processing(), "works while nobody's on it")
	car.horn = true
	await physics_frames(4)
	assert_true(horn.playing, "silent")
	car.horn = false
	await physics_frames(60)
	assert_true(not horn.playing and not horn.is_processing(), "never stops")


func test_horn_behind_a_smashed_nose_is_flat_and_weak() -> void:
	assert_true(CarHorn.hurt(100.0) == 0.0 and CarHorn.hurt(0.0) == 1.0, "damage doesn't count")
	for i in 20:
		assert_true(CarHorn.pitch_of(1.0, i * 0.1) < 0.85, "in tune at %.1f s" % (i * 0.1))
		assert_true(CarHorn.pitch_of(0.0, i * 0.1) == 1.0, "a whole one wavers")


# --- Mods -----------------------------------------------------------------------

func test_horn_mod_good_one_is_offered_and_evened_out() -> void:
	var mod := _mod(GOOSE, _wav(0.5, 22050, 1, 16, 1, 1500))
	assert_true(mod.problems.is_empty() and mod.horns.size() == 1, "problems: %s" % [mod.problems])
	var number: int = mod.horns[0]
	assert_true(HornCatalog.choices().has(number), "not in the list")
	var sound := HornCatalog.stream(number)
	assert_true(sound != null and sound.loop_begin == 2205 and sound.loop_end == 8820, "repeats in the wrong place")
	assert_almost(CarHorn.trim_of(number), HornCatalog.LEVEL_DB - 20.0 * log(1500.0 / 32768.0) / log(10.0), "a quiet one isn't turned up", 0.2)


func test_horn_mod_example_has_one_that_sounds() -> void:
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)
	assert_true(Mods.add_example() == OK, "couldn't write the example")
	Mods.refresh([])
	var mod: Dictionary = Mods.found[0]
	assert_true(mod.problems.is_empty() and mod.horns.size() == 1, "%d horns, problems: %s" % [mod.horns.size(), mod.problems])
	assert_true(HornCatalog.stream(mod.horns[0]) != null, "it has no sound")
	assert_true(ModParcel.contents(mod.path).has("horns/goose.wav"), "the sound stays behind when it's passed on")


func test_horn_mod_bad_sounds_are_refused_with_a_reason() -> void:
	var cut := _wav()
	var bad := {
		"missing": PackedByteArray(),
		"isn't a .wav": "OggS and then a good deal more of something that is no wave file".to_ascii_buffer(),
		"broken": cut.slice(0, 44).slice(0, 36) + PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8]),
		"16-bit PCM": _wav(0.5, 22050, 1, 8),
		"PCM": _wav(0.5, 22050, 1, 16, 3),
		"mono or stereo": _wav(0.5, 22050, 6),
		"samples a second": _wav(0.5, 96000),
		"seconds long": _wav(9.0, 8000),
		"ends at": _wav(0.2),
		"too big": _wav(8.0, 48000, 2) + _wav(8.0, 48000, 2),
	}
	for reason: String in bad:
		var problems := PackedStringArray()
		var made := HornCatalog.read(JSON.parse_string(GOOSE), problems)
		assert_true(not HornCatalog.check_sound(made, bad[reason], problems) and "; ".join(problems).contains(reason) or reason == "missing", "%s: %s" % [reason, problems])
	var mod := _mod(GOOSE, PackedByteArray())
	assert_true("; ".join(mod.problems).contains("missing"), "says %s" % [mod.problems])


func test_horn_mod_bad_recipes_are_refused() -> void:
	for text: String in ['[]', '{"file": "a.wav"}', '{"name": "A"}', '{"name": "A", "file": "../a.wav"}', '{"name": "A", "file": "a.ogg"}',
			'{"name": "A", "file": "a.wav", "loop": [0.4, 0.1]}', '{"name": "A", "file": "a.wav", "loop": "all"}', '{"name": "A", "file": "a.wav", "once": 1}',
			'{"name": "A", "file": "a.wav", "once": true, "loop": [0, 1]}', '{"name": "A", "file": "a.wav", "release": 9}',
			'{"name": "A", "file": "a.wav", "sag": -1}', '{"name": "A", "file": "a.wav", "suits": ["tank"]}', '{"name": "A", "file": "a.wav", "volume": 99}']:
		var problems := PackedStringArray()
		assert_true(HornCatalog.admit("x/a", text, problems) == -1 and not problems.is_empty(), "%s got in" % text)


func test_horn_mod_others_dont_have_sounds_like_the_cars_own() -> void:
	var number := HornCatalog.unpack({"id": "Farm/goose", "recipe": GOOSE.replace("Goose", "Swan")})
	assert_true(number >= 0 and HornCatalog.stream(number) == null, "has a sound from nowhere")
	assert_true(HornCatalog.heard(number, CarBodyBuilder.Style.HATCH) == HornCatalog.default_for(CarBodyBuilder.Style.HATCH), "not the hatchback's own")


# --- Online ---------------------------------------------------------------------

func test_horn_in_an_input_reaches_the_hosts_car() -> void:
	var car := _car()
	var driver := Node.new()
	driver.set_script(NET_INPUT_DRIVER)
	driver.name = "NetInputDriver"
	driver.peer = 7
	car.add_child(driver)
	var net: Node = ROUND_NET.new()
	net.round_node = FakeRound.new([car])
	net._host_receive_input(7, PackedByteArray([5, 1, 0, 0, 0, 0, ROUND_NET.HORN_BIT, 100, 0]))
	await physics_frames(2)
	assert_true(car.is_honking(), "the host's car is silent")
	net._host_receive_input(7, PackedByteArray([5, 2, 0, 0, 0, 0, 0, 100, 0]))
	await physics_frames(2)
	assert_true(not car.is_honking(), "the host's car goes on")
	net.round_node.free()
	net.free()


func test_horn_in_a_snapshot_reaches_the_others_and_leaves_the_rest() -> void:
	var car := _car()
	var there := _car(Vector3(0, 0, 20))
	assert_true(ROUND_NET.horn_bit(car) == 0, "packed as honking while quiet")
	car.horn = true
	var bits: int = 1 | 2 | 4 | 8 | 16 | 32 | ROUND_NET.horn_bit(car)
	assert_true(bits == 127, "shares a bit with something else, or doesn't fit: %d" % bits)
	ROUND_NET.hear_horn(there, bits)
	assert_true(there.is_honking(), "silent over there")
	ROUND_NET.hear_horn(there, bits & ~ROUND_NET.HORN_BIT)
	assert_true(not there.is_honking(), "goes on over there")


# --- Bots -----------------------------------------------------------------------

func test_horn_bot_honks_only_at_who_stands_in_its_way() -> void:
	var bot := _car()
	bot.set_driver_input(1.0, 0.0, 0.0, false)
	var ahead := _car(Vector3(0, 0, -5.5))
	var behind := _car(Vector3(0, 0, 5.5))
	assert_true(BotHorns.wants_to(bot, [bot, ahead]), "puts up with it")
	assert_true(not BotHorns.wants_to(bot, [bot, behind]), "honks at who's behind")
	bot.set_driver_input(0.0, 0.0, 0.0, false)
	assert_true(not BotHorns.wants_to(bot, [bot, ahead]), "honks without wanting to go")


func test_horn_bots_honk_one_at_a_time_and_then_rest() -> void:
	var horns := BotHorns.new()
	for i in 4:
		var bot := _car(Vector3(i * 20.0, 0, 0))
		bot.set_driver_input(1.0, 0.0, 0.0, false)
		horns._bots.append(bot)
		horns.cars.append_array([bot, _car(Vector3(i * 20.0, 0, -5.5))])
	spawn(horns)
	horns.set_physics_process(false)
	var most := 0
	var ticks := 0
	for i in 60 * 60:
		horns._physics_process(1.0 / 60.0)
		var now := horns._bots.filter(func(bot): return bot.horn).size()
		most = maxi(most, now)
		ticks += now
	assert_true(most == 1, "%d at once" % most)
	assert_true(ticks / 60.0 < 9.0, "%.1f s of a minute" % (ticks / 60.0))


# --- The arm out of the window -----------------------------------------------------

func test_gesture_nearest_car_is_picked_and_kept_unless_another_is_much_nearer() -> void:
	var me := _car()
	var near := _car(Vector3(-6, 0, 0))
	var far := _car(Vector3(8, 0, 0))
	assert_true(WindowGesture.nearest(me, [me, far, near], null) == near, "not the nearest")
	assert_true(WindowGesture.nearest(me, [me, far, near], far) == far, "dithers between two")
	far.position.x = 20.0
	assert_true(WindowGesture.nearest(me, [me, far, near], far) == near, "stuck on one far off")
	assert_true(WindowGesture.nearest(me, [me], null) == null, "found somebody alone")


func test_gesture_direction_is_in_the_cars_own_axes() -> void:
	var me := _car()
	me.rotation.y = PI * 0.5  # nose to -X
	var other := _car(Vector3(-10, 0, 0))
	assert_true(WindowGesture.direction(me, other).distance_to(Vector3.FORWARD) < 0.01, "points %s" % WindowGesture.direction(me, other))


func test_gesture_only_without_glass_in_the_window() -> void:
	var car := _car()
	_car(Vector3(-5, 0, 0))
	car.side_glass = true
	car.horn = true
	assert_true(not car.get_node("WindowGesture").is_processing(), "an arm through the glass")
	car.horn = false
	car.side_glass = false
	car.horn = true
	assert_true(car.get_node("WindowGesture").is_processing(), "no arm out of an open window")


func test_gesture_goes_out_and_comes_back() -> void:
	for photoreal in [false, true]:
		PhotorealCar.forced = photoreal
		var car := _car()
		_car(Vector3(-5, 0, 0))
		PhotorealCar.forced = false
		var gesture: WindowGesture = car.get_node("WindowGesture")
		gesture.set_process(false)
		car.horn = true
		gesture.set_process(false)
		for i in 60:
			gesture._process(1.0 / 60.0)
		var driver: Driver = gesture.driver()
		assert_true(gesture._out == 1.0 and driver._arm.visible, "never came out")
		assert_true(driver.figures[0].get_instance_shader_parameter("arm_away").w == 1.0, "three arms")
		car.horn = false
		for i in 120:
			gesture._process(1.0 / 60.0)
		assert_true(gesture._out == 0.0 and not driver._arm.visible, "never went back")
		assert_true(driver.figures[0].get_instance_shader_parameter("arm_away").w == 0.0, "one arm")


func test_gesture_arm_keeps_its_length_and_gets_out_over_the_door() -> void:
	var made := WindowArm.sculpt({"skin": 0}, Vector3(0.0, 0.36, -0.45))
	var built: Dictionary = made[2]
	var window := {"sill": 0.3, "side": 0.5}
	for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
		for step in 11:
			var at := WindowArm.joints(built, window, way, step / 10.0)
			assert_almost(at.shoulder.distance_to(at.elbow), built.shoulder.distance_to(built.elbow), "upper arm stretches to %s at %d" % [way, step], 0.005)
			assert_almost(at.elbow.distance_to(at.wrist), built.elbow.distance_to(built.wrist), "forearm stretches to %s at %d" % [way, step], 0.005)
		var out := WindowArm.joints(built, window, way, 1.0)
		assert_true(out.wrist.x < -window.side and out.wrist.y > window.sill, "the hand's at %s, still inside" % out.wrist)
