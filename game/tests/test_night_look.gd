# SPDX-License-Identifier: GPL-3.0-or-later
# Night lighting and open cabs: what each preset pays for, headlights that
# fail with the nose, and a cab that fits inside every body style.
extends "res://tests/test_base.gd"

const SETTINGS := preload("res://scripts/autoload/settings.gd")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")


func test_presets_only_high_and_medium_pay_for_lamp_shadows_and_far_headlights() -> void:
	var settings := SETTINGS.new()
	for quality in [SETTINGS.Quality.LOW, SETTINGS.Quality.DECK]:
		settings.set_quality(quality)
		assert_true(settings.shadowed_lights() == 0 and not settings.headlights(), "%s pays for lights" % SETTINGS.QUALITY_NAMES[quality])
	for quality in [SETTINGS.Quality.MEDIUM, SETTINGS.Quality.HIGH, SETTINGS.Quality.ULTRA]:
		settings.set_quality(quality)
		assert_true(settings.shadowed_lights() > 0 and settings.headlights(), "%s has no lamp shadows" % SETTINGS.QUALITY_NAMES[quality])
	settings.free()


func test_headlights_fail_as_the_nose_is_smashed() -> void:
	assert_almost(CarLights.strength(100.0, true), 1.0, "fresh car", 1e-6)
	assert_almost(CarLights.strength(30.0, true), 0.5, "one lamp gone", 1e-6)
	assert_almost(CarLights.strength(5.0, true), 0.0, "nose flattened", 1e-6)
	assert_almost(CarLights.strength(100.0, false), 0.0, "dead car", 1e-6)


func test_beams_sit_at_the_lamps_of_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange / Act
		var car: Car = SEDAN.instantiate()
		car.body_style = style
		car.freeze = true
		spawn(car)
		var lamps := CarLights.lamps_of(car.get_node("Details/Lamps"))
		var nose: float = -CarBodyBuilder.profile(style).length * 0.5

		# Assert
		var title: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(lamps[0].x < -0.4 and lamps[1].x > 0.4, "%s: lamps at %s" % [title, lamps])
		assert_true(absf(lamps[0].z - nose) < 0.35 and absf(lamps[0].y - lamps[1].y) < 0.02, "%s: lamps at %s" % [title, lamps])
		car.free()


func test_left_beam_goes_out_first_and_neither_shines_by_day() -> void:
	for pick: Array in [[100.0, true, true, true], [30.0, true, false, true], [5.0, true, false, false], [100.0, false, false, false]]:
		# Arrange
		CarLights.lit = pick[1]
		var car: Car = SEDAN.instantiate()
		car.freeze = true
		CarLights.followed = car  # lit on every preset
		spawn(car)
		var state: PackedByteArray = car.get_damage_state()
		state[Car.Zone.FRONT] = roundi(pick[0])
		car.set_damage_state(state)

		# Act
		for i in 2:
			await tree.process_frame

		# Assert
		var lights := car.get_node("Lights")
		var shown := [lights.get_node("BeamLeft").visible, lights.get_node("BeamRight").visible]
		assert_true(shown == [pick[2], pick[3]], "%s: beams %s" % [pick, shown])
		car.free()
	CarLights.lit = true


func test_low_presets_light_the_road_only_for_the_followed_car() -> void:
	var before: int = Settings.quality
	for quality in [SETTINGS.Quality.DECK, SETTINGS.Quality.HIGH]:
		# Arrange
		Settings.quality = quality
		var cars: Array[Car] = []
		for i in 2:
			var car: Car = SEDAN.instantiate()
			car.freeze = true
			cars.append(spawn(car))
		CarLights.followed = cars[0]

		# Act
		for i in 2:
			await tree.process_frame

		# Assert
		assert_true(cars[0].get_node("Lights/BeamRight").visible, "followed car is dark")
		assert_true(cars[1].get_node("Lights/BeamRight").visible == (quality == SETTINGS.Quality.HIGH), "wrong car lit on %s" % SETTINGS.QUALITY_NAMES[quality])
		if quality == SETTINGS.Quality.HIGH:
			var share := _light_thrown(cars[1]) / _light_thrown(cars[0])
			assert_true(share > 0.0 and share * 15.0 < 4.0, "the pack burns out the road")
		assert_true(cars[1].get_node("Lights/Glare").visible, "no glare on %s" % SETTINGS.QUALITY_NAMES[quality])
		for car in cars:
			car.free()
	Settings.quality = before


func _light_thrown(car: Car) -> float:
	var sum := 0.0
	for beam: SpotLight3D in [car.get_node("Lights/BeamLeft"), car.get_node("Lights/BeamRight")]:
		sum += beam.light_energy if beam.visible else 0.0
	return sum


func test_pack_cars_join_their_beams_until_a_lamp_breaks() -> void:
	var before: int = Settings.quality
	Settings.quality = SETTINGS.Quality.HIGH
	CarLights.followed = null
	for pick: Array in [[100.0, false, true], [30.0, false, false]]:
		# Arrange
		var car: Car = SEDAN.instantiate()
		car.freeze = true
		spawn(car)
		var state: PackedByteArray = car.get_damage_state()
		state[Car.Zone.FRONT] = roundi(pick[0])
		car.set_damage_state(state)

		# Act
		for i in 2:
			await tree.process_frame

		# Assert
		var right: SpotLight3D = car.get_node("Lights/BeamRight")
		assert_true(right.visible and car.get_node("Lights/BeamLeft").visible == pick[1], "nose %d: wrong beams" % pick[0])
		assert_true((absf(right.position.x) < 0.1) == pick[2], "nose %d: beam from %.2f" % [pick[0], right.position.x])
		car.free()
	Settings.quality = before


func test_cab_stays_under_the_roof_in_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange
		var p := CarBodyBuilder.profile(style)
		var parts := CarParts.new()
		var details := Node3D.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 1

		# Act
		CarBodyBuilder._add_cage(parts, p, Vector4.ZERO, rng)
		var cab := CabInterior.install(details, null, p, Vector4.ZERO, false, rng)
		var bounds := parts.dark.commit().get_aabb().merge(cab.mesh.get_aabb())
		details.free()

		# Assert
		var roof: float = CarBodyBuilder.cabin_position(p).y + p.cabin.height * 0.5 + 0.035
		var back: float = p.cabin.z + p.cabin.length * 0.5
		var name: String = CarBodyBuilder.STYLE_NAMES[style]
		assert_true(bounds.end.y < roof, "%s: cab pokes through the roof (%.2f > %.2f)" % [name, bounds.end.y, roof])
		assert_true(bounds.end.z < back and absf(bounds.position.x) < p.half_width, "%s: cab sticks out of the body" % name)


func test_grass_grows_only_inside_the_oval() -> void:
	# Arrange
	var track := RaceTrack.new()
	spawn(track)
	var grass := InfieldGrass.new()
	spawn(grass)

	# Act
	grass.build(track)

	# Assert: every patch is in reach of the infield, none out on the track's far side.
	assert_true(grass.get_child_count() > 50, "hardly any grass (%d patches)" % grass.get_child_count())
	for patch in grass.get_children():
		var lateral: float = track.track_coords((patch as Node3D).position).y
		assert_true(lateral < -track.track_width * 0.5 + InfieldGrass.PATCH * 0.75, "grass patch on the track (%.1f)" % lateral)


func test_ultra_beams_sit_higher_and_yellower_and_go_back_on_high() -> void:
	# Arrange
	var before: int = Settings.quality
	Settings.quality = SETTINGS.Quality.HIGH
	var car := _parked_car()
	await _frames()
	var beam: SpotLight3D = car.get_node("Lights/BeamRight")
	var high := [beam.position, beam.rotation, beam.light_color, beam.light_energy, beam.spot_range]
	assert_true(car.get_node_or_null("Lights/TailSpill") == null, "High pays for a tail light")

	# Act
	Settings.quality = SETTINGS.Quality.ULTRA
	await _frames()

	# Assert
	assert_true(beam.position.y > high[0].y + 1.0 and beam.rotation.x < high[1].x, "beam not aimed down from above")
	assert_true(beam.light_color.b < high[2].b and beam.light_energy > high[3], "beam no yellower or brighter")
	var spill: SpotLight3D = car.get_node("Lights/TailSpill")
	assert_true(spill.visible and not spill.shadow_enabled, "no cheap red light behind")

	# Act
	Settings.quality = SETTINGS.Quality.HIGH
	await _frames()

	# Assert
	assert_true([beam.position, beam.rotation, beam.light_color, beam.light_energy, beam.spot_range] == high, "High's beam changed")
	assert_true(not spill.visible, "red light left behind on High")
	car.free()
	Settings.quality = before


func test_ultra_brake_pedal_brightens_the_tail_light() -> void:
	# Arrange
	var before: int = Settings.quality
	Settings.quality = SETTINGS.Quality.ULTRA
	var car := _parked_car()
	await _frames()
	var spill: SpotLight3D = car.get_node("Lights/TailSpill")
	var running := spill.light_energy

	# Act
	car.set_driver_input(0.0, 1.0, 0.0, false)
	await _frames()

	# Assert
	assert_true(spill.light_energy > running * 2.0, "braking barely shows: %.2f" % spill.light_energy)
	car.free()
	Settings.quality = before


func test_brake_lamps_light_by_pedal_or_by_the_hosts_word_but_not_backing_up() -> void:
	# Arrange
	var car := _parked_car()

	# Act / Assert
	assert_true(not CarLights.is_braking(car), "lit with no pedal")
	car.remote_braking = true
	assert_true(CarLights.is_braking(car), "the host's word is ignored")
	assert_true(CarLights.braking_from(1.0, 12.0) and CarLights.braking_from(1.0, 0.0), "dark under braking")
	assert_true(not CarLights.braking_from(1.0, -3.0), "lit while reversing on the pedal")
	assert_true(not CarLights.braking_from(0.05, 12.0), "lit by a resting foot")
	car.free()


func test_tail_glow_is_brightest_braking_and_out_on_a_dead_car() -> void:
	assert_true(CarLights.tail_glow(true, true, true) > CarLights.tail_glow(true, false, true) * 2.0, "brakes hardly brighter")
	assert_true(CarLights.tail_glow(true, false, true) > CarLights.tail_glow(false, false, true), "no brighter at night")
	assert_almost(CarLights.tail_glow(true, true, false), 0.0, "dead car", 1e-6)


func test_tail_light_sits_at_the_red_lenses_of_every_style() -> void:
	for style in CarBodyBuilder.STYLE_NAMES.size():
		# Arrange
		var car := _parked_car(style)

		# Act
		var tail := CarLights.tail_of(car.get_node("Details/Lamps"))

		# Assert
		var back: float = CarBodyBuilder.profile(style).length * 0.5
		assert_true(absf(tail.z - back) < 0.35 and absf(tail.x) < 0.01, "%s: tail at %s" % [CarBodyBuilder.STYLE_NAMES[style], tail])
		car.free()


func test_ultra_floodlights_make_narrower_pools_than_high() -> void:
	# Arrange
	var before: int = Settings.quality
	var cones := {}
	for quality in [SETTINGS.Quality.HIGH, SETTINGS.Quality.ULTRA]:
		Settings.quality = quality

		# Act
		var root := Node3D.new()
		var track := RaceTrack.new()
		track.name = "Track"
		root.add_child(track)
		var dressing := FairDressing.new()
		root.add_child(dressing)
		spawn(root)
		var spot: SpotLight3D = dressing.get_node("Tower0").find_children("*", "SpotLight3D", true, false)[0]
		cones[quality] = [_light_on_ground(spot, 30.0) / _light_on_ground(spot, 0.0), spot.light_energy, spot.light_energy * spot.light_volumetric_fog_energy]
		cleanup()
	Settings.quality = before

	# Assert
	var high: Array = cones[SETTINGS.Quality.HIGH]
	var ultra: Array = cones[SETTINGS.Quality.ULTRA]
	assert_true(ultra[0] < high[0] * 0.8, "30 m on, %s and %s of the light under the tower" % [high[0], ultra[0]])
	assert_true(ultra[1] > high[1], "smaller but no brighter")
	assert_almost(ultra[2], high[2], "bigger halos round Ultra's lamps", 1e-3)


## What the engine's spotlight throws on level ground, `along` metres along the
## track from where the lamp's axis meets it.
func _light_on_ground(spot: SpotLight3D, along: float) -> float:
	var height := spot.global_position.y
	var axis := -spot.global_basis.z
	var at := spot.global_position + axis * (height / -axis.y) + axis.cross(Vector3.UP).normalized() * along
	var way := at - spot.global_position
	var far := way.length()
	var rim := (1.0 - way.normalized().dot(axis)) / (1.0 - cos(deg_to_rad(spot.spot_angle)))
	var reach := maxf(1.0 - pow(far / spot.spot_range, 4.0), 0.0)
	var cone := maxf(1.0 - pow(maxf(rim, 0.0001), spot.spot_angle_attenuation), 0.0)
	return spot.light_energy * cone * reach * reach * pow(far, -spot.spot_attenuation) * height / far


func test_ultra_floodlights_fade_out_with_no_edge_near_the_track() -> void:
	# Arrange: the rim as seen from the head of a tower 7 m or 17 m out.
	var lamp_height := 17.5
	var track := RaceTrack.new()
	var half := track.track_width * 0.5
	track.free()

	for out: float in [7.0, 17.0]:
		# Act
		var across := half + out - FairDressing.ULTRA_TOWER_AIM
		var axis := rad_to_deg(atan(across / lamp_height))

		# Assert: the foot is lit, and the rim lies well behind the tower.
		assert_true(FairDressing.ULTRA_TOWER_ANGLE - axis > 10.0, "%s m out: rim %s degrees past the foot" % [out, FairDressing.ULTRA_TOWER_ANGLE - axis])
	assert_true(FairDressing.ULTRA_TOWER_EDGE < 1.0, "a crisp rim")


func _parked_car(style := 0) -> Car:
	CarLights.lit = true
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.freeze = true
	return spawn(car)


func _frames() -> void:
	for i in 2:
		await tree.process_frame
