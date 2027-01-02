# SPDX-License-Identifier: GPL-3.0-or-later
# The horn: pressing it, which one sounds and telling others.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const InputScript := preload("res://scripts/autoload/input_setup.gd")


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


func _car(at := Vector3.ZERO, style := CarBodyBuilder.Style.SEDAN, audio := false) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.audio_enabled = audio
	car.position = at
	car.freeze = true
	spawn(car)
	return car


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
	net._host_receive_input(7, PackedByteArray([5, 1, 0, 0, 0, 0, ROUND_NET.HORN_BIT, 100]))
	await physics_frames(2)
	assert_true(car.is_honking(), "the host's car is silent")
	net._host_receive_input(7, PackedByteArray([5, 2, 0, 0, 0, 0, 0, 100]))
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
