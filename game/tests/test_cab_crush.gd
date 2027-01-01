# SPDX-License-Identifier: GPL-3.0-or-later
# The cab gives with the body round it, all but the driver's own cell.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _cab_after(damage: float) -> Dictionary:
	var car: Car = SEDAN.instantiate()
	car.freeze = true
	car.body_style = CarBodyBuilder.Style.SEDAN
	spawn(car)
	var cab: CabInterior = car.find_child("Cab", true, false)
	var give := cab.give()
	var before: PackedVector3Array = (cab.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	car.impacted.emit(Vector3(-0.9, 0.0, 0.0), Vector3.RIGHT, 16000.0, damage)
	for i in 30:
		await tree.process_frame
	var after: PackedVector3Array = (cab.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return {"give": give, "before": before, "after": after}


func test_hard_door_hit_pushes_the_cab_in_but_not_the_driver() -> void:
	var cab := await _cab_after(50.0)

	var furthest := 0.0
	for i in cab.before.size():
		var moved: float = cab.before[i].distance_to(cab.after[i])
		furthest = maxf(furthest, moved)
		if cab.give[i] == 0.0 and moved > 0.001:
			assert_true(false, "the driver's cell moved %.3f m" % moved)
			return
	assert_true(furthest > 0.05, "the door only moved %.3f m" % furthest)


func test_light_dent_stays_out_of_the_cab() -> void:
	var cab := await _cab_after(3.0)

	assert_true(cab.before == cab.after, "a tap bent the cab")


func test_modelled_cab_keeps_its_walls_behind_the_door_skin() -> void:
	# Arrange
	var car: Car = SEDAN.instantiate()
	car.freeze = true
	car.body_style = CarBodyBuilder.Style.SEDAN
	spawn(car)
	var cab: CabInterior = car.find_child("Cab", true, false)
	var vertices: PackedVector3Array = (cab.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

	# Act
	var give := cab.give(true)

	# Assert
	var least := 1.0
	var beside := 0
	for i in vertices.size():
		if vertices[i].x < 0.05 - cab.layout.half and absf(vertices[i].z - cab.layout.hip.z) < 1.0:
			least = minf(least, give[i])
			beside += 1
	assert_true(beside > 0 and least >= CabInterior.WALL_GIVES, "the door's inner wall gives only %.2f" % least)
