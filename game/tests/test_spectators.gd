# SPDX-License-Identifier: GPL-3.0-or-later
# People in the stand: figures, seats and cheering.
extends "res://tests/test_base.gd"


func test_every_pose_is_a_person_sized_figure_cheap_enough_for_a_crowd() -> void:
	for pose in Spectators.Pose.values():
		var mesh := Spectators.figure(pose)
		var size := mesh.get_aabb().size
		var expected := 1.65 if pose == Spectators.Pose.STANDING else 1.25
		assert_almost(size.y, expected, "pose %d height" % pose, 0.15)
		assert_true(mesh.surface_get_array_len(0) / 3 < 600, "pose %d has %d triangles" % [pose, mesh.surface_get_array_len(0) / 3])


func test_excitement_reaches_the_crowd_and_stays_in_range() -> void:
	Spectators.set_excitement(0.6)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 0.6, "excitement", 0.001)
	Spectators.set_excitement(7.0)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 1.0, "clamped excitement", 0.001)
	Spectators.set_excitement(0.0)
