# SPDX-License-Identifier: GPL-3.0-or-later
# People in the stand: figures, seats and cheering.
extends "res://tests/test_base.gd"


class FakeRound extends Node:
	var cars := []


func test_everyone_is_person_sized_and_cheap_enough_for_a_crowd() -> void:
	for i in Spectators.CAST.size():
		var one: Dictionary = Spectators.CAST[i]
		for near: bool in [true, false]:
			var mesh := Spectators.figure(i, near)
			var height := mesh.get_aabb().size.y
			if one.get("hold", 0) != Spectators.Hold.FLAG:  # that sticks up
				assert_almost(height, 1.72 if one.get("standing", false) else 1.3, "figure %d height" % i, 0.15)
			var triangles := mesh.surface_get_array_index_len(0) / 3
			assert_true(triangles < (4500 if near else 1300), "figure %d has %d triangles" % [i, triangles])


func test_the_figure_is_built_like_a_person() -> void:
	# What the shader animates and paints depends on these: the head is all
	# above the collar, the face looks down -Z and the arms hang at the sides.
	for i in Spectators.CAST.size():
		var arrays := Spectators.figure(i, true).surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var limbs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var kinds: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var head := AABB(Spectators.HEAD, Vector3.ZERO)
		var shoulders := 0.0
		var holds := false
		for v in vertices.size():
			var limb := roundi(limbs[v].x)
			if limb in [2, 5, 6]:
				shoulders = maxf(shoulders, absf(vertices[v].x))
				holds = holds or limb >= 5
			elif limb == 3 and roundi(kinds[v].y) == PersonShape.Stuff.SKIN:
				head = head.expand(vertices[v])
		assert_true(head.position.z < -0.1, "figure %d has no face in front" % i)
		assert_true(head.position.y > 0.45, "figure %d: head goes down into the chest" % i)
		assert_true(head.size.x < 0.18 and shoulders > head.size.x * 1.2, "figure %d: head %s, shoulders %f" % [i, head.size, shoulders])
		assert_true(holds == (Spectators.CAST[i].get("hold", 0) != Spectators.Hold.NONE), "figure %d holds the wrong thing" % i)


func test_faces_point_outward() -> void:
	for i in Spectators.CAST.size():
		var share := inside_out(Spectators.figure(i, true))
		assert_true(share < 0.01, "figure %d: %.1f%% inside out" % [i, share * 100.0])


static func inside_out(mesh: ArrayMesh) -> float:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var wrong := 0
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var face := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		if face.normalized().dot((normals[a] + normals[b] + normals[c]).normalized()) < -0.3:
			wrong += 1
	return wrong / (indices.size() / 3.0)


func test_every_roll_lands_on_someone() -> void:
	var met := {}
	for i in 1000:
		met[Spectators.pick(i / 999.0)] = true
	assert_true(met.size() == Spectators.CAST.size(), "only %d of the cast turn up" % met.size())


func test_excitement_reaches_the_crowd_and_stays_in_range() -> void:
	Spectators.set_excitement(0.6)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 0.6, "excitement", 0.001)
	Spectators.set_excitement(7.0)
	assert_almost(Spectators.material().get_shader_parameter("excitement"), 1.0, "clamped excitement", 0.001)
	Spectators.set_excitement(0.0)


func test_the_crowd_watches_the_cars_nearest_the_stand() -> void:
	# Arrange: one car passing the stand flat out, another far off standing still.
	var near := Car.new()
	near.position = Vector3(12.0, 0.0, 0.0)
	near.linear_velocity = Vector3(0.0, 0.0, 20.0)
	var far := Car.new()
	far.position = Vector3(200.0, 0.0, 0.0)
	var crowd := CrowdAudio.new()
	var round_node := FakeRound.new()
	round_node.cars = [near, far]
	crowd._round = round_node

	# Act
	for i in 60:
		crowd._watch_cars(0.05)

	# Assert
	assert_true(crowd._watched.distance_to(near.position) < 3.0, "watching %s" % crowd._watched)
	assert_true(crowd._rush > 0.9, "unmoved: %.2f" % crowd._rush)
	near.free()
	far.free()
	crowd.free()
	round_node.free()
