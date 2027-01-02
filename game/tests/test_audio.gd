# SPDX-License-Identifier: GPL-3.0-or-later
# Recorded sound effects, per-car engine voices, impact layering and the
# grandstand's reactions.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


## The parts of a round the crowd reads.
class FakeRound:
	extends Node
	enum Phase { WAITING, COUNTDOWN, RACING }
	enum Contest { HILL, RACE, DERBY, ARCADE }
	var contest := Contest.HILL
	var phase := Phase.RACING
	var cars: Array[Car] = []
	var holding := false
	var progress := 0.0

	func is_holding(_id: int) -> bool:
		return holding

	func hold_progress(_id: int) -> float:
		return progress

	func is_finished() -> bool:
		return false


func _car(style: int, audio := false) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = "AudioTest"
	car.body_style = style
	car.number = 5
	car.audio_enabled = audio
	tree.root.add_child(car)
	return car


func _playing(audio: CarAudio) -> int:
	return audio._impacts.filter(func(p): return p.stream != null).size()


func test_sound_bank_every_file_loads_and_only_loops_repeat() -> void:
	# Arrange / Act / Assert
	for kind in SoundBank.TAKES:
		for i in SoundBank.TAKES[kind]:
			var one_shot := SoundBank.take(kind, i)
			assert_true(one_shot != null and one_shot.get_length() > 0.2, "%s %d is missing" % [kind, i])
			if one_shot is AudioStreamWAV:
				assert_true(one_shot.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s must not loop" % kind)
	for kind in ["roll_dirt", "slide_dirt", "gravel_spray", "squeal_1", "squeal_2", "squeal_3", "scrape_metal", "roll_steel", "roll_asphalt", "roll_snow", "rattle", "steam", "wind"]:
		var wav := SoundBank.loop(kind) as AudioStreamWAV
		assert_true(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end > wav.mix_rate, "%s must loop" % kind)
	for kind in ["crowd_murmur", "crowd_excited"]:
		assert_true((SoundBank.loop(kind) as AudioStreamOggVorbis).loop, "%s must loop" % kind)


func test_sound_bank_one_file_as_a_loop_and_as_a_single_keeps_both() -> void:
	# Act
	var once := SoundBank.single("squeal_1") as AudioStreamWAV
	var looped := SoundBank.loop("squeal_1") as AudioStreamWAV

	# Assert
	assert_true(once.loop_mode == AudioStreamWAV.LOOP_DISABLED, "a one-shot squeals on for ever")
	assert_true(looped.loop_mode == AudioStreamWAV.LOOP_FORWARD, "a sliding car falls silent")


func test_sound_bank_random_take_never_repeats_back_to_back() -> void:
	# Arrange
	var previous := SoundBank.any("crowd_gasp")

	# Act / Assert
	for i in 12:
		var next := SoundBank.any("crowd_gasp")
		assert_true(next != previous, "the same take played twice running")
		previous = next


func test_engine_voices_follow_body_style_and_repeat_per_seed() -> void:
	# Arrange / Act
	var hatch := CarAudio.voice_for(CarBodyBuilder.Style.HATCH, false, 7)
	var truck := CarAudio.voice_for(CarBodyBuilder.Style.SEDAN, true, 7)
	var a := CarAudio.voice_for(CarBodyBuilder.Style.SEDAN, false, 11)
	var b := CarAudio.voice_for(CarBodyBuilder.Style.SEDAN, false, 11)
	var c := CarAudio.voice_for(CarBodyBuilder.Style.SEDAN, false, 12)

	# Assert
	assert_true(hatch.cylinders == 4, "hatches run four-cylinder engines")
	assert_true(truck.cylinders == 8 and truck.muffler_hz < 700.0 and truck.gearing < 1.0, "the truck has a big, mellow V8")
	assert_true(a.voice_seed == b.voice_seed and a.muffler_hz == b.muffler_hz, "same seed, same engine")
	assert_true(a.voice_seed != c.voice_seed, "different cars, different engines")


func test_car_engine_sound_tracks_engine_rpm() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.MUSCLE)
	car.freeze = true
	var audio := CarAudio.new()
	audio.engine_sound = CarAudio.voice_for(CarBodyBuilder.Style.MUSCLE, false, 3)
	car.add_child(audio)

	# Act
	for i in 3:  # it's updated every other frame
		await tree.process_frame

	# Assert
	assert_true(audio.engine_sound.get_rpm() > 100.0, "engine sound rpm %f" % audio.engine_sound.get_rpm())
	car.free()


func test_impact_kind_gets_heavier_with_the_impulse() -> void:
	assert_true(CarAudio.impact_kind(900.0) == "", "a brush is only a scrape")
	assert_true(CarAudio.impact_kind(2000.0) == "crash_light", "a knock")
	assert_true(CarAudio.impact_kind(5000.0) == "crash_medium", "a crash")
	assert_true(CarAudio.impact_kind(30000.0) == "crash_heavy", "a wreck")


func test_impact_loudness_and_depth_scale_with_the_impulse() -> void:
	# Arrange
	var steps := [1200.0, 2500.0, 5000.0, 9000.0, 16000.0]

	# Act / Assert
	for i in range(1, steps.size()):
		assert_true(CarAudio.impact_db(steps[i]) > CarAudio.impact_db(steps[i - 1]) + 4.0, "%d N s should be clearly louder than %d" % [steps[i], steps[i - 1]])
		assert_true(CarAudio.impact_pitch(steps[i]) < CarAudio.impact_pitch(steps[i - 1]), "%d N s should be deeper" % steps[i])
	assert_true(CarAudio.impact_db(steps[-1]) - CarAudio.impact_db(steps[0]) > 20.0, "a wreck should dwarf a knock")


func test_impacts_sustained_contact_scrapes_instead_of_banging() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SEDAN, true)
	var audio := car.get_node("Audio") as CarAudio
	car.linear_velocity = Vector3(0, 0, -10)

	# Act: one contact reported three times in a row.
	for i in 3:
		car.impacted.emit(Vector3.ZERO, Vector3.RIGHT, 7000.0, 0.0)

	# Assert
	assert_true(_playing(audio) == 1, "%d bangs for one contact" % _playing(audio))
	assert_true(audio._scraping > 0.5, "grinding contact should scrape")
	car.free()


func test_impacts_harder_second_hit_overlaps_the_first() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SEDAN, true)
	var audio := car.get_node("Audio") as CarAudio

	# Act
	car.impacted.emit(Vector3.ZERO, Vector3.RIGHT, 2000.0, 0.0)
	car.impacted.emit(Vector3.ZERO, Vector3.RIGHT, 5000.0, 0.0)

	# Assert
	assert_true(_playing(audio) == 2, "the second, harder hit must be heard as well")
	car.free()


func test_crowd_cheers_boarding_and_gasps_when_a_leader_falls() -> void:
	# Arrange
	var round_node := FakeRound.new()
	tree.root.add_child(round_node)
	var crowd := CrowdAudio.new()
	round_node.add_child(crowd)
	var seats: Array[Vector3] = [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT]
	round_node.cars.append(_car(CarBodyBuilder.Style.SEDAN))
	crowd.setup(round_node, seats)
	crowd._process(0.1)
	var before := crowd.excitement

	# Act: a car climbs aboard, gets most of the way, then is knocked off.
	round_node.holding = true
	crowd._process(3.0)
	var boarded := crowd.excitement
	round_node.progress = 0.8
	crowd._process(3.0)
	round_node.holding = false
	var voice := crowd._voices[crowd._next_voice]
	crowd._process(3.0)

	# Assert
	assert_true(before > 0.0, "the start should get a cheer")
	assert_true(boarded > 0.2, "boarding should lift the crowd")
	assert_true(voice.stream in [SoundBank.take("crowd_gasp", 0), SoundBank.take("crowd_gasp", 1)], "losing a leader gets a gasp")
	round_node.cars[0].free()
	round_node.free()


func test_settings_builds_a_bus_for_each_kind_of_sound() -> void:
	for bus in ["Engines", "Pack", "Effects", "Mechanical", "Impacts", "Crowd"]:
		assert_true(AudioServer.get_bus_index(bus) > 0, "missing bus %s" % bus)
		assert_true(AudioServer.get_bus_send(AudioServer.get_bus_index(bus)) == &"Master", "%s goes nowhere" % bus)


func test_followed_engine_leads_and_far_cars_are_turned_down() -> void:
	# Arrange: a camera following the first of five cars in a line.
	var camera := Camera3D.new()
	camera.set_script(load("res://scripts/camera/chase_camera.gd"))
	tree.root.add_child(camera)
	camera.make_current()
	var cars: Array[Car] = []
	for i in 5:
		var car := _car(CarBodyBuilder.Style.SEDAN, true)
		car.freeze = true
		car.global_position = Vector3(0, 0, -10.0 * i)
		cars.append(car)
	camera.target = cars[0]
	CarAudio._ranked_msec = -10000

	# Act
	for i in 3:
		await tree.process_frame

	# Assert
	var audio: Array = cars.map(func(c): return c.get_node("Audio"))
	assert_true(audio[0]._engine.bus == &"Engines", "the followed car leads")
	assert_true(audio[1]._engine.bus == &"Pack", "others go to the pack")
	assert_true(audio[1]._pack_db > audio[4]._pack_db, "the far car should be quieter than the near one")
	for car in cars:
		car.free()
	camera.free()


func test_crowd_sits_far_below_the_followed_engine() -> void:
	var trim: Dictionary = tree.root.get_node("Settings").BUS_TRIM

	assert_true(trim[&"Crowd"] <= trim[&"Engines"] - 12.0, "the crowd is mixed at %.0f dB" % trim[&"Crowd"])


func test_slides_grow_with_the_speed_the_rubber_is_dragged() -> void:
	assert_true(CarAudio.slide_level(0.0) == 0.0, "a rolling tyre doesn't slide")
	assert_true(CarAudio.slide_level(2.0) < CarAudio.slide_level(6.0), "faster should be louder")
	assert_true(CarAudio.slide_level(100.0) == 1.0, "it should top out")


func test_starting_up_cranks_then_flares_then_idles() -> void:
	# Arrange
	var idle := 750.0

	# Act
	var cranking := CarAudio._starting_rpm(0.3, idle)
	var flare := CarAudio._starting_rpm(CarAudio.CRANK_SECONDS + 0.05, idle)
	var settled := CarAudio._starting_rpm(CarAudio.CRANK_SECONDS + CarAudio.FLARE_SECONDS, idle)

	# Assert
	assert_true(CarAudio._starting_rpm(-0.5, idle) == 0.0, "silent before the key is turned")
	assert_true(cranking < 300.0 and flare > 1200.0, "cranks at %.0f, flares to %.0f" % [cranking, flare])
	assert_true(is_equal_approx(settled, idle), "settles at %.0f" % settled)


func test_far_cars_in_a_big_field_run_no_engine_sound() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SEDAN, true)
	car.freeze = true
	var audio: CarAudio = car.get_node("Audio")
	audio._rank = CarAudio.ENGINES_HEARD

	# Act: long enough to fade out.
	for i in 40:
		audio._update_engine(0.1, false)
		audio._rank = CarAudio.ENGINES_HEARD

	# Assert
	assert_true(not audio._engine.playing, "still playing at %.0f dB" % audio._engine.volume_db)
	car.free()
