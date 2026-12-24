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


func test_the_figure_is_built_like_a_person() -> void:
	# What the shader animates and paints depends on these: the head is all
	# above the collar, the face looks down -Z and the arms hang at the sides.
	for pose in Spectators.Pose.values():
		var arrays := Spectators.figure(pose).surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var head := AABB(Vector3(0.0, 0.7, 0.0), Vector3.ZERO)
		var shoulders := 0.0
		for i in vertices.size():
			if colors[i].g > 0.5:
				shoulders = maxf(shoulders, absf(vertices[i].x))
			elif absf(colors[i].r - 0.5) < 0.05 and vertices[i].y > 0.56:
				head = head.expand(vertices[i])
			if colors[i].a < 0.75:
				assert_true(colors[i].a > 0.4, "marker alpha %f" % colors[i].a)
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var inside_out := 0
		for i in range(0, vertices.size(), 3):
			var face := (vertices[i + 2] - vertices[i]).cross(vertices[i + 1] - vertices[i])
			if face.dot(normals[i] + normals[i + 1] + normals[i + 2]) < -1e-6:
				inside_out += 1
		assert_true(inside_out == 0, "pose %d has %d faces inside out" % [pose, inside_out])
		assert_true(head.position.z < -0.1, "pose %d has no face in front" % pose)
		assert_true(head.size.x < 0.17 and shoulders > head.size.x * 1.2, "pose %d: head %s, shoulders %f" % [pose, head.size, shoulders])


func test_excitement_reaches_the_crowd_and_stays_in_range() -> void:
	Spectators.set_excitement(0.6)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 0.6, "excitement", 0.001)
	Spectators.set_excitement(7.0)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 1.0, "clamped excitement", 0.001)
	Spectators.set_excitement(0.0)
