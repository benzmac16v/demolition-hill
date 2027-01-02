# SPDX-License-Identifier: GPL-3.0-or-later
# Monster trucks: what they drive like, and that they keep out of where they
# don't belong.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const TICKS_PER_SECOND := 120
const SURFACES := 12


func _ground(surface := 1, at := Vector3.ZERO, size := 1000.0) -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", surface)
	var shape := BoxShape3D.new()
	shape.size = Vector3(size, 2.0, size)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = at + Vector3(0.0, -1.0, 0.0)
	ground.add_child(collider)
	spawn(ground)


func _truck(at := Vector3.ZERO, lifted := 0.0) -> Car:
	return _car(MonsterTruck.ours()[0], at + Vector3.UP * (MonsterTruck.stands() + lifted))


func _car(style: int, at: Vector3) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.audio_enabled = false
	car.can_sleep = false
	car.position = at
	spawn(car)
	return car


func test_truck_parked_stands_level_on_squashed_tires() -> void:
	_ground()
	var truck := _truck()
	truck.set_driver_input(0.0, 0.0, 0.0, true)  # or it creeps, like any automatic

	await physics_frames(5 * TICKS_PER_SECOND)

	assert_almost(truck.global_position.y, MonsterTruck.stands(), "its height", 0.04)
	assert_true(truck.linear_velocity.length() < 0.02, "still moving at %.2f m/s" % truck.linear_velocity.length())
	for wheel in 4:
		assert_true(truck.get_wheel_squash(wheel) > 0.02 and truck.get_wheel_squash(wheel) < 0.08, "tire %d gives %.0f mm" % [wheel, truck.get_wheel_squash(wheel) * 1000.0])


func test_truck_drives_on_every_surface() -> void:
	var trucks: Array[Car] = []
	for surface in SURFACES:
		_ground(surface, Vector3(surface * 300.0, 0.0, 0.0), 290.0)
		trucks.append(_truck(Vector3(surface * 300.0, 0.0, 100.0)))
	await physics_frames(TICKS_PER_SECOND)

	for i in 5 * TICKS_PER_SECOND:
		for truck in trucks:
			truck.set_driver_input(0.6, 0.0, 0.0, false)
		await tree.physics_frame

	for surface in SURFACES:
		var speed := trucks[surface].get_forward_speed()
		assert_true(speed > 3.0, "only %.1f m/s on surface %d" % [speed, surface])
		assert_true(trucks[surface].global_basis.y.y > 0.95, "leaning on surface %d" % surface)


func test_truck_dropped_two_metres_bounces_then_settles() -> void:
	_ground()
	var truck := _truck(Vector3.ZERO, 2.0)
	var landed := false
	var bounced := 0
	var tops := 0.0

	for i in 8 * TICKS_PER_SECOND:
		truck.set_driver_input(0.0, 0.0, 0.0, true)
		await tree.physics_frame
		var down := range(4).filter(func(wheel): return truck.is_wheel_in_contact(wheel)).size()
		landed = landed or down == 4
		if landed and down == 0:
			bounced += 1
			tops = maxf(tops, truck.global_position.y)

	assert_true(bounced > 5, "the tires never left the ground again")
	assert_true(truck.linear_velocity.length() < 0.05, "still bouncing at %.2f m/s" % truck.linear_velocity.length())
	assert_almost(truck.global_position.y, MonsterTruck.stands(), "its height", 0.05)


## The circle it drives at a steady 4 m/s on full lock, metres across.
func _circle(rear: float, automatic: bool) -> float:
	cleanup()
	_ground()
	var truck := _truck()
	await physics_frames(TICKS_PER_SECOND)
	var around := 0.0
	var speed := 0.0
	for i in 10 * TICKS_PER_SECOND:
		truck.set_driver_input(clampf((4.0 - truck.get_forward_speed()) * 0.5, 0.0, 0.5), 0.0, 1.0, false)
		truck.set_rear_steer(rear, automatic)
		await tree.physics_frame
		if i >= 6 * TICKS_PER_SECOND:
			around += absf(truck.angular_velocity.y) / (4.0 * TICKS_PER_SECOND)
			speed += Vector2(truck.linear_velocity.x, truck.linear_velocity.z).length() / (4.0 * TICKS_PER_SECOND)
	return 2.0 * speed / around


func test_rear_steer_tightens_the_turning_circle_by_a_third() -> void:
	var front_only := await _circle(0.0, false)
	var by_hand := await _circle(1.0, false)
	var by_itself := await _circle(0.0, true)

	assert_true(by_hand < front_only * 0.67, "%.1f m by hand, %.1f m without" % [by_hand, front_only])
	assert_true(by_itself < front_only * 0.67, "%.1f m by itself, %.1f m without" % [by_itself, front_only])


func test_truck_turned_too_hard_at_speed_rolls_over_and_can_be_righted() -> void:
	# Arrange
	_ground(7)
	var truck := _truck()
	await physics_frames(TICKS_PER_SECOND)
	truck.linear_velocity = Vector3(0.0, 0.0, -18.0)
	for i in TICKS_PER_SECOND / 4:
		truck.set_driver_input(0.5, 0.0, 0.0, false)
		await tree.physics_frame

	# Act
	var least := 1.0
	for i in 5 * TICKS_PER_SECOND:
		truck.set_driver_input(0.3, 0.0, 1.0, false)
		truck.set_rear_steer(1.0, false)
		await tree.physics_frame
		least = minf(least, truck.global_basis.y.y)
	assert_true(least < 0.2, "it only leaned to %.2f" % least)
	truck.set_driver_input(0.0, 0.0, 0.0, false)
	truck.respawn(Transform3D(Basis.IDENTITY, Vector3(truck.global_position.x, 0.0, truck.global_position.z)))
	await physics_frames(5 * TICKS_PER_SECOND)

	# Assert
	assert_true(truck.global_basis.y.y > 0.98, "not back on its wheels")
	assert_almost(truck.global_position.y, MonsterTruck.stands(), "its height", 0.06)


func test_truck_outruns_the_muscle_car() -> void:
	_ground(7)
	var truck := _truck()
	var muscle := _car(CarBodyBuilder.Style.MUSCLE, Vector3(20.0, 0.8, 0.0))
	await physics_frames(TICKS_PER_SECOND)
	for i in 5 * TICKS_PER_SECOND:
		for car: Car in [truck, muscle]:
			car.set_driver_input(1.0, 0.0, clampf(car.rotation.y * 2.0 + car.angular_velocity.y * 0.4, -1.0, 1.0), false)
		await tree.physics_frame

	assert_true(truck.get_forward_speed() > muscle.get_forward_speed(), "%.1f m/s against %.1f" % [truck.get_forward_speed(), muscle.get_forward_speed()])
	assert_true(truck.global_basis.y.y > 0.95, "it fell over")


func test_trucks_stay_out_of_the_ordinary_mix() -> void:
	for style in CarCatalog.choices():
		assert_true(not CarCatalog.is_monster(style), "%s is among the cars" % CarCatalog.id_of(style))
	assert_true(CarCatalog.monsters().size() >= MonsterTruck.OURS.size(), "only %d trucks" % CarCatalog.monsters().size())
	for id: String in MonsterTruck.OURS:
		assert_true(CarCatalog.is_monster(CarCatalog.find(id)), "%s can't be found" % id)


func test_picked_truck_becomes_a_car_where_it_may_not_run() -> void:
	var truck := MonsterTruck.ours()[0]

	assert_almost(CarCatalog.allowed(truck, false, false), CarBodyBuilder.Style.SUV, "in a race")
	assert_almost(CarCatalog.allowed(truck, false, true), truck, "in a derby that lets them in")
	assert_almost(CarCatalog.allowed(CarBodyBuilder.Style.VAN, false, true), CarBodyBuilder.Style.VAN, "a van stays one")
	assert_true(CarCatalog.is_monster(CarCatalog.allowed(CarBodyBuilder.Style.VAN, true, true, 4)), "a van among trucks")


func test_truck_packed_for_the_network_comes_back_the_same() -> void:
	var truck := MonsterTruck.ours()[1]

	var there: int = CarCatalog.unpack_style(CarCatalog.pack({"style": truck}))

	assert_almost(there, truck, "its number")


# --- Cars driven over -----------------------------------------------------------

## A junk sedan, broadside in front of the truck, and the truck rolling at it.
func _drive_over(speed: float, seconds: float, caged := false) -> Dictionary:
	_ground()
	var sedan := _car(CarBodyBuilder.Style.SEDAN, Vector3(0.0, 0.75, 0.0))
	sedan.rotation.y = PI * 0.5
	FlatMetal.install(sedan, caged)
	sedan.set_driver_input(0.0, 1.0, 0.0, true)
	sedan.set_gear_request(0)
	var truck := _truck(Vector3(0.9, 0.0, 9.0))
	await physics_frames(TICKS_PER_SECOND)
	truck.linear_velocity = Vector3(0.0, 0.0, -speed)
	var seen := {"sedan": sedan, "truck": truck, "highest": 0.0, "fastest": 0.0, "spinning": 0.0}
	for i in int(seconds * TICKS_PER_SECOND):
		truck.set_driver_input(clampf((speed - truck.get_forward_speed()) * 0.5, 0.0, 1.0), 0.0, clampf(truck.rotation.y * 2.0 + truck.angular_velocity.y * 0.4, -1.0, 1.0), false)
		await tree.physics_frame
		seen.highest = maxf(seen.highest, truck.global_position.y)
		seen.fastest = maxf(seen.fastest, maxf(truck.linear_velocity.length(), sedan.linear_velocity.length()))
		seen.spinning = maxf(seen.spinning, sedan.angular_velocity.length())
	return seen


func test_truck_climbs_over_a_parked_sedan_and_presses_its_roof_down() -> void:
	var seen := await _drive_over(4.0, 6.0)
	var sedan: Car = seen.sedan

	assert_true(seen.truck.global_position.z < -2.0, "the truck only got to %.1f" % seen.truck.global_position.z)
	assert_true(seen.highest > MonsterTruck.stands() + 0.3, "it never rose past %.2f m" % seen.highest)
	assert_true(sedan.get_roof_drop() > 0.15, "the roof came down %.2f m" % sedan.get_roof_drop())
	assert_true(Array(sedan.get_top_crush()).max() > 0.3, "%.2f m at the deepest" % Array(sedan.get_top_crush()).max())
	assert_true(seen.fastest < 7.0 and seen.spinning < 6.0, "something flew off at %.1f m/s, %.1f rad/s" % [seen.fastest, seen.spinning])


## How far the corners of the cabin's roof are drawn below where they were, and how
## far the physics pressed the places under them, metres: means over those that
## went down at all. Which part of the roof a tire crosses changes with the least
## difference in how the cars landed, and what it misses stays up.
func _roof_drawn_and_pressed(sedan: Car) -> Dictionary:
	const PRESSED := 0.1
	const ROOF := 0.08  # m below the highest corner
	var crush := sedan.get_top_crush()
	var found := {"corners": 0, "drawn": 0.0, "pressed": 0.0}
	for entry: Dictionary in (sedan.get_node(^"DamageVisuals") as DamageVisuals)._meshes:
		if entry.instance.name != "Cabin":
			continue
		var before: PackedVector3Array = (entry.to_car as Transform3D) * (entry.original as PackedVector3Array)
		var after: PackedVector3Array = (entry.to_car as Transform3D) * (entry.current as PackedVector3Array)
		var highest := -INF
		for point in before:
			highest = maxf(highest, point.y)
		for i in before.size():
			if before[i].y < highest - ROOF:
				continue
			var nearest := 0
			var least := INF
			for column in crush.size():
				var away := DHVehicle.top_place(column, sedan.body_size).distance_squared_to(Vector2(before[i].x, before[i].z))
				if away < least:
					least = away
					nearest = column
			if crush[nearest] > PRESSED:
				found.corners += 1
				found.drawn += before[i].y - after[i].y
				found.pressed += crush[nearest]
	found.drawn /= maxi(found.corners, 1)
	found.pressed /= maxi(found.corners, 1)
	return found


func test_flattened_sedan_is_drawn_flat_and_every_vertex_stays_near_the_car() -> void:
	var seen := await _drive_over(4.0, 6.0)
	var sedan: Car = seen.sedan
	await physics_frames(30)
	while (sedan.get_node(^"DamageVisuals") as DamageVisuals)._apply_next():
		pass

	for entry: Dictionary in (sedan.get_node(^"DamageVisuals") as DamageVisuals)._meshes:
		for i in entry.current.size():
			var point: Vector3 = entry.current[i]
			assert_true(point.is_finite() and point.distance_to(entry.original[i]) < DamageVisuals.FURTHEST * 5.5 + 0.01, "a point of %s is at %s" % [entry.instance.name, point])
	var roof := _roof_drawn_and_pressed(sedan)
	assert_true(roof.corners > 100, "only %d corners of the roof were driven over" % roof.corners)
	assert_true(roof.drawn > 0.15 and roof.drawn > 0.65 * roof.pressed, "the roof is drawn %.2f m down where it was pressed %.2f m" % [roof.drawn, roof.pressed])


func test_trucks_and_junk_land_unhurt_where_a_round_sets_them_down() -> void:
	_ground()
	var cars: Array[Car] = []
	for style: int in range(CarCatalog.OURS) + MonsterTruck.ours():
		var car := _car(style, Vector3(cars.size() * 12.0, 0.8 + CarCatalog.stands_higher(style), 0.0))
		car.set_driver_input(0.0, 1.0, 0.0, true)
		if not CarCatalog.is_monster(style):
			FlatMetal.install(car, false)
		cars.append(car)
	await physics_frames(2 * TICKS_PER_SECOND)
	for car in cars:
		assert_true(Array(car.get_damage_state()).min() == 100, "%s set down: %s" % [CarCatalog.id_of(car.body_style), car.get_damage_state()])
		car.respawn(Transform3D(Basis(), car.global_position * Vector3(1.0, 0.0, 1.0)))

	await physics_frames(2 * TICKS_PER_SECOND)

	for car in cars:
		assert_true(Array(car.get_damage_state()).min() == 100, "%s put back: %s" % [CarCatalog.id_of(car.body_style), car.get_damage_state()])


func test_truck_parked_on_a_car_rests_without_jitter() -> void:
	_ground()
	var sedan := _car(CarBodyBuilder.Style.SEDAN, Vector3(0.0, 0.75, 0.0))
	FlatMetal.install(sedan, false)
	sedan.set_driver_input(0.0, 1.0, 0.0, true)
	sedan.set_gear_request(0)
	var truck := _truck(Vector3(1.2, 0.0, -0.3), 1.0)
	truck.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(6 * TICKS_PER_SECOND)

	var fastest := 0.0
	for i in 2 * TICKS_PER_SECOND:
		await tree.physics_frame
		fastest = maxf(fastest, maxf(truck.linear_velocity.length(), sedan.linear_velocity.length()))

	assert_true(sedan.get_roof_drop() + Array(sedan.get_top_crush()).max() > 0.05, "nothing gave")
	assert_true(fastest < 0.12, "still moving at %.2f m/s" % fastest)


func test_crushed_hood_hurts_the_front_and_the_engine() -> void:
	_ground()
	var sedan := _car(CarBodyBuilder.Style.SEDAN, Vector3(0.0, 0.75, 0.0))
	FlatMetal.install(sedan, true)
	sedan.set_driver_input(0.0, 1.0, 0.0, true)
	# One tire comes down on the hood.
	_truck(Vector3(1.3, 0.0, 0.1), 1.5)

	await physics_frames(3 * TICKS_PER_SECOND)

	assert_true(sedan.get_zone_health(Car.Zone.FRONT) < 90.0, "front at %.0f" % sedan.get_zone_health(Car.Zone.FRONT))
	assert_true(sedan.get_zone_health(Car.Zone.ENGINE) < 95.0, "engine at %.0f" % sedan.get_zone_health(Car.Zone.ENGINE))


func test_host_state_of_a_flat_roof_makes_a_clients_copy_as_flat() -> void:
	var seen := await _drive_over(4.0, 6.0)
	var copy := _car(CarBodyBuilder.Style.SEDAN, Vector3(40.0, 0.75, 0.0))
	var flat := FlatMetal.install(copy, false)

	flat.hear((seen.sedan as Car).get_top_state())
	await physics_frames(3)

	assert_almost(copy.get_roof_drop(), (seen.sedan as Car).get_roof_drop(), "its roof", 0.005)


func test_trucks_stand_on_each_others_tires_without_passing_through() -> void:
	_ground()
	var left := _truck(Vector3(-4.0, 0.0, 0.0))
	var right := _truck(Vector3(4.0, 0.0, 0.0))
	await physics_frames(TICKS_PER_SECOND)
	left.linear_velocity = Vector3(3.0, 0.0, 0.0)
	right.linear_velocity = Vector3(-3.0, 0.0, 0.0)

	var closest := INF
	for i in 3 * TICKS_PER_SECOND:
		await tree.physics_frame
		closest = minf(closest, left.global_position.distance_to(right.global_position))

	assert_true(closest > 3.3, "they came within %.2f m" % closest)


# --- Looks and sound --------------------------------------------------------------

func test_wheel_is_as_big_as_the_simulated_tire_and_has_no_bad_vertex() -> void:
	var box := MonsterLooks.wheel_mesh(0.84, 1.09).get_aabb()

	assert_almost(box.size.y, 1.68, "height", 0.03)
	assert_almost(box.size.x, 1.09, "width", 0.06)
	for at: Vector3 in MonsterLooks.wheel_mesh(0.84, 1.09).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		assert_true(at.is_finite(), "a vertex at %s" % at)


func test_axles_follow_the_wheels_they_carry() -> void:
	_ground()
	var truck := _truck(Vector3.ZERO)
	truck.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(TICKS_PER_SECOND)
	await tree.process_frame

	var axle := truck.get_node(^"Details/Gear/FrontAxle") as Node3D
	var between := (truck.get_wheel_transform(0).origin + truck.get_wheel_transform(1).origin) * 0.5

	assert_true(axle.position.distance_to(between) < 0.05, "the axle is at %s, its wheels at %s" % [axle.position, between])


func test_driver_sits_in_the_middle_of_the_cab() -> void:
	var truck := _truck(Vector3.ZERO)

	var cab := truck.get_node(^"Details/Cab") as CabInterior

	assert_almost(cab.layout.hip.x, 0.0, "the seat")
	assert_true(cab.driver != null, "nobody in it")


func test_every_truck_has_its_name_on_both_sides() -> void:
	for id: String in MonsterTruck.OURS:
		for side in ["left", "right"]:
			assert_true(ResourceLoader.exists(MonsterLooks.SIDE_ART % [id, side]), "%s has nothing on its %s" % [id, side])


func test_truck_engine_has_open_pipes_and_an_open_intake() -> void:
	var sound := CarAudio.voice_for(MonsterTruck.ours()[0], false, 3)

	assert_true(sound.cylinders == 8 and sound.pipe_length < 0.3, "%.2f m of pipe" % sound.pipe_length)
	assert_almost(sound.muffler_ratio, 1.0, "a muffler")
	assert_almost(sound.intake, 1.0, "the intake")


## A truck rolling at `speed` over a part of `size` in its left wheels' way.
func _over_a_part(speed: float, size: Vector3, mass: float) -> Dictionary:
	var place := Node3D.new()
	spawn(place)
	var truck: Car = SEDAN.instantiate()
	truck.body_style = MonsterTruck.ours()[0]
	truck.audio_enabled = false
	truck.can_sleep = false
	truck.position.y = MonsterTruck.stands()
	place.add_child(truck)
	var body := RigidBody3D.new()
	place.add_child(body)
	body.position = Vector3(truck.get_wheel_transform(0).origin.x, size.y * 0.5 + 0.05, -15.0)
	var part := DroppedParts.beside(place).add(body, size, mass)
	await physics_frames(3 * TICKS_PER_SECOND)
	var solid := part.solid
	truck.linear_velocity = Vector3(0.0, 0.0, -speed)
	var seen := {"solid": solid, "ridden": false, "lift": 0.0, "highest": 0.0}
	var stood := truck.global_position.y
	for i in 8 * TICKS_PER_SECOND:
		await physics_frames(1)
		seen.ridden = seen.ridden or part.ridden_by == truck
		seen.lift = maxf(seen.lift, truck.global_position.y - stood)
		seen.highest = maxf(seen.highest, body.global_position.y)
		if truck.global_position.z < -25.0:
			break
	seen.past = truck.global_position.z
	seen.aside = absf(truck.global_position.x)
	await physics_frames(3 * TICKS_PER_SECOND)  # until the part lies still
	seen.depth = body.global_position.y
	seen.flew = Vector2(body.global_position.x - truck.get_wheel_transform(0).origin.x, body.global_position.z + 15.0).length()
	seen.stands = part.height()
	seen.health = truck.get_zone_health(Car.Zone.FRONT)
	return seen


func test_truck_rolls_over_dropped_parts_without_a_scratch() -> void:
	for speed: float in [6.0, 16.0]:
		for kind: Array in [["hood", Vector3(1.6, 0.1, 1.6), 22.0], ["fender on its edge", Vector3(0.1, 0.7, 1.1), 14.0]]:
			cleanup()
			_ground()

			var seen: Dictionary = await _over_a_part(speed, kind[1], kind[2])

			var what := "%s at %d m/s: %s" % [kind[0], speed, seen]
			assert_true(seen.solid and seen.past < -25.0, "stopped by a " + what)
			assert_true((seen.ridden or seen.flew > 0.5) and seen.stands < 0.3, "went through a " + what)
			assert_true(seen.lift < 0.25 and seen.aside < 0.6, "thrown by a " + what)
			assert_true(seen.highest < 1.5 and seen.flew < 12.0 and seen.depth > -0.1, "flung or buried a " + what)
			assert_almost(seen.health, 100.0, "the nose after a " + what, 0.01)


func test_truck_handbrake_locks_the_rears_in_a_third_of_a_second_against_the_engine() -> void:
	_ground()
	var truck := _truck()
	await physics_frames(TICKS_PER_SECOND)
	truck.linear_velocity = -truck.global_basis.z * 15.0
	await physics_frames(TICKS_PER_SECOND / 2)

	var took := INF
	var front := 0.0
	for tick in TICKS_PER_SECOND:
		truck.set_driver_input(0.5, 0.0, 0.0, true)
		await tree.physics_frame
		if took == INF and maxf(truck.get_wheel_slip(2).x, truck.get_wheel_slip(3).x) < -0.95:
			took = (tick + 1.0) / TICKS_PER_SECOND
			front = minf(truck.get_wheel_slip(0).x, truck.get_wheel_slip(1).x)

	assert_true(took <= 0.34, "took %.2f s" % took)
	assert_true(front > -0.3, "the front tires slip by %.2f" % front)


func test_truck_has_no_second_engine_under_its_hood() -> void:
	var truck := _truck()

	assert_true(truck.get_node_or_null(^"Details/Frame") != null, "no frame, so no blown V8 either")
	assert_true(truck.get_node_or_null(^"Details/EngineBay") == null and truck.get_node_or_null(^"Details/RunningGear") == null, "an ordinary car's engine as well")
