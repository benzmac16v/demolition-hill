# SPDX-License-Identifier: GPL-3.0-or-later
# Looking around with the right stick: the way it's pushed is the way you look.
extends "res://tests/test_base.gd"

const ChaseCamera := preload("res://scripts/camera/chase_camera.gd")
const InputSetup := preload("res://scripts/autoload/input_setup.gd")
const LOOKS := ["look_left", "look_right", "look_ahead", "look_back"]

var _camera: Camera3D


## A camera behind a car that faces north (-Z), at rest.
func _watch() -> void:
	for i in 2:  # InputSetup sets up a real gamepad's gyro first
		await tree.process_frame
	# A real stick is never quite still, and would undo the pretend pushes.
	for action in LOOKS:
		InputMap.action_erase_events(action)
	var car := Node3D.new()
	spawn(car)
	_camera = ChaseCamera.new()
	_camera.target = car
	spawn(_camera)
	_camera.global_position = Vector3(0.0, 2.4, 7.5)
	await _settle()


func _settle() -> void:
	for i in 420:
		await tree.process_frame


func _facing() -> Vector3:
	return -_camera.global_basis.z


func cleanup() -> void:
	for action in LOOKS:
		Input.action_release(action)
		InputMap.erase_action(action)
	InputSetup.register_default_actions()
	super.cleanup()


func test_right_stick_looks_the_way_it_is_pushed() -> void:
	for mode in [ChaseCamera.Mode.CHASE, ChaseCamera.Mode.HOOD]:
		await _watch()
		_camera.mode = mode
		for look in [["look_left", Vector3.LEFT], ["look_right", Vector3.RIGHT], ["look_back", Vector3.BACK], ["look_ahead", Vector3.FORWARD]]:
			# Act
			Input.action_press(look[0])
			await _settle()

			# Assert
			assert_true(_facing().dot(look[1]) > 0.9, "mode %d, %s: facing %s" % [mode, look[0], _facing()])
			Input.action_release(look[0])
		cleanup()


func test_letting_go_of_the_stick_looks_ahead_again() -> void:
	# Arrange
	await _watch()
	Input.action_press("look_back")
	await _settle()

	# Act
	Input.action_release("look_back")
	await _settle()

	# Assert
	assert_true(_facing().dot(Vector3.FORWARD) > 0.9, "facing %s" % _facing())


func test_swinging_round_never_goes_through_the_car() -> void:
	# Arrange
	await _watch()
	var nearest := INF

	# Act
	Input.action_press("look_back")
	for i in 240:
		await tree.process_frame
		nearest = minf(nearest, Vector2(_camera.global_position.x, _camera.global_position.z).length())

	# Assert
	assert_true(nearest > 6.0, "came within %.1f m" % nearest)


func test_looking_round_is_unhurried_and_can_be_set() -> void:
	await _watch()
	var was := Settings.look_speed
	var turned := []
	for speed in [60.0, 240.0]:
		Settings.look_speed = speed
		_camera._look = 0.0
		Input.action_press("look_back")
		for i in 60:
			_camera._turn_look(1.0 / 120.0)
		turned.append(absf(rad_to_deg(_camera._look)))
		Input.action_release("look_back")
	Settings.look_speed = was
	assert_true(turned[0] <= 30.5 and turned[1] > turned[0] * 2.0, "half a second turned it %s degrees" % [turned])
