# SPDX-License-Identifier: GPL-3.0-or-later
# Time of day and weather: every combination has a look, rain makes the
# ground as slick as it's drawn, and picks from the network are checked.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const LOBBY := preload("res://scenes/menu/lobby_panel.gd")
const WET_ASPHALT := 11
const MUD := 2


func _round(picks: Dictionary) -> Node:
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = 0
	Game.round_config = picks
	spawn(round_node)
	Game.round_config = {}
	return round_node


## Average grip at many places on the track.
func _grip(paving: int, weather: int) -> float:
	var track := RaceTrack.new()
	track.paving = paving
	track.weather = weather
	spawn(track)
	var ground := TrackGround.build(track)
	var sum := 0.0
	for i in 200:
		sum += ground.get_friction(track.point_at(track.lap_length() * i / 200.0, -6.0 + (i % 7) * 2.0), 0, Tires.PACE)
	track.free()
	return sum / 200.0


func test_every_combination_has_a_complete_look() -> void:
	for daytime in Conditions.DAYTIME_NAMES.size():
		for weather in Conditions.WEATHER_NAMES.size():
			var look := Conditions.look(daytime, weather)
			var title := Conditions.describe(daytime, weather)
			assert_true(ResourceLoader.exists(look.sky), "%s: no sky" % title)
			for key in ["sky_energy", "sun", "sun_color", "sun_energy", "ambient", "fog_color", "fog", "fog_over_sky", "lamps", "contrast"]:
				assert_true(look.has(key), "%s: no %s" % [title, key])
			assert_true(FairDressing.panorama_direction(look.sun).y > 0.0, "%s: light from under the ground" % title)


func test_looking_up_the_weather_leaves_the_table_alone() -> void:
	var before := str(Conditions.CLEAR)

	Conditions.look(Conditions.Daytime.DAY, Conditions.Weather.RAIN)

	assert_true(str(Conditions.CLEAR) == before, "the table changed")


func test_rain_takes_grip_as_much_as_the_drivers_expect() -> void:
	for paving in [RaceTrack.Paving.DIRT, RaceTrack.Paving.PAVED]:
		var share := _grip(paving, Conditions.Weather.RAIN) / _grip(paving, Conditions.Weather.CLEAR)

		assert_true(share < 0.95, "%s: rain changes nothing" % RaceTrack.PAVING_NAMES[paving])
		assert_almost(share, Conditions.RAIN_GRIP[paving], RaceTrack.PAVING_NAMES[paving], 0.06)


func test_fog_and_falling_snow_leave_the_grip_alone() -> void:
	assert_almost(_grip(0, Conditions.Weather.FOG), _grip(0, Conditions.Weather.CLEAR), "fog", 1e-6)
	assert_almost(_grip(2, Conditions.Weather.RAIN), _grip(2, Conditions.Weather.CLEAR), "snowfall", 1e-6)


func test_rain_is_drawn_where_the_tyres_feel_it() -> void:
	for paving in [RaceTrack.Paving.DIRT, RaceTrack.Paving.PAVED]:
		var track := RaceTrack.new()
		track.paving = paving
		track.weather = Conditions.Weather.RAIN
		spawn(track)
		var material: ShaderMaterial = track.get_node("TrackSurface").material_override

		assert_true(material.get_shader_parameter("raining") == 1.0, "drawn dry")
		assert_true(material.get_shader_parameter("patches") == SurfaceMaterials.RAIN_PATCHES, "puddles elsewhere")
		track.free()


func test_wet_road_throws_spray_not_smoke_and_rain_lays_the_dust() -> void:
	var spray := CarEffects.thrown_up(WET_ASPHALT, 20.0, Vector2(0.9, 0.5))
	assert_true(spray.y > 0.5 and spray.z == 0.0, "thrown up: %s" % spray)
	assert_true(CarEffects.thrown_up(0, 20.0, Vector2(0.9, 0.5), true).y == 0.0, "dust in the rain")
	assert_true(CarEffects.thrown_up(0, 20.0, Vector2(0.9, 0.5)).y > 0.0, "no dust in the dry")


func test_daylight_turns_the_lamps_off_and_night_turns_them_on() -> void:
	for pick in [[Conditions.Daytime.DAY, false], [Conditions.Daytime.NIGHT, true]]:
		var round_node := _round({"daytime": pick[0]})
		var lit: Array = round_node.get_node("FairDressing").find_children("*", "SpotLight3D", true, false).filter(func(lamp): return lamp.visible)

		assert_true(lit.is_empty() != pick[1], "%d lamps lit" % lit.size())
		assert_true(CarLights.lit == pick[1], "headlights wrong")
		round_node.free()


func test_haze_round_the_lamps_on_a_rainy_night_leaves_the_far_side_its_colour() -> void:
	# Arrange
	var round_node := _round({"daytime": Conditions.Daytime.NIGHT, "weather": Conditions.Weather.RAIN})

	# Act
	var env: Environment = round_node.get_node("WorldEnvironment").environment
	var hidden := 1.0 - exp(-env.volumetric_fog_density * env.volumetric_fog_length)

	# Assert
	assert_true(env.volumetric_fog_density > 0.0, "no glow round the lamps")
	assert_true(hidden < 0.1, "haze covers %.0f%% of what's far off" % (hidden * 100.0))
	round_node.free()


func test_it_rains_on_dirt_and_snows_on_snow() -> void:
	for pick in [[RaceTrack.Paving.DIRT, true], [RaceTrack.Paving.SNOW, false]]:
		var round_node := _round({"paving": pick[0], "weather": Conditions.Weather.RAIN})

		assert_true((round_node.find_child("Rain", true, false) != null) == pick[1], "wrong weather on %d" % pick[0])
		assert_true(CarEffects.raining == pick[1], "wrong ground")
		round_node.free()
	# Dry again for whoever comes next.
	_round({}).free()
	assert_true(not CarEffects.raining and CarLights.lit, "still raining")


func test_weather_from_the_network_is_checked() -> void:
	for raw in [99, -1, "rain", null, 1.5]:
		var round_node := _round({"weather": raw, "daytime": raw})

		assert_true(round_node.get_node("Track").weather == Conditions.Weather.CLEAR, "took %s" % [raw])
		assert_true(round_node.get_node("FairDressing").daytime == Conditions.Daytime.NIGHT, "took %s" % [raw])
		round_node.free()


func test_lobby_says_what_the_weather_will_be() -> void:
	var text: String = LOBBY.describe({"contest": 1, "daytime": 1, "weather": 1, "bots": 0})

	assert_true("at sunset, rain" in text, text)


func test_floodlights_at_night_are_racks_of_lamps_with_a_soft_shine() -> void:
	# Arrange
	var round_node := _round({"daytime": Conditions.Daytime.NIGHT})

	# Act
	var tower: Node = round_node.find_child("Tower0", true, false)

	# Assert
	var rack := (tower.find_child("Lamps", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	var shine := rack.emission_texture.get_image()
	var spot := tower.find_children("*", "SpotLight3D", true, false)[0] as SpotLight3D
	assert_true(shine.get_pixel(0, 0).r < 0.01, "the whole panel glows")
	assert_true(shine.get_pixel(24, 24).r > 0.9, "no bulb in the first reflector")
	assert_true(spot.light_specular < 0.5, "paint mirrors the lamp at %.2f" % spot.light_specular)
	round_node.free()


func test_glow_never_spreads_wide_round_the_lamps() -> void:
	for daytime in Conditions.Daytime.values():
		var round_node := _round({"daytime": daytime})
		var env: Environment = round_node.get_node("WorldEnvironment").environment
		assert_true(env.glow_intensity <= 0.2, "glow of %.2f" % env.glow_intensity)
		for level in [5, 6]:
			assert_true(env.get_glow_level(level) == 0.0, "halos at level %d" % level)
		round_node.free()


func test_photoreal_look_under_cloud_keeps_the_shade_as_light_as_without_it() -> void:
	# Arrange
	var before := Photoreal.by_default
	var plain := []
	var photoreal := []

	# Act
	for daytime: int in Conditions.Daytime.values():
		for weather: int in [Conditions.Weather.RAIN, Conditions.Weather.FOG]:
			Photoreal.by_default = false
			plain.append(Conditions.look(daytime, weather).ambient)
			Photoreal.by_default = true
			photoreal.append(Conditions.look(daytime, weather).ambient)
	Photoreal.by_default = before

	# Assert
	assert_true(photoreal == plain, "%s, not %s" % [photoreal, plain])
