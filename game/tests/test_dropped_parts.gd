# SPDX-License-Identifier: GPL-3.0-or-later
# What lies on the track is in the way: what it does to cars, what they do to
# it, how much of it there can be, and that everyone online has it in one place.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PICKUP := preload("res://scenes/vehicles/pickup.tscn")
const TRAILER := preload("res://scenes/trailer/trailer.tscn")
const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const BUMPER := Vector3(1.9, 0.1, 0.55)
const HOOD := Vector3(1.6, 0.1, 1.6)
const DOOR := Vector3(0.1, 1.0, 1.1)
const WHEEL := Vector3(0.7, 0.24, 0.7)

var _place: Node3D


## Flat clay, with cars and parts of its own.
func _ground() -> Node3D:
	_place = Node3D.new()
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", 1)
	var collider := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(400.0, 4.0, 400.0)
	collider.shape = slab
	collider.position.y = -2.0
	ground.add_child(collider)
	_place.add_child(ground)
	spawn(_place)
	return _place


func _car(at := Vector3(0.0, 0.66, 0.0)) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = "Car%d" % _place.get_child_count()
	car.body_style = CarBodyBuilder.Style.SEDAN
	car.audio_enabled = false
	car.show_damage = true
	car.position = at
	car.can_sleep = false
	_place.add_child(car)
	return car


func _parts() -> DroppedParts:
	return DroppedParts.beside(_place)


func _part(size: Vector3, mass: float, at: Vector3, turn := Vector3.ZERO, shape: Shape3D = null) -> DroppedParts.Part:
	var body := RigidBody3D.new()
	_place.add_child(body)
	body.position = at
	body.rotation = turn
	return _parts().add(body, size, mass, null, -1, shape)


func _tire() -> CylinderShape3D:
	var shape := CylinderShape3D.new()
	shape.radius = WHEEL.x * 0.5
	shape.height = WHEEL.y
	return shape


## Sets the car going straight ahead once it and the parts have settled, and
## lets it roll past `to`. Returns what happened on the way.
func _roll(car: Car, speed: float, to: float) -> Dictionary:
	await physics_frames(150)
	var seen := {"lift": 0.0, "jolt": 0.0, "aside": 0.0}
	var stands := car.position.y
	car.linear_velocity = Vector3(0.0, 0.0, -speed)
	var last := car.linear_velocity
	for i in 120 * 30:
		await physics_frames(1)
		seen.lift = maxf(seen.lift, car.position.y - stands)
		seen.jolt = maxf(seen.jolt, (car.linear_velocity - last).length() * car.mass)
		seen.aside = maxf(seen.aside, absf(car.position.x))
		last = car.linear_velocity
		if car.position.z < to or last.length() < 0.2:
			break
	seen.speed = -car.linear_velocity.z
	seen.yaw = absf(rad_to_deg(car.rotation.y))
	return seen


func test_car_into_a_dropped_bumper_moves_it_and_loses_a_little_speed() -> void:
	# Arrange: the same run with nothing there, to compare.
	_ground()
	var clear: Dictionary = await _roll(_car(), 13.0, -30.0)
	_place.free()
	_ground()
	var car := _car()
	var bumper := _part(BUMPER, 22.0, Vector3(0.0, 0.1, -15.0))

	# Act
	var seen: Dictionary = await _roll(car, 13.0, -30.0)
	await physics_frames(60)

	# Assert
	var moved := bumper.body.position.distance_to(Vector3(0.0, 0.05, -15.0))
	assert_true(moved > 0.2, "it moved %.2f m" % moved)
	assert_true(clear.speed - seen.speed > 0.1 and clear.speed - seen.speed < 1.5, "it cost %.2f m/s" % (clear.speed - seen.speed))


func test_car_over_a_hood_feels_a_bump_and_keeps_its_line() -> void:
	# Arrange: under the right wheels only.
	_ground()
	var car := _car()
	_part(HOOD, 22.0, Vector3(0.8, 0.1, -15.0))

	# Act
	var seen: Dictionary = await _roll(car, 13.0, -30.0)

	# Assert
	assert_true(seen.lift > 0.01 and seen.lift < 0.2, "the car rose %.3f m" % seen.lift)
	assert_true(seen.aside < 0.8 and seen.yaw < 4.0, "thrown off line: %.2f m, %.1f degrees" % [seen.aside, seen.yaw])


func test_wheels_meeting_a_loose_wheel_never_launch_the_car() -> void:
	for speed: float in [4.0, 13.0, 25.0]:
		for lying: bool in [true, false]:
			# Arrange: right in a wheel's way, flat or on its tread.
			_ground()
			var car := _car()
			var wheel := _part(WHEEL, 24.0, Vector3(0.8, 0.4, -15.0), Vector3.ZERO if lying else Vector3(0.0, 0.0, PI / 2.0), _tire())

			# Act
			var seen: Dictionary = await _roll(car, speed, -35.0)

			# Assert: no tick gives more than stopping 24 kg twice over would.
			var what := "%d m/s, %s" % [speed, "lying" if lying else "standing"]
			assert_true(seen.jolt < 24.0 * speed * 2.0 + 900.0, "%s: a jolt of %.0f N s" % [what, seen.jolt])
			assert_true(seen.lift < 0.5, "%s: the car rose %.2f m" % [what, seen.lift])
			assert_true(wheel.body.linear_velocity.length() < 40.0 and wheel.body.position.is_finite() and wheel.body.position.y > -0.1, "%s: the wheel is off its head" % what)
			_place.free()


func test_parts_come_to_rest_and_sleep() -> void:
	# Arrange / Act
	_ground()
	var hood := _part(HOOD, 22.0, Vector3(0.0, 1.5, 0.0), Vector3(0.7, 0.2, 0.4))
	var wheel := _part(WHEEL, 24.0, Vector3(6.0, 1.5, 0.0), Vector3(0.3, 0.0, 0.5), _tire())
	hood.body.linear_velocity = Vector3(0.0, 1.0, -9.0)
	hood.body.angular_velocity = Vector3(4.0, 3.0, 2.0)
	await physics_frames(120 * 12)

	# Assert
	assert_true(hood.body.sleeping and wheel.body.sleeping, "still awake after 12 s: hood %s, wheel %s" % [not hood.body.sleeping, not wheel.body.sleeping])
	assert_true(_parts().awake_count() == 0, "%d still looked after" % _parts().awake_count())
	assert_true(hood.body.position.y > 0.0 and hood.body.position.y < 0.15, "the hood lies at %.2f m" % hood.body.position.y)


func test_oldest_parts_become_scenery_past_the_limit() -> void:
	# Arrange
	_ground()
	var first := _part(BUMPER, 22.0, Vector3(-50.0, 0.06, 0.0))
	for i in DroppedParts.SOLID_LIMIT - 1:
		_part(BUMPER, 22.0, Vector3(-46.0 + (i % 16) * 3.0, 0.06, 2.0 + i / 16 * 2.0))
	await physics_frames(240)
	assert_true(not first.scenery, "gone before the limit")

	# Act
	_part(BUMPER, 22.0, Vector3(0.0, 0.06, -20.0))

	# Assert
	assert_true(_parts().solid_count() == DroppedParts.SOLID_LIMIT, "%d solid" % _parts().solid_count())
	assert_true(first.scenery and first.body.freeze and first.body.collision_layer == 0 and is_instance_valid(first.body), "the oldest isn't scenery")


func test_a_standing_door_knocks_the_car_without_folding_its_nose() -> void:
	# Arrange
	_ground()
	var car := _car()
	_part(DOOR, 30.0, Vector3(0.0, 0.5, -15.0), Vector3(0.0, PI / 2.0, 0.0))
	var knocks := []
	car.impacted.connect(func(_at: Vector3, _normal: Vector3, _impulse: float, damage: float) -> void: knocks.append(damage))

	# Act
	await _roll(car, 20.0, -30.0)

	# Assert: a scrape for the eye, a point or so of health, and no dent.
	var lost := 100.0 - car.get_zone_health(Car.Zone.FRONT)
	assert_true(not knocks.is_empty() and knocks.max() == 0.0, "knocks: %s" % [knocks])
	assert_true(lost > 0.5 and lost < 2.0 * DroppedParts.KNOCK_MOST, "the front lost %.1f" % lost)
	assert_true(car.get_dent(0, 0.0) < 0.01, "the nose folded %.2f m" % car.get_dent(0, 0.0))


func test_knock_damage_grows_with_weight_and_speed_up_to_a_limit() -> void:
	assert_almost(DroppedParts.knock_damage(10.0 * 5.0), 0.0, "a fender at walking pace did damage")
	assert_true(DroppedParts.knock_damage(10.0 * 13.4) < DroppedParts.knock_damage(24.0 * 13.4), "a wheel does no more than a fender")
	assert_almost(DroppedParts.knock_damage(1e6), DroppedParts.KNOCK_MOST, "no limit")


func test_debris_never_finishes_a_car_off() -> void:
	# Arrange: an engine on its last legs.
	_ground()
	var car := _car()
	var health := car.get_damage_state()
	health[Car.Zone.ENGINE] = 4
	car.set_damage_state(health)
	_part(WHEEL, 24.0, Vector3(0.0, 0.4, -15.0), Vector3(0.0, 0.0, PI / 2.0), _tire())

	# Act
	await _roll(car, 25.0, -30.0)

	# Assert
	assert_true(car.is_alive(), "a loose wheel wrecked it")


## How fast sideways or along a parked car gets when everything gives way at once.
func _kicked(with_parts: bool) -> float:
	_ground()
	var car := _car()
	if not with_parts:
		car.get_node("LooseParts").free()
	car.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(150)
	var health := car.get_damage_state()
	for zone in [Car.Zone.FRONT, Car.Zone.REAR, Car.Zone.LEFT, Car.Zone.RIGHT]:
		health[zone] = 0
	car.set_damage_state(health)
	var fastest := 0.0
	for i in 480:
		await physics_frames(1)
		fastest = maxf(fastest, (car.linear_velocity * Vector3(1.0, 0.0, 1.0)).length())
	return fastest


func test_pieces_falling_off_dont_kick_their_own_car() -> void:
	# Arrange / Act: a car that drops on its broken springs, without and with parts.
	var alone := await _kicked(false)
	_place.free()
	var among := await _kicked(true)

	# Assert
	assert_true(_parts().all().size() >= 8, "only %d pieces came off" % _parts().all().size())
	assert_true(among < alone + 0.3, "the car was kicked: %.2f m/s instead of %.2f" % [among, alone])
	for part in _parts().all():
		assert_true(part.body.position.y > -0.1, "%s fell through the ground" % part.body.name)


func test_a_part_under_the_edge_of_a_standing_tire_doesnt_lift_the_car() -> void:
	# Arrange
	_ground()
	var car := _car()
	car.set_driver_input(0.0, 0.0, 0.0, true)
	await physics_frames(150)
	var stands := car.position.y
	var foot: Vector3 = car.get_wheel_transform(1).origin

	# Act: its middle under the tire, then only its edge, in front and beside
	for off: Vector3 in [Vector3.ZERO, Vector3(0.0, 0.0, -1.05), Vector3(0.95, 0.0, 0.0)]:
		var fender := _part(Vector3(1.5, 0.1, 1.5), 10.0, car.to_global(Vector3(foot.x, -0.5, foot.z) + off))
		await physics_frames(180)

		# Assert
		assert_true(absf(car.position.y - stands) < 0.01, "%s: lifted %.3f m" % [off, car.position.y - stands])
		assert_true(not fender.solid, "%s: solid with a tire on it" % off)


func test_tires_dont_climb_a_fender_on_its_edge() -> void:
	# Arrange
	_ground()
	var car := _car()
	var fender := _part(Vector3(0.1, 0.7, 1.6), 10.0, Vector3(0.8, 0.36, -15.0))

	# Act
	var seen: Dictionary = await _roll(car, 20.0, -14.0)

	# Assert
	assert_true(fender.body.global_basis.y.y < 0.9 or fender.body.collision_layer == DroppedParts.STANDING, "tires see it")
	assert_true(seen.lift < 0.15, "the car rose %.2f m" % seen.lift)


func test_a_piece_lost_again_after_a_repair_replaces_the_first() -> void:
	# Arrange
	_ground()
	var car := _car()
	var loose: LooseParts = car.get_node("LooseParts")
	var good := car.get_damage_state()
	var bad := good.duplicate()
	bad[Car.Zone.FRONT] = 0
	car.set_damage_state(bad)
	await physics_frames(20)
	var first := _parts().all().size()

	# Act
	car.set_damage_state(good)
	await physics_frames(20)
	car.set_damage_state(bad)
	await physics_frames(20)

	# Assert
	assert_true(loose.piece_state("FrontBumper") == LooseParts.State.GONE and first > 0, "nothing came off")
	assert_true(_parts().all().size() == first, "%d pieces, then %d" % [first, _parts().all().size()])


## The hardest jolt (m/s in a tick) a truck gets, rolling along at 10 m/s.
func _truck_jolt(door_in_its_way: bool) -> Dictionary:
	_ground()
	var truck: Car = PICKUP.instantiate()
	truck.audio_enabled = false
	truck.position = Vector3(0.0, 0.9, 0.0)
	_place.add_child(truck)
	var door: DroppedParts.Part = null
	if door_in_its_way:
		door = _part(DOOR, 30.0, Vector3(0.0, 0.5, -12.0), Vector3(0.0, PI / 2.0, 0.0))
	await physics_frames(150)
	truck.linear_velocity = Vector3(0.0, 0.0, -10.0)
	var jolt := 0.0
	var last := truck.linear_velocity
	for i in 180:
		await physics_frames(1)
		jolt = maxf(jolt, (truck.linear_velocity - last).length())
		last = truck.linear_velocity
	return {"jolt": jolt, "door": door.body.position.z if door != null else 0.0}


func test_truck_shoves_a_standing_door_without_feeling_it() -> void:
	# Arrange / Act
	var clear: Dictionary = await _truck_jolt(false)
	_place.free()
	var met: Dictionary = await _truck_jolt(true)

	# Assert
	assert_true(met.door < -13.0, "the door is still at %.1f m" % met.door)
	assert_true(met.jolt < clear.jolt + 0.005, "a jolt of %.3f m/s, %.3f without the door" % [met.jolt, clear.jolt])


func test_trailer_passes_over_parts() -> void:
	# Arrange
	_ground()
	var trailer: Trailer = TRAILER.instantiate()
	trailer.position = Vector3(0.0, 1.0, -30.0)
	_place.add_child(trailer)

	# Act
	var part := _part(HOOD, 22.0, Vector3(0.0, 0.1, -15.0))

	# Assert
	assert_true(trailer in part.body.get_collision_exceptions(), "the trailer runs into it")
	assert_true(trailer.wheel_collision_mask & DroppedParts.LAYER == 0, "its wheels climb it")


func test_bot_gets_past_a_door_lying_on_its_line() -> void:
	# Arrange: a bot on its way, with a door across its line and one on end behind that.
	var round_node := HILL_ROUND.instantiate()
	round_node.bot_count = 1
	round_node.round_seed = 5
	Game.round_config = {"contest": HILL.Contest.RACE}
	spawn(round_node)
	Game.round_config = {}
	round_node.countdown = 0.0
	var track: RaceTrack = round_node.get_node("Track")
	var car: Car = round_node.cars[1]
	_place = round_node
	await physics_frames(60)
	var place := track.transform_at(20.0, 0.0)
	car.respawn(place)
	var stuck := [0]
	car.get_node("Racer").stuck.connect(func() -> void: stuck[0] += 1)
	var flat := _part(Vector3(1.1, 0.1, 1.0), 30.0, Vector3.ZERO)
	flat.body.global_transform = track.transform_at(26.0, 0.0).translated(Vector3.UP * 0.15)
	var on_end := _part(DOOR, 30.0, Vector3.ZERO)
	on_end.body.global_transform = track.transform_at(32.0, 0.0).translated(Vector3.UP * 0.6).rotated_local(Vector3.UP, PI / 2.0)

	# Act
	var passed := 0.0
	for i in 120 * 12:
		await physics_frames(1)
		var here := track.where(car).x
		if here > 60.0 and here < 120.0:
			passed = i / 120.0
			break

	# Assert
	assert_true(passed > 0.0, "still at %.0f m after 12 s" % track.where(car).x)
	assert_true(stuck[0] == 0, "it asked to be put back")


# --- Online -----------------------------------------------------------------

## A host's car that has lost its nose, what it says about the parts, and where
## they are.
func _host_story() -> Dictionary:
	_ground()
	var car := _car()
	_parts().cars = [car]
	await physics_frames(60)
	var health := car.get_damage_state()
	health[Car.Zone.FRONT] = 0
	car.set_damage_state(health)
	await physics_frames(20)
	car.position.z += 30.0  # off its own hood
	var moving := _parts().tell(_parts().moving_near(car.position, 8), 100)
	await physics_frames(120 * 12)
	var news := _parts().take_settled(16)
	var story := {"moving": moving, "settled": _parts().tell(news, 2000), "places": {}, "health": health, "count": news.size()}
	for part in news:
		story.places[part.piece] = part.body.global_transform
	_place.free()
	return story


func _guest() -> Car:
	_ground()
	var car := _car()
	_parts().cars = [car]
	_parts().own_car = car
	_parts().bounds = Rect2(-60.0, -60.0, 120.0, 120.0)
	return car


func test_guest_has_parts_where_the_host_does() -> void:
	# Arrange
	var story: Dictionary = await _host_story()
	var car := _guest()
	await physics_frames(60)
	car.set_damage_state(story.health)
	await physics_frames(20)
	car.position.z += 30.0  # as the host's did

	# Act
	var moving_heard: bool = _parts().hear(story.moving)
	await physics_frames(30)
	var heard: bool = _parts().hear(story.settled)
	await physics_frames(240)

	# Assert
	assert_true(story.count >= 4 and moving_heard and heard, "only %d parts told of" % story.count)
	assert_true((story.settled as PackedByteArray).size() == 5 + 28 * int(story.count), "%d bytes" % story.settled.size())
	for part in _parts().all():
		var off := part.body.global_position.distance_to(story.places[part.piece].origin)
		var turned := rad_to_deg(part.body.global_basis.get_rotation_quaternion().angle_to(story.places[part.piece].basis.get_rotation_quaternion()))
		assert_true(off < 0.03 and turned < 1.5, "%s is %.3f m and %.1f degrees off" % [part.body.name, off, turned])
		assert_true(part.solid or not part.heavy, "%s isn't solid" % part.body.name)


func test_guest_goes_through_a_part_the_host_hasnt_told_of() -> void:
	# Arrange / Act
	var car := _guest()
	var health := car.get_damage_state()
	health[Car.Zone.FRONT] = 0
	car.set_damage_state(health)
	await physics_frames(240)

	# Assert
	assert_true(not _parts().all().is_empty(), "nothing fell off")
	for part in _parts().all():
		assert_true(part.body.collision_layer == 0 and car in part.body.get_collision_exceptions(), "%s is in the way" % part.body.name)


func test_guest_drops_what_the_host_has_on_the_ground() -> void:
	# Arrange: a guest whose car looks whole.
	var story: Dictionary = await _host_story()
	var car := _guest()
	await physics_frames(10)

	# Act
	_parts().hear(story.settled)
	await physics_frames(360)

	# Assert
	assert_true((car.get_node("LooseParts") as LooseParts).piece_state("FrontBumper") == LooseParts.State.GONE, "the bumper is still on")
	assert_true(_parts().all().size() == story.count, "%d parts here, %d there" % [_parts().all().size(), story.count])


func test_guest_puts_back_a_part_the_host_never_saw_move() -> void:
	# Arrange
	var story: Dictionary = await _host_story()
	var car := _guest()
	car.set_damage_state(story.health)
	await physics_frames(20)
	_parts().hear(story.settled)
	await physics_frames(240)
	var part: DroppedParts.Part = _parts().all().filter(func(p: DroppedParts.Part) -> bool: return p.heavy)[0]
	car.position = Vector3(40.0, 0.66, 40.0)

	# Act
	part.body.global_position += Vector3(1.0, 0.2, 0.0)
	part.body.sleeping = false
	await physics_frames(480)

	# Assert
	var off := part.body.global_position.distance_to(story.places[part.piece].origin)
	assert_true(off < 0.03, "still %.2f m off" % off)


func test_guest_ignores_older_news() -> void:
	# Arrange
	var story: Dictionary = await _host_story()
	var car := _guest()
	car.set_damage_state(story.health)
	await physics_frames(20)
	car.position.z += 30.0
	_parts().hear(story.settled)
	await physics_frames(240)

	# Act: what was sent while they still fell arrives last.
	_parts().hear(story.moving)
	await physics_frames(10)

	# Assert
	for part in _parts().all():
		assert_true(part.word_tick == 2000 and part.body.sleeping, "%s was set moving again" % part.body.name)


func test_nonsense_about_parts_is_rejected() -> void:
	# Arrange
	_guest()
	var ask := func(at: Vector3, whose: int, piece: int, how: int, speed := Vector3.ZERO) -> bool:
		var bytes := PackedByteArray([1, 0, 0, 0])
		bytes.append_array(DHSnapshotCodec.encode(PackedVector3Array([at]), PackedFloat32Array([0, 0, 0, 1]), PackedVector3Array([speed]),
			PackedVector3Array([Vector3.ZERO]), PackedByteArray([whose, piece, how, 0, 0, 0])))
		return _parts().hear(bytes)
	await physics_frames(2)

	# Act / Assert
	assert_true(ask.call(Vector3(1.0, 0.1, 1.0), 0, 0, 1), "good news was refused")
	assert_true(not ask.call(Vector3(200.0, 0.1, 1.0), 0, 0, 1), "a part off the track")
	assert_true(not ask.call(Vector3(1.0, 90.0, 1.0), 0, 0, 1), "a part in the sky")
	assert_true(not ask.call(Vector3(1.0, 0.1, 1.0), 1, 0, 1), "a car that isn't there")
	assert_true(not ask.call(Vector3(1.0, 0.1, 1.0), 0, 31, 1), "a piece the car hasn't got")
	assert_true(not ask.call(Vector3(1.0, 0.1, 1.0), 0, 0, 200), "an unknown state")
	assert_true(not ask.call(Vector3(1.0, 0.1, 1.0), 0, 0, 0, Vector3(500.0, 0.0, 0.0)), "a part at 500 m/s")
	assert_true(not _parts().hear(PackedByteArray()) and not _parts().hear(PackedByteArray([1, 0, 0, 0, 200, 7])), "scraps")


func test_host_names_the_nearest_moving_parts_first() -> void:
	# Arrange
	_ground()
	for i in 12:
		_part(BUMPER, 22.0, Vector3(i * 4.0, 2.0, 0.0))

	# Act
	var near := _parts().moving_near(Vector3.ZERO, 8)

	# Assert
	assert_true(near.size() == 8, "%d named" % near.size())
	assert_true(near[0].body.position.x < 1.0 and near[7].body.position.x < 30.0, "not the nearest")
