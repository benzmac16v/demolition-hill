# SPDX-License-Identifier: GPL-3.0-or-later
# Unit tests for network-facing code: everything that parses data from peers.
extends "res://tests/test_base.gd"

const NET_SESSION := preload("res://scripts/net/net_session.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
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
