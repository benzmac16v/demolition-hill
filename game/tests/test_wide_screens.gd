# SPDX-License-Identifier: GPL-3.0-or-later
# The chase and hood cameras on screens wider than 16:9: a longer lens from
# further back, and everything as it always was on narrower ones.
extends "res://tests/test_base.gd"

const ChaseCamera := preload("res://scripts/camera/chase_camera.gd")

var _camera: Camera3D
var _car: Node3D


## A camera behind a car that faces north (-Z), on a screen of this size.
func _watch(size: Vector2i, mode := ChaseCamera.Mode.CHASE, speed := 0.0) -> void:
	var view := SubViewport.new()
	view.size = size
	spawn(view)
	_car = Node3D.new()
	view.add_child(_car)
	_camera = ChaseCamera.new()
	_camera.target = _car
	_camera.mode = mode
	view.add_child(_camera)
	_camera.make_current()
	_camera.global_position = Vector3(0.0, 2.4, 7.5)
	for i in 420:
		_car.position.z -= speed / 120.0
		await tree.process_frame


## Where the car and the horizon are, and how big the car is, all as shares of
## the screen's height.
func _composition() -> Vector3:
	var high := float(_camera.get_viewport().get_visible_rect().size.y)
	var car := _camera.unproject_position(_car.position)
	var beside := _camera.unproject_position(_car.position + Vector3.RIGHT * 2.0)
	var far := _camera.unproject_position(_camera.global_position + Vector3(0.0, 0.0, -10000.0))
	return Vector3(car.y, beside.x - car.x, far.y) / high


func _across(fov_16_9: float, aspect: float) -> float:
	return rad_to_deg(atan(tan(deg_to_rad(ChaseCamera.wide_fov(fov_16_9, aspect)) * 0.5) * aspect)) * 2.0


func test_wide_fov_up_to_16_9_is_unchanged() -> void:
	for size in [Vector2(1920, 1080), Vector2(2560, 1440), Vector2(1280, 800), Vector2(1024, 768)]:
		var aspect: float = size.x / size.y
		for fov in [70.0, 80.0, 86.0]:
			assert_true(ChaseCamera.wide_fov(fov, aspect) == fov, "%s at %d" % [size, fov])


func test_wide_fov_on_21_9_sees_a_little_more_than_16_9() -> void:
	# At rest and with the widening of 40 m/s; hor+ would give 118.3 and 131.6.
	assert_almost(_across(70.0, 3440.0 / 1440.0), 108.9, "at rest", 0.1)
	assert_almost(_across(86.0, 3440.0 / 1440.0), 123.6, "at speed", 0.1)


func test_wide_fov_on_32_9_sees_more_than_21_9_but_far_less_than_hor_plus() -> void:
	assert_almost(_across(70.0, 32.0 / 9.0), 117.3, "at rest", 0.1)
	assert_almost(_across(86.0, 32.0 / 9.0), 130.9, "at speed", 0.1)


func test_chase_camera_up_to_16_9_stands_and_looks_as_it_always_did() -> void:
	for size in [Vector2i(1920, 1080), Vector2i(1280, 800)]:
		# Act
		await _watch(size)

		# Assert
		var toward := (Vector3(0.0, 0.8, -4.0) - Vector3(0.0, 2.4, 7.5)).normalized()
		assert_true(_camera.global_position.distance_to(Vector3(0.0, 2.4, 7.5)) < 0.001, "%s: at %s" % [size, _camera.global_position])
		assert_true((-_camera.global_basis.z).distance_to(toward) < 0.0001, "%s: facing %s" % [size, -_camera.global_basis.z])
		assert_almost(_camera.fov, 70.0, str(size), 0.001)
		cleanup()


func test_chase_camera_on_wider_screens_keeps_car_and_horizon_in_place() -> void:
	# Standing and at 30 m/s, where the camera trails behind.
	for speed in [0.0, 30.0]:
		await _watch(Vector2i(1920, 1080), ChaseCamera.Mode.CHASE, speed)
		var usual := _composition()
		cleanup()
		for size in [Vector2i(3440, 1440), Vector2i(5120, 1440)]:
			# Act
			await _watch(size, ChaseCamera.Mode.CHASE, speed)
			var wide := _composition()

			# Assert
			assert_almost(wide.x, usual.x, "%s at %d: car's height on screen" % [size, speed], 0.005)
			assert_almost(wide.y, usual.y, "%s at %d: car's size" % [size, speed], usual.y * 0.02)
			assert_almost(wide.z, usual.z, "%s at %d: horizon" % [size, speed], 0.005)
			cleanup()


func test_hood_camera_on_wide_screen_narrows_its_lens_from_the_same_seat() -> void:
	# Act
	await _watch(Vector2i(3440, 1440), ChaseCamera.Mode.HOOD)

	# Assert
	assert_almost(_camera.fov, ChaseCamera.wide_fov(80.0, 3440.0 / 1440.0), "hood lens", 0.001)
	assert_true(_camera.global_position.distance_to(Vector3(0.0, 0.72, -1.75)) < 0.001, "at %s" % _camera.global_position)
