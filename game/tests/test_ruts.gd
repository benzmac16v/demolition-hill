# SPDX-License-Identifier: GPL-3.0-or-later
# Ruts under real cars: the wheels dig them, sit in them and are led by them,
# and guests drive on the host's.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const BOT := preload("res://scripts/vehicle/bot_base.gd")
const LOOSE := 7.0  # m from the middle, out on the cushion


func _track(paving := RaceTrack.Paving.DIRT, layout := RaceTrack.Layout.OVAL) -> RaceTrack:
	var track := RaceTrack.new()
	track.paving = paving
	track.layout = layout
	spawn(track)
	return track


func _car(track: RaceTrack, along: float, lateral: float) -> DHVehicle:
	var car: DHVehicle = SEDAN.instantiate()
	car.transform = track.transform_at(along, lateral).translated(Vector3.UP * 0.7)
	spawn(car)
	return car


func _depth(track: RaceTrack, along: float, lateral: float) -> float:
	return track.ruts.ground.get_rut_depth(track.point_at(along, lateral))


## Across the lap, every 10 cm.
func _across(track: RaceTrack) -> Array:
	return range(-20, 21).map(func(step: int) -> float: return _depth(track, 14.0, LOOSE + step * 0.1))


## Digs a groove along the lap by driving nothing over it but news of it.
func _dig(track: RaceTrack, lateral: float, metres: float) -> void:
	var ground := track.ruts.ground
	var columns := ground.get_rut_columns()
	var column := int((lateral / track.track_width + 0.5) * columns)
	for piece in ground.get_rut_rows() / 8:
		var news := PackedByteArray([piece & 0xFF, piece >> 8])
		for row in 8:
			news.append_array([column - 1, 3])
			for i in 3:
				news.append(128 + int(metres * 1000.0))
			news.append_array([columns - column - 2, 0])
		assert_true(ground.hear_ruts(news), "piece %d wasn't taken" % piece)


func test_only_ground_that_gives_way_has_ruts() -> void:
	assert_true(_track(RaceTrack.Paving.DIRT).ruts != null, "none on clay")
	assert_true(_track(RaceTrack.Paving.SNOW).ruts != null, "none on snow")
	assert_true(_track(RaceTrack.Paving.PAVED).ruts == null, "ruts in pavement")


func test_a_driven_car_leaves_ruts_where_its_wheels_went() -> void:
	# Arrange
	var track := _track(RaceTrack.Paving.SNOW)
	var car := _car(track, 10.0, LOOSE)
	await physics_frames(60)
	var under := {}

	# Act
	for tick in 360:
		car.set_driver_input(0.6, 0.0, 0.0, false)
		await physics_frames(1)
		if tick > 120 and tick % 20 == 0:
			for wheel in 4:
				under[car.get_wheel_contact_point(wheel)] = true

	# Assert
	var total := 0.0
	for point: Vector3 in under:
		total += track.ruts.ground.get_rut_depth(point)
	assert_true(total / under.size() > 0.03, "only %.3f m deep" % (total / under.size()))


func test_a_car_sits_lower_in_ruts() -> void:
	# Arrange
	var track := _track()
	var car := _car(track, 40.0, 2.0)
	await physics_frames(180)
	var before := car.global_position.y
	var half := absf(track.where(car).y - track.track_coords(track.to_local(car.get_wheel_contact_point(1))).y)

	# Act
	for side in [-half, half]:
		_dig(track, 2.0 + side, 0.05)
	await physics_frames(180)

	# Assert
	var sank := before - car.global_position.y
	assert_true(sank > 0.02 and sank < 0.06, "sank %.3f m" % sank)


func test_a_wheel_in_ruts_is_held_back_and_shaken_but_the_car_drives_on() -> void:
	# Arrange
	var track := _track()
	for lateral in [1.2, 1.4, 2.6, 2.8]:
		_dig(track, lateral, 0.045)
	var car := _car(track, 10.0, 2.0)
	await physics_frames(60)

	# Act
	for tick in 480:
		car.set_driver_input(0.8, 0.0, 0.0, false)
		await physics_frames(1)

	# Assert
	assert_true(car.linear_velocity.length() > 8.0, "only %.1f m/s" % car.linear_velocity.length())
	assert_true(car.global_basis.y.y > 0.98, "it leans over")


func test_a_dug_in_car_can_drive_out() -> void:
	# Arrange: spinning its wheels against something that won't move
	var track := _track(RaceTrack.Paving.SNOW)
	var car := _car(track, 20.0, LOOSE)
	await physics_frames(60)
	for tick in 480:
		car.set_driver_input(1.0, 0.0, 0.0, false)
		await physics_frames(1)
		car.linear_velocity = Vector3(0.0, car.linear_velocity.y, 0.0)
	var from := car.global_position
	var deepest := 0.0
	for wheel in 4:
		deepest = maxf(deepest, track.ruts.ground.get_rut_depth(car.get_wheel_contact_point(wheel)))

	# Act
	for tick in 1200:
		car.set_driver_input(0.8, 0.0, 0.0, false)
		await physics_frames(1)

	# Assert
	assert_true(deepest > 0.06, "the holes are only %.3f m" % deepest)
	assert_true(from.distance_to(car.global_position) > 4.0, "still there after 10 s")


func test_guests_get_the_hosts_ruts_and_dig_none_of_their_own() -> void:
	# Arrange
	var host := _track(RaceTrack.Paving.SNOW)
	var guest := _track(RaceTrack.Paving.SNOW)
	guest.position.y = 50.0
	guest.ruts.ground.set_ruts_from_host(true)
	var car := _car(host, 10.0, LOOSE)
	var copy := _car(guest, 10.0, LOOSE)
	copy.global_position.y += 50.0
	await physics_frames(60)
	var untouched := _across(guest)

	# Act
	for tick in 360:
		car.set_driver_input(0.6, 0.0, 0.0, false)
		copy.set_driver_input(0.6, 0.0, 0.0, false)
		await physics_frames(1)
	var own := _across(guest) != untouched
	var pieces := 0
	while pieces < 2000:
		var news := host.ruts.ground.tell_ruts()
		if news.is_empty():
			break
		assert_true(guest.ruts.ground.hear_ruts(news), "news refused")
		pieces += 1

	# Assert
	assert_true(not own, "the guest dug some of its own")
	assert_true(_across(host) != untouched, "the host didn't dig any")
	assert_true(pieces > 0, "nothing to tell")
	var theirs := _across(host)
	var ours := _across(guest)
	for i in ours.size():
		assert_almost(ours[i], theirs[i], "%d dm across" % i, 0.003)


func test_broken_news_changes_nothing() -> void:
	var track := _track()
	var before := _depth(track, 40.0, 2.0)

	for news in [PackedByteArray(), PackedByteArray([1]), PackedByteArray([0xFF, 0xFF, 0, 1, 200]), PackedByteArray([0, 0, 0, 9, 1])]:
		assert_true(not track.ruts.ground.hear_ruts(news), "took %s" % news)

	assert_true(_depth(track, 40.0, 2.0) == before, "something changed")


func test_the_shader_gets_the_map_the_wheels_feel() -> void:
	# Arrange
	var track := _track(RaceTrack.Paving.DIRT, RaceTrack.Layout.ARENA)
	var ground := track.ruts.ground
	var point := track.point_at(30.0, 2.0)
	var area := ground.get_rut_area()

	# Act
	var image := track.ruts.texture.get_image()

	# Assert
	assert_true(ground.are_ruts_from_above(), "an arena isn't mapped from above")
	var u := (point.x - area.position.x) / area.size.x * image.get_width() - 0.5
	var v := (point.z - area.position.y) / area.size.y * image.get_height() - 0.5
	var at := Vector2i(int(u), int(v))
	var part := Vector2(u - at.x, v - at.y)
	var top := lerpf(image.get_pixelv(at).r, image.get_pixelv(at + Vector2i(1, 0)).r, part.x)
	var bottom := lerpf(image.get_pixelv(at + Vector2i(0, 1)).r, image.get_pixelv(at + Vector2i(1, 1)).r, part.x)
	assert_almost(lerpf(top, bottom, part.y), ground.get_rut_depth(point), "drawn and driven depth", 0.004)


func test_a_dug_in_bot_rocks_back() -> void:
	# Arrange
	var track := _track(RaceTrack.Paving.SNOW)
	var car: DHVehicle = SEDAN.instantiate()
	car.transform = track.transform_at(20.0, LOOSE).translated(Vector3.UP * 0.7)
	var bot := BOT.new()
	bot.track = track
	car.add_child(bot)
	spawn(car)
	bot.set_physics_process(false)
	await physics_frames(2)
	var backed := false

	# Act
	bot._stuck_for = BOT.ROCK_AFTER + 0.1
	backed = bot._rocks_free(0.01)
	var brakes: float = car.get_driver_input()[1]
	bot._stuck_for = 0.0
	for tick in 200:
		bot._rocks_free(0.01)

	# Assert
	assert_true(backed and brakes > 0.5, "it didn't back up")
	assert_true(not bot._rocks_free(0.01), "it never goes on")
