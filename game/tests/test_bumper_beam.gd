# SPDX-License-Identifier: GPL-3.0-or-later
# Modelled bumpers bend as one piece, and plastic covers pop off their clips.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _car(style: int) -> Car:
	PhotorealCar.forced = true
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.show_damage = true
	spawn(car)
	PhotorealCar.forced = false
	return car


func _bumper(car: Car) -> PackedVector3Array:
	return (car.get_node("Details/FrontBumper/PaintTrim") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


## Hits the left of the nose, straight on, and returns how each point moved.
func _hit(car: Car, damage: float) -> PackedVector3Array:
	var before := _bumper(car)
	var visuals := car.get_node("DamageVisuals") as DamageVisuals
	visuals._on_impacted(Vector3(-0.5, 0.0, -car.body_size.y * 0.5), Vector3.BACK, damage * 320.0, damage)
	while visuals._apply_next():
		pass
	var after := _bumper(car)
	for i in after.size():
		after[i] -= before[i]
	return after


func test_bumper_beam_steel_struck_keeps_its_section() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SEDAN)
	var at := _bumper(car)

	# Act
	var by := _hit(car, 20.0)

	# Assert
	var least := INF
	var most := -INF
	for i in at.size():
		if absf(at[i].x + 0.5) < 0.008:  # one slice through it, where it was hit
			least = minf(least, by[i].z)
			most = maxf(most, by[i].z)
	assert_true(most > 0.08, "pushed in only %.2f m" % most)
	assert_true(most - least < 0.05, "one slice moved between %.2f and %.2f m" % [least, most])


func test_bumper_beam_cover_struck_springs_off_at_an_end() -> void:
	# Arrange
	var car := _car(CarBodyBuilder.Style.SUV)
	var at := _bumper(car)

	# Act
	var by := _hit(car, 28.0)

	# Assert
	var furthest := 0.0
	for i in at.size():
		if at[i].z > -car.body_size.y * 0.5 + 0.45:  # back by the wheel
			furthest = maxf(furthest, by[i].x * signf(at[i].x))
	assert_true(furthest > 0.03, "its end sprang out %.3f m" % furthest)


func test_bumper_beam_cover_hangs_before_a_steel_one_does() -> void:
	# Act
	var steel: float = _car(CarBodyBuilder.Style.SEDAN).get_node("Details/FrontBumper").get_meta("loose_dangle_at")
	var plastic: float = _car(CarBodyBuilder.Style.MINIVAN).get_node("Details/FrontBumper").get_meta("loose_dangle_at")

	# Assert
	assert_true(plastic > steel + 10.0, "lets go at %.0f, a steel one at %.0f" % [plastic, steel])
