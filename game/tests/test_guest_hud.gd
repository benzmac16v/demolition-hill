# SPDX-License-Identifier: GPL-3.0-or-later
# What a guest in an online game sees of their own car, which the host looks
# after: one round as the host, then the same as a guest, fed what it sent.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const GUEST := 7  # peer
const ID := 1     # the guest's car
const HEALTH := [20, 90, 50, 100, 64, 7, 100, 100, 100, 100]


func _round(mode: int, contest := HILL.Contest.DERBY) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	# With nobody connected, whoever is peer 1 is the one playing here.
	var peers := [1, GUEST] if mode == HILL.Mode.HOST else [GUEST, 1]
	var cars := peers.map(func(peer): return {"kind": "human", "peer": peer, "name": "P%d" % peer, "style": 0})
	Game.round_config = TrackCatalog.pack({"contest": contest, "mode": mode, "seed": 5, "round": 3, "layout": 0, "cars": cars})
	spawn(round_node)
	Game.round_config = {}
	return round_node


## A snapshot of a round on the host where the guest's car has `health`, after
## `prepare` has been at that car.
func _from_host(health: Array, prepare := Callable()) -> PackedByteArray:
	var host := _round(HILL.Mode.HOST)
	await physics_frames(2)
	if prepare.is_valid():
		await prepare.call(host.cars[ID])
	host.cars[ID].set_damage_state(PackedByteArray(health))
	var packet: PackedByteArray = host.net._snapshot_for(GUEST, host.net._common_state(true))
	host.free()
	return packet


func test_guest_sees_the_health_the_host_gives_their_car() -> void:
	# Arrange
	var packet := await _from_host(HEALTH)
	var guest := _round(HILL.Mode.CLIENT)
	await physics_frames(2)
	var hud: Node = guest.get_node("Hud")
	assert_true(guest.player_id == ID and hud.car == guest.cars[ID], "not the guest's own car")

	# Act
	guest.net._client_receive_snapshot(packet)
	await tree.process_frame
	await tree.process_frame

	# Assert
	# Engine, radiator, front, rear, left, right.
	assert_true(hud.health_shown() == [64, 7, 20, 90, 50, 100], "shows %s" % [hud.health_shown()])
	guest.free()


func test_guest_ignores_health_cut_short_on_the_way() -> void:
	# Arrange
	var packet := await _from_host(HEALTH)
	var guest := _round(HILL.Mode.CLIENT)
	await physics_frames(2)

	# Act
	for size in range(0, packet.size(), 7):
		guest.net._client_receive_snapshot(packet.slice(0, size))

	# Assert
	assert_true(guest.net.snapshots_received == 0, "took a broken snapshot")
	assert_almost(guest.player.get_zone_health(Car.Zone.ENGINE), 100.0, "engine")
	guest.free()


func test_car_without_damage_shows_no_health_panel() -> void:
	# Arrange
	var hud := preload("res://scripts/ui/hud.gd")
	var car: Car = preload("res://scenes/vehicles/sedan.tscn").instantiate()

	# Act / Assert
	assert_true(hud.shows_damage(car), "a car that gets hurt")
	car.damage_enabled = false
	assert_true(not hud.shows_damage(car), "a car that can't be hurt")
	car.show_damage = true
	assert_true(hud.shows_damage(car), "a car the host looks after")
	car.free()
