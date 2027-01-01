# SPDX-License-Identifier: GPL-3.0-or-later
# A modelled car's number plate goes where the metal goes, but stays a plate.
extends "res://tests/test_base.gd"


## A plate's vertices, with one of the skin's before them.
func _flat() -> PackedVector3Array:
	var at := PackedVector3Array([Vector3(1.0, 0.0, 2.0)])
	for y in 5:
		for x in 9:
			at.append(Vector3((x - 4) * 0.038, (y - 2) * 0.038, 2.5))
	return at


func _pleated(flat: PackedVector3Array) -> PackedVector3Array:
	var bent := flat.duplicate()
	for i in range(1, bent.size()):
		bent[i] = Vector3(bent[i].x * 0.4, bent[i].y, 2.2 + 0.08 * sin(bent[i].x * 40.0))
	return bent


func _plate(points: PackedVector3Array) -> PackedInt32Array:
	return PackedInt32Array(range(1, points.size()))


func test_number_plate_pleated_by_a_hit_keeps_its_width() -> void:
	# Arrange
	var flat := _flat()

	# Act
	var held := NumberPlate.stiffen(_pleated(flat), flat, _plate(flat))

	# Assert
	var wide := held[1].distance_to(held[9])
	assert_true(absf(wide - 0.304) < 0.03, "a 30 cm plate is now %.2f m wide" % wide)


func test_number_plate_pushed_in_goes_with_the_metal() -> void:
	# Arrange
	var flat := _flat()

	# Act
	var held := NumberPlate.stiffen(_pleated(flat), flat, _plate(flat))

	# Assert
	assert_true(held[23].z < 2.35, "the metal went in to 2.2, the plate's middle is at %.2f" % held[23].z)
	assert_true(held[0] == flat[0], "moved a vertex that isn't the plate's")


func test_number_plate_every_modelled_car_wears_one() -> void:
	# Act
	var bare := []
	for style: int in PhotorealCar.BODIES:
		var found := 0
		for part: String in ["RearBumper", "Fittings", "Trunk", "Body"]:
			if PhotorealCar.has_mesh(part, style):
				found += NumberPlate.find(PhotorealCar.mesh_of(part, style).surface_get_arrays(0)[Mesh.ARRAY_COLOR]).size()
		if found < 100:
			bare.append(style)

	# Assert
	assert_true(bare.is_empty(), "styles without a plate: %s" % [bare])
