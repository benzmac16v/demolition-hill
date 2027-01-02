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


func test_drift_after_a_minute_carries_the_heaps_along_the_wind() -> void:
	var wind := Vector3(0.7, 0.0, 0.4)

	var found: Vector4 = PhotoSky.drift(60.0, wind)[&"dh_sky_heaps"]

	var expected := Vector2(0.7, 0.4) * PhotoSky.HEAPS_PACE * PhotoSky.HEAPS_SCALE * 60.0
	assert_true(Vector2(found.x, found.y).is_equal_approx(expected), "%s, not %s" % [found, expected])


func test_drift_of_the_high_layer_is_slower_than_of_the_heaps() -> void:
	var now := PhotoSky.drift(60.0, Vector3(0.7, 0.0, 0.4))
	var low: Vector4 = now[&"dh_sky_heaps"]
	var high: Vector4 = now[&"dh_sky_streaks"]

	# On the flat sky, not on the texture.
	var heaps := Vector2(low.x, low.y).length() / PhotoSky.HEAPS_SCALE
	var streaks := Vector2(fposmod(high.x + 0.5, 1.0) - 0.5, fposmod(high.y + 0.5, 1.0) - 0.5).length() / PhotoSky.STREAKS_SCALE

	assert_true(streaks > 0.0 and streaks < heaps * 0.6, "heaps %f, streaks %f" % [heaps, streaks])


func test_drift_in_still_air_leaves_the_clouds_where_they_were() -> void:
	var found := PhotoSky.drift(600.0, Vector3.ZERO)

	for name: StringName in found:
		assert_true(found[name] == Vector4.ZERO, "%s moved to %s" % [name, found[name]])


func test_drift_over_a_wrap_moves_the_texture_by_no_jump() -> void:
	# The widths after which the shader's every reading of an offset repeats:
	# see ultra_sky.gdshader.
	var periods := {&"dh_sky_heaps": Vector4(PhotoSky.HEAPS_WRAP, PhotoSky.HEAPS_WRAP, 1.0, 1.0),
		&"dh_sky_streaks": Vector4.ONE, &"dh_sky_band": Vector4.ONE}
	var wind := Vector3(0.7, 0.0, 0.4)
	var step := 5.0
	var before := PhotoSky.drift(0.0, wind)

	var worst := 0.0
	for i in range(1, 4000):
		var now := PhotoSky.drift(i * step, wind)
		for name: StringName in now:
			var moved: Vector4 = now[name] - before[name]
			for k in 4:
				var period: float = periods[name][k]
				worst = maxf(worst, absf(moved[k] - roundf(moved[k] / period) * period))
		before = now

	assert_true(worst < 0.02, "a step of %f texture widths" % worst)


func test_skyline_hides_a_low_lamp_behind_a_tree_and_not_a_high_one() -> void:
	var trees: Array[Vector3] = [Vector3(100.0, 0.0, 0.0)]
	var view := PhotoSky.skyline(trees, Vector3(0.0, 2.0, 0.0))

	var low := PhotoSky.clear_of(view, Vector3(400.0, 6.0, 0.0))
	var high := PhotoSky.clear_of(view, Vector3(400.0, 60.0, 0.0))
	var aside := PhotoSky.clear_of(view, Vector3(0.0, 6.0, 400.0))

	assert_true(not low and high and aside, "low %s, high %s, aside %s" % [low, high, aside])


func test_skyline_leaves_a_lamp_in_front_of_a_tree_in_sight() -> void:
	var trees: Array[Vector3] = [Vector3(300.0, 0.0, 0.0)]
	var view := PhotoSky.skyline(trees, Vector3(0.0, 2.0, 0.0))

	assert_true(PhotoSky.clear_of(view, Vector3(200.0, 6.0, 0.0)), "hidden by a tree behind it")


func test_farm_lamps_mostly_show_past_the_woods() -> void:
	var land := _land()
	land._woods(false)
	var views := PhotoSky.eyes(land).map(func(eye: Vector3) -> Dictionary: return PhotoSky.skyline(land.planted, eye))

	var seen := 0
	var found := PhotoSky.farm_lamps(land, 1.0)
	for lamp: Array in found:
		seen += int(views.any(func(view: Dictionary) -> bool: return PhotoSky.clear_of(view, lamp[0])))

	assert_true(seen > found.size() * 0.7, "%d of %d lamps show" % [seen, found.size()])


func test_drift_node_gives_reflections_the_clouds_only_now_and_then() -> void:
	var sky := ShaderMaterial.new()
	PhotoSky.dress(sky, DAY, CLEAR, Vector3.UP)
	var drift := PhotoSky.Drift.new(sky)
	spawn(drift)
	drift.process_mode = Node.PROCESS_MODE_DISABLED

	drift._process(PhotoSky.MIRROR_EVERY * 0.5)
	var soon: Variant = sky.get_shader_parameter("mirror_heaps")
	drift._process(PhotoSky.MIRROR_EVERY)
	var later: Variant = sky.get_shader_parameter("mirror_heaps")

	assert_true(soon == null and later == PhotoSky.drift(drift.seconds, PhotoPlume.WIND)[&"dh_sky_heaps"], "soon %s, later %s" % [soon, later])
