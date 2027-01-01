# SPDX-License-Identifier: GPL-3.0-or-later
# What Ultra puts beyond the fence (PhotoSky).
extends "res://tests/test_base.gd"

const DAY := Conditions.Daytime.DAY
const NIGHT := Conditions.Daytime.NIGHT
const CLEAR := Conditions.Weather.CLEAR
const RAIN := Conditions.Weather.RAIN


func _land() -> Countryside:
	var track: RaceTrack = RaceTrack.new()
	spawn(track)
	var land := Countryside.new()
	spawn(land)
	land.build(track, Conditions.look(DAY, CLEAR), false, true)
	return land


func test_mood_any_daytime_and_weather_sets_every_sky_and_air_value() -> void:
	var wanted := ["band", "overhead", "cirrus", "lit", "shaded", "rim", "rain", "mist", "range", "glow",
		"town", "near", "far", "sunward", "density", "lamps"]
	for daytime: Conditions.Daytime in Conditions.Daytime.values():
		for weather: Conditions.Weather in Conditions.Weather.values():
			var found := PhotoSky.mood(daytime, weather)
			for key: String in wanted:
				assert_true(found.has(key), "no %s for %d in %d" % [key, daytime, weather])


func test_mood_rain_hangs_shafts_and_clear_weather_none() -> void:
	var wet := PhotoSky.mood(DAY, RAIN)
	var dry := PhotoSky.mood(DAY, CLEAR)

	assert_true(wet.rain > 0.0 and dry.rain == 0.0, "rain %f, dry %f" % [wet.rain, dry.rain])


func test_mood_only_dark_rounds_show_farm_lamps_brightly() -> void:
	var night: float = PhotoSky.mood(NIGHT, CLEAR).lamps
	var day: float = PhotoSky.mood(DAY, CLEAR).lamps

	assert_true(night == 1.0 and day == 0.0, "night %f, day %f" % [night, day])


func test_wood_at_across_the_hills_covers_some_and_leaves_most_open() -> void:
	var wooded := 0
	for x in 40:
		for z in 40:
			wooded += int(PhotoSky.wood_at(Vector2(x * 37.0 - 740.0, z * 37.0 - 740.0)) > 0.5)

	var share := wooded / 1600.0

	assert_true(share > 0.1 and share < 0.55, "%.2f of the land is wood" % share)


func test_farm_lamps_stand_clear_of_the_fairground() -> void:
	var land := _land()

	var found := PhotoSky.farm_lamps(land, 1.0)

	assert_true(found.size() >= PhotoSky.FARMS, "only %d lamps" % found.size())
	for lamp: Array in found:
		var at: Vector3 = lamp[0]
		assert_true(Vector2(at.x, at.z).length() > 150.0, "a farm lamp at the fair: %s" % at)


func test_woods_fill_the_far_hills_and_not_the_fair() -> void:
	var land := _land()
	var before := land.planted.size()

	var woods := land._woods(false)

	var added := land.planted.size() - before
	assert_true(added > PhotoSky.MORE_TREES * 0.9, "only %d trees" % added)
	assert_true(woods.size() == Countryside.SECTORS, "woods in %d sectors" % woods.size())
	for at: Vector3 in land.planted.slice(before):
		assert_true(Vector2(at.x, at.z).length() > Countryside.FAR, "a wood at the fair: %s" % at)


func test_woods_in_snow_are_thinner() -> void:
	var land := _land()
	var before := land.planted.size()

	land._woods(true)

	assert_true(land.planted.size() - before <= PhotoSky.MORE_TREES / 2, "%d trees" % (land.planted.size() - before))
