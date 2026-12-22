# SPDX-License-Identifier: GPL-3.0-or-later
# Integration tests: truck + trailer rig, boarding, riding and a full round.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const CHASER_DRIVER := preload("res://scripts/vehicle/chaser_driver.gd")
const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const TICKS_PER_SECOND := 120
const SURFACE_PACKED_DIRT := 1


func _flat_ground() -> StaticBody3D:
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.set_meta("dh_surface", SURFACE_PACKED_DIRT)
	var shape := BoxShape3D.new()
	shape.size = Vector3(2000.0, 2.0, 2000.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	ground.add_child(collider)
	spawn(ground)
	return ground


func _rig() -> TruckRig:
	var holder := Node3D.new()
	spawn(holder)
	return TruckRig.spawn(holder, Transform3D.IDENTITY, 0.1)


func _sedan_on_deck(rig: TruckRig, deck_z: float) -> DHVehicle:
	var car: DHVehicle = SEDAN.instantiate()
	# Place before entering the tree so the first physics step isn't inside the rig.
	car.transform = rig.trailer.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, rig.trailer.deck_top() + 0.75, deck_z))
	spawn(car)
	return car


func _hold_truck(rig: TruckRig) -> void:
	rig.truck.set_driver_input(0.0, 1.0, 0.0, true)


func _hitch_gap(rig: TruckRig) -> float:
	var truck_hitch: Vector3 = (rig.truck.get_node("Hitch") as Marker3D).global_position
	var trailer_hitch: Vector3 = rig.trailer.global_transform * rig.trailer.hitch_local()
	return truck_hitch.distance_to(trailer_hitch)


func test_rig_settles_hitched_with_trailer_on_four_wheels() -> void:
	# Arrange
	_flat_ground()
	var rig := _rig()

	# Act
	for i in 2 * TICKS_PER_SECOND:
		_hold_truck(rig)
		await tree.physics_frame

	# Assert
	assert_true(_hitch_gap(rig) < 0.15, "hitch points separated by %.2f m" % _hitch_gap(rig))
	for i in 4:
		assert_true(rig.trailer.is_wheel_in_contact(i), "trailer wheel %d should touch the ground" % i)
	assert_true(absf(rig.hitch_angle()) < 3.0, "parked rig should be straight, hitch angle %.1f" % rig.hitch_angle())


func test_fully_loaded_trailer_keeps_ramp_off_the_ground() -> void:
	# Arrange: two cars parked on the deck, the trailer squatting under them.
	_flat_ground()
	var rig := _rig()
	_sedan_on_deck(rig, -2.8)
	_sedan_on_deck(rig, 2.6)
	rig.trailer.contact_monitor = true
	rig.trailer.max_contacts_reported = 8

	# Act
	for i in 3 * TICKS_PER_SECOND:
		_hold_truck(rig)
		await tree.physics_frame

	# Assert: the trailer body touches nothing but its own riders (wheels are casts).
	for body in rig.trailer.get_colliding_bodies():
		assert_true(body is DHVehicle, "trailer body is dragging on %s" % body.name)


func test_chaser_bot_drives_up_the_ramp_onto_a_towed_trailer() -> void:
	# Arrange: rig cruising straight down -Z, bot well behind it.
	_flat_ground()
	var rig := _rig()
	var bot: DHVehicle = SEDAN.instantiate()
	var tail_z := rig.trailer.global_position.z + rig.trailer.deck_length * 0.5 + rig.trailer.ramp_length
	bot.position = Vector3(0.0, 0.8, tail_z + 15.0)
	spawn(bot)
	var chaser := Node.new()
	chaser.set_script(CHASER_DRIVER)
	chaser.truck = rig.truck
	chaser.trailer = rig.trailer
	bot.add_child(chaser)

	# Act: truck holds ~7 m/s on a straight line for up to 25 s.
	var boarded := false
	for i in 25 * TICKS_PER_SECOND:
		var speed := rig.truck.get_forward_speed()
		rig.truck.set_driver_input(clampf(0.3 + (7.0 - speed) * 0.3, 0.0, 1.0), 0.0, -rig.truck.global_position.x * 0.05, false)
		await tree.physics_frame
		if rig.trailer.carries(bot) and i % 60 == 0:
			boarded = true
			break

	# Assert
	assert_true(boarded, "bot never got onto the trailer (state %s)" % chaser.state)


func test_rig_reset_carries_riders_with_the_trailer() -> void:
	# Arrange
	_flat_ground()
	var rig := _rig()
	var rider := _sedan_on_deck(rig, -2.8)
	for i in 2 * TICKS_PER_SECOND:
		_hold_truck(rig)
		await tree.physics_frame
	assert_true(rig.trailer.carries(rider), "precondition: rider should be on the deck")

	# Act: recover the rig 40 m away, turned 90 degrees.
	var target := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(40.0, 0.0, 0.0))
	rig.reset_to(target, [rider])
	for i in 2 * TICKS_PER_SECOND:
		_hold_truck(rig)
		await tree.physics_frame

	# Assert
	assert_true(rig.truck.global_position.distance_to(target.origin) < 2.0, "truck not at the recovery point")
	assert_true(rig.trailer.carries(rider), "rider was left behind by the recovery")


func test_bot_only_round_reaches_an_end() -> void:
	# Arrange: the real round with three chaser bots. The idle player isn't a
	# contestant: parked and alive it could never board, and the rules wait
	# for the last car alive to win, so it starts wrecked.
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.round_seed = 11
	spawn(round_node)
	var idle: Car = round_node.player
	var wrecked := PackedByteArray()
	wrecked.resize(idle.get_damage_state().size())
	idle.set_damage_state(wrecked)

	# Act: up to eight minutes of game time. Rounds have no time limit and
	# their length shifts with physics contact order (which depends on how
	# many bodies earlier tests created).
	for i in 480 * TICKS_PER_SECOND:
		await tree.physics_frame
		if round_node.rules.is_finished():
			break

	# Assert: a bot won, or every bot was wrecked first (a no-winner round).
	var rules: DHHillRules = round_node.rules
	assert_true(rules.is_finished(), "round did not finish in 8 minutes")
	var bots_alive := 0
	for car in round_node.cars:
		if car != idle and car.is_alive():
			bots_alive += 1
	assert_true(rules.get_winner() > 0 or bots_alive == 0,
		"round ended with %d bots alive and no winner" % bots_alive)


func test_braking_on_a_parked_trailer_holds_instead_of_reversing() -> void:
	# Arrange: a car on the deck of a stopped rig, holding the brake.
	_flat_ground()
	var rig := _rig()
	var car := _sedan_on_deck(rig, 2.6)

	# Act: long enough for the brake to select reverse on solid ground.
	for i in 4 * TICKS_PER_SECOND:
		_hold_truck(rig)
		car.set_driver_input(0.0, 1.0, 0.0, false)
		await tree.physics_frame

	# Assert
	var local: Vector3 = rig.trailer.global_transform.affine_inverse() * car.global_position
	assert_true(car.get_gear() >= 0, "brake selected reverse on the trailer (gear %d)" % car.get_gear())
	assert_true(absf(local.z - 2.6) < 0.3, "car crept %.2f m along the deck" % (local.z - 2.6))
