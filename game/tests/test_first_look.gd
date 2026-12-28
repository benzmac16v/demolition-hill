# SPDX-License-Identifier: GPL-3.0-or-later
# What only turns up later in a round is drawn once at its start, so the
# graphics driver doesn't stop the game at the first crash.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func _car() -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.audio_enabled = false
	car.show_damage = true
	car.freeze = true
	spawn(car)
	return car


func _frames(count: int) -> void:
	for i in count:
		await tree.process_frame


func test_draws_the_rare_things_then_hides_them() -> void:
	# Arrange
	var car := _car()
	var holder := spawn(Node3D.new())
	var gear := car.get_node("Details/RunningGear") as RunningGear
	var bits := car.find_children("*", "GPUParticles3D", true, false)
	(car.get_node("Effects") as CarEffects).set_process(false)  # it turns a parked car's mud down
	for one: GPUParticles3D in bits:
		one.amount_ratio = 0.6

	# Act
	var look := FirstLook.begin(holder, car, [MeshInstance3D.new()])

	# Assert
	assert_true(bits.size() >= 7, "a car has %d effects" % bits.size())
	assert_true(gear.visible, "running gear isn't drawn at the start")
	for one: GPUParticles3D in bits:
		assert_true(one.emitting and one.amount_ratio == 0.0, "%s isn't drawn empty" % one.name)
	await _frames(FirstLook.FRAMES + 3)
	assert_true(not is_instance_valid(look), "still there after its frames")
	assert_true(not gear.visible, "running gear of a sound car stays visible")
	for one: GPUParticles3D in bits:
		assert_true(is_equal_approx(one.amount_ratio, 0.6) and not one.emitting, "%s wasn't put back" % one.name)


func test_a_hurt_car_keeps_its_running_gear() -> void:
	# Arrange
	var car := _car()
	var state := car.get_damage_state()
	state[Car.Zone.FRONT] = 10
	car.set_damage_state(state)

	# Act
	FirstLook.begin(spawn(Node3D.new()), car)
	await _frames(FirstLook.FRAMES + 3)

	# Assert
	assert_true((car.get_node("Details/RunningGear") as RunningGear).visible, "running gear of a hurt car was hidden")


func test_draws_what_is_far_off_then_puts_its_limits_back() -> void:
	# Arrange
	var holder := spawn(Node3D.new())
	var far := MeshInstance3D.new()
	far.visibility_range_end = 26.0
	holder.add_child(far)
	var changed := MeshInstance3D.new()
	changed.visibility_range_begin = 5.0
	holder.add_child(changed)

	# Act
	FirstLook.begin(holder, _car())

	# Assert
	assert_true(far.visibility_range_end == 0.0 and far.extra_cull_margin > 1000.0, "far things aren't drawn at the start")
	changed.visibility_range_begin = 9.0
	await _frames(FirstLook.FRAMES + 3)
	assert_true(far.visibility_range_end == 26.0 and far.extra_cull_margin == 0.0, "limits weren't put back")
	assert_true(changed.visibility_range_begin == 9.0, "a limit set meanwhile was lost")
