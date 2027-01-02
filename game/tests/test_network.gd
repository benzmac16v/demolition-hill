# SPDX-License-Identifier: GPL-3.0-or-later
# Unit tests for network-facing code: everything that parses data from peers.
extends "res://tests/test_base.gd"

const NET_SESSION := preload("res://scripts/net/net_session.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const GAME := preload("res://scripts/autoload/game.gd")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func test_sequence_comparison_handles_wraparound() -> void:
	# Arrange / Act / Assert
	assert_true(NET_INPUT_DRIVER.is_newer(5, 4), "5 is newer than 4")
	assert_true(NET_INPUT_DRIVER.is_newer(2, 65530), "2 is newer than 65530 after wrapping")
	assert_true(not NET_INPUT_DRIVER.is_newer(65530, 2), "65530 is older than 2 after wrapping")
	assert_true(not NET_INPUT_DRIVER.is_newer(7, 7), "a duplicate is not newer")


func test_sanitize_name_strips_control_characters_and_limits_length() -> void:
	# Arrange
	var hostile := "  Bad\u0000Name\nWith\tControls and a very long tail  "

	# Act
	var clean := NET_SESSION.sanitize_name(hostile)

	# Assert
	assert_true(clean.length() <= NET_SESSION.MAX_NAME_LENGTH, "name too long: %d" % clean.length())
	for c in clean:
		assert_true(c.unicode_at(0) >= 32, "control character survived")
	assert_true(NET_SESSION.sanitize_name("   ") == "Driver", "blank names get a default")


func test_round_start_validation_rejects_malformed_payloads() -> void:
	# Arrange
	var too_many := []
	for i in 40:
		too_many.append({"kind": "bot", "peer": 0, "name": "x", "paint": Color.RED})

	# Act / Assert
	assert_true(GAME._validated_cars("not an array").is_empty(), "string accepted")
	assert_true(GAME._validated_cars([]).is_empty(), "empty list accepted")
	assert_true(GAME._validated_cars(too_many).is_empty(), "40 cars accepted")
	assert_true(GAME._validated_cars([{"kind": "tank", "peer": 1}]).is_empty(), "unknown kind accepted")
	assert_true(GAME._validated_cars([42]).is_empty(), "non-dictionary entry accepted")


func test_round_start_validation_coerces_fields() -> void:
	# Arrange
	var raw := [{"kind": "human", "peer": "7", "name": "Joe\u0007", "paint": "red"}]

	# Act
	var cars := GAME._validated_cars(raw)

	# Assert
	assert_true(cars.size() == 1, "one valid car expected")
	assert_true(cars[0].peer == 7 and typeof(cars[0].peer) == TYPE_INT, "peer not an int")
	assert_true(cars[0].paint == Color.WHITE, "non-colour paint should fall back to white")
	assert_true(cars[0].name == "Joe", "name not sanitised: %s" % cars[0].name)


func test_snapshot_codec_round_trips_from_script() -> void:
	# Arrange
	var q := Quaternion(Vector3.UP, 1.1)
	var positions := PackedVector3Array([Vector3(10.5, 0.8, -40.25)])
	var rotations := PackedFloat32Array([q.x, q.y, q.z, q.w])
	var linear := PackedVector3Array([Vector3(1, 0, -11)])
	var angular := PackedVector3Array([Vector3(0, 0.3, 0)])
	var extras := PackedByteArray([1, 2, 3, 4, 5, 6])

	# Act
	var bytes := DHSnapshotCodec.encode(positions, rotations, linear, angular, extras)
	var decoded := DHSnapshotCodec.decode(bytes)

	# Assert
	assert_true(bytes.size() == 1 + DHSnapshotCodec.body_size(), "unexpected size %d" % bytes.size())
	assert_true((decoded.positions[0] as Vector3).distance_to(positions[0]) < 0.01, "position drifted")
	assert_true(decoded.extras == extras, "extras changed")


func test_snapshot_codec_rejects_garbage() -> void:
	# Arrange
	var garbage := PackedByteArray([3, 1, 2, 3])

	# Act
	var decoded := DHSnapshotCodec.decode(garbage)

	# Assert
	assert_true(decoded.is_empty(), "garbage decoded")


func test_input_driver_ignores_out_of_order_inputs() -> void:
	# Arrange
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var driver := Node.new()
	driver.set_script(NET_INPUT_DRIVER)
	car.add_child(driver)

	# Act: seq 10 arrives, then a late seq 9.
	driver.receive(10, 1.0, 0.0, 0.0, false, false)
	driver.receive(9, 0.0, 1.0, 0.0, false, false)

	# Assert
	assert_true(driver.last_seq == 10, "late input replaced a newer one")


func test_snapshot_clock_recovers_after_the_host_stutters() -> void:
	# Arrange: steady snapshots, 20 ms away.
	var clock := SnapshotClock.new()
	var now := 1000.0
	var host_tick := 0
	for i in 60:
		host_tick += 4
		now += 4 * SnapshotClock.TICK_MS
		clock.add(host_tick, now + 20.0)

	# Act: the host freezes for two seconds, then runs on, two seconds behind.
	now += 2000.0
	for i in 15:
		host_tick += 4
		now += 4 * SnapshotClock.TICK_MS
		clock.add(host_tick, now + 20.0)

	# Assert
	assert_almost(clock.estimate(now + 20.0), host_tick, "clock stuck on the old timeline", 0.5)


func test_snapshot_clock_runs_evenly_when_steps_share_a_frame() -> void:
	# Arrange
	var clock := SnapshotClock.new()
	clock.add(1000, 5000.0)
	var last := clock.advance(5000.0)

	# Act: four physics steps per frame, all reading the same wall clock.
	var uneven := 0.0
	for step in 400:
		var frame_time := 5000.0 + float(step / 4 * 4) * SnapshotClock.TICK_MS
		var tick := clock.advance(frame_time)
		uneven = maxf(uneven, absf(tick - last - 1.0))
		last = tick

	# Assert
	assert_true(uneven <= SnapshotClock.MAX_NUDGE + 1e-6, "steps uneven by %.2f ticks" % uneven)


func test_carried_position_follows_a_bend() -> void:
	# Arrange: 12 m/s round a bend at 0.5 rad/s, facing -Z and turning left.
	var speed := 12.0
	var turn := 0.5
	var ahead := 0.2
	var radius := speed / turn

	# Act
	var pos := ROUND_NET.carry_position(Vector3.ZERO, Vector3(0, 0, -speed), Vector3(0, turn, 0), ahead)

	# Assert
	var angle := turn * ahead
	var exact := Vector3(-radius * (1.0 - cos(angle)), 0, -radius * sin(angle))
	assert_true(pos.distance_to(exact) < 0.02, "off the bend by %.3f m" % pos.distance_to(exact))


func test_input_from_the_last_round_is_ignored() -> void:
	# Arrange: round 5 on the host, with peer 7 driving car 0.
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var driver := Node.new()
	driver.set_script(NET_INPUT_DRIVER)
	driver.name = "NetInputDriver"
	driver.peer = 7
	car.add_child(driver)
	var net: Node = ROUND_NET.new()
	var round_node := FakeRound.new([car], 5)
	net.round_node = round_node

	# Act: a leftover of round 4 with a high sequence, then the new round's first.
	net._host_receive_input(7, PackedByteArray([4, 0x88, 0x13, 255, 0, 0, 0, 100, 0]))
	var ready_early: bool = net._ready_peers.has(7)
	net._host_receive_input(7, PackedByteArray([5, 1, 0, 255, 0, 0, 0, 2, 0]))

	# Assert
	assert_true(not ready_early, "an old packet marked the player as loaded")
	assert_true(driver.last_seq == 1, "the new round's input was dropped (seq %d)" % driver.last_seq)
	await physics_frames(2)
	assert_true(car.get_gear_request() == 2, "a manual driver's gear got lost (%d)" % car.get_gear_request())
	assert_true(car.get_driving_help(), "help went off by itself")
	net._host_receive_input(7, PackedByteArray([5, 2, 0, 255, 0, 0, 4, 2, 0]))
	await physics_frames(2)
	assert_true(not car.get_driving_help(), "a player without driving help got it anyway")
	net.free()
	round_node.free()


func test_rear_axle_steering_reaches_the_host() -> void:
	# Arrange
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var driver := Node.new()
	driver.set_script(NET_INPUT_DRIVER)
	driver.name = "NetInputDriver"
	driver.peer = 7
	car.add_child(driver)
	var net: Node = ROUND_NET.new()
	var round_node := FakeRound.new([car], 5)
	net.round_node = round_node

	# Act: half left at the rear, by hand, then automatic.
	net._host_receive_input(7, PackedByteArray([5, 1, 0, 0, 0, 0, 0, 2, 256 - 64]))
	await physics_frames(2)
	var by_hand: float = car.get_rear_steer()
	var was_automatic: bool = car.get_auto_rear_steer()
	net._host_receive_input(7, PackedByteArray([5, 2, 0, 0, 0, 0, 128, 2, 0]))
	await physics_frames(2)

	# Assert
	assert_almost(by_hand, -0.5, "steering at the rear", 0.01)
	assert_true(not was_automatic and car.get_auto_rear_steer(), "the automatic didn't follow")
	net.free()
	round_node.free()


func test_player_shifts_a_manual_gearbox() -> void:
	# Arrange
	var settings: Node = tree.root.get_node("Settings")
	settings.manual_gearbox = true
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var driver := Node.new()
	driver.set_script(preload("res://scripts/vehicle/player_driver.gd"))
	car.add_child(driver)
	await physics_frames(2)

	# Act: up twice, then down four times to reverse.
	var gears: Array[int] = [car.get_gear_request()]
	for action in ["shift_up", "shift_up", "shift_down", "shift_down", "shift_down", "shift_down", "shift_down"]:
		Input.action_press(action)
		await physics_frames(2)
		Input.action_release(action)
		await physics_frames(2)
		gears.append(car.get_gear_request())
	settings.manual_gearbox = false
	await physics_frames(2)

	# Assert: stops at reverse, and turning it off hands back to the automatic.
	assert_true(str(gears) == "[1, 2, 3, 2, 1, 0, -1, -1]", "went through %s" % [gears])
	assert_true(car.get_gear_request() == DHVehicle.GEAR_AUTOMATIC, "still manual")


func test_host_waits_while_loading_moves_forward() -> void:
	# Arrange
	var since := 1000.0
	var minute := 60000.0

	# Act / Assert
	assert_true(ROUND_NET.worth_waiting(since + 20000.0, since, {}), "gave up on a player still building the round")
	assert_true(not ROUND_NET.worth_waiting(since + 31000.0, since, {}), "waits for a player who never says anything")
	var now := since + 2.0 * minute
	assert_true(ROUND_NET.worth_waiting(now, since, {"percent": 60, "heard": now - 300.0, "moved": now - 5000.0}), "gave up on a slow computer that's getting there")
	assert_true(not ROUND_NET.worth_waiting(now, since, {"percent": 60, "heard": now - 31000.0, "moved": now - 31000.0}), "waits for a player who's gone quiet")
	assert_true(not ROUND_NET.worth_waiting(now, since, {"percent": 60, "heard": now, "moved": now - 61000.0}), "waits for a player who's stuck")
	now = since + 5.0 * minute
	assert_true(not ROUND_NET.worth_waiting(now, since, {"percent": 60, "heard": now, "moved": now}), "waits for ever")


func test_loading_news_is_checked_and_never_counts_as_ready() -> void:
	# Arrange
	var net: Node = ROUND_NET.new()
	var round_node := FakeRound.new([], 5)
	net.round_node = round_node

	# Act
	net._host_receive_input(7, ROUND_NET.loading_news(5, 0.405))
	net._host_receive_input(7, PackedByteArray([5, ROUND_NET.LOADING_MARK, 20]))
	net._host_receive_input(8, PackedByteArray([4, ROUND_NET.LOADING_MARK, 40]))
	net._host_receive_input(8, PackedByteArray([5, ROUND_NET.LOADING_MARK, 101]))
	net._host_receive_input(8, PackedByteArray([5, 0, 40]))

	# Assert
	assert_true(net._loading_peers[7].percent == 40, "progress went backwards")
	assert_true(not net._loading_peers.has(8), "bad news was believed")
	assert_true(net._ready_peers.is_empty(), "a loading player counts as ready")
	net.free()
	round_node.free()


func _hit_packet(point: Vector3, normal: Vector3, impulse: float, damage: float) -> PackedByteArray:
	var data := StreamPeerBuffer.new()
	data.data_array = PackedByteArray([ROUND_NET.EVENT_IMPACT, 5, 0])
	data.seek(3)
	for value: float in [point.x, point.y, point.z, normal.x, normal.y, normal.z, impulse, damage]:
		data.put_float(value)
	return data.data_array


func test_hit_from_the_host_is_passed_on_only_if_a_car_can_take_one_like_it() -> void:
	# Arrange
	var car: DHVehicle = SEDAN.instantiate()
	spawn(car)
	var net: Node = ROUND_NET.new()
	var round_node := FakeRound.new([car], 5)
	net.round_node = round_node
	var felt: Array = []
	car.impacted.connect(func(point: Vector3, _normal: Vector3, _impulse: float, damage: float) -> void: felt.append([point, damage]))
	var nose := Vector3(0.0, 0.0, -2.7)

	# Act
	net._client_receive_event(_hit_packet(nose, Vector3.BACK, 9000.0, 20.0))
	for bad: Array in [[nose * 1e6, Vector3.BACK, 9000.0, 20.0], [Vector3(NAN, 0.0, 0.0), Vector3.BACK, 9000.0, 20.0],
		[nose, Vector3.BACK * 1e20, 9000.0, 20.0], [nose, Vector3.BACK, INF, 20.0], [nose, Vector3.BACK, 9000.0, 1e9], [nose, Vector3.BACK, -5.0, 20.0]]:
		net._client_receive_event(_hit_packet(bad[0], bad[1], bad[2], bad[3]))

	# Assert
	assert_true(felt.size() == 1 and felt[0][0].is_equal_approx(nose) and felt[0][1] == 20.0, "the car felt %s" % [felt])
	net.free()
	round_node.free()


func test_duplicate_names_are_numbered() -> void:
	# Arrange
	var session: Node = NET_SESSION.new()
	session.roster = {1: {"name": "Driver"}, 2: {"name": "Driver 2"}}

	# Act / Assert
	assert_true(session._unique_name("Driver", 3) == "Driver 3", "got %s" % session._unique_name("Driver", 3))
	assert_true(session._unique_name("Driver", 1) == "Driver", "a player clashed with itself")
	assert_true(session._unique_name("X".repeat(40), 3).length() <= NET_SESSION.MAX_NAME_LENGTH, "name too long")
	session.free()


## Only what RoundNet reads when an input arrives.
class FakeRound:
	extends Node
	var cars: Array
	var arcade: Node
	var round_id: int

	func _init(cars_: Array, id: int) -> void:
		cars = cars_
		round_id = id

	func ruts() -> TrackRuts:
		return null
