# SPDX-License-Identifier: GPL-3.0-or-later
# The switch for the photorealistic assets trial.
extends "res://tests/test_base.gd"


func test_photoreal_wanted_only_for_the_parts_asked_for() -> void:
	assert_true(not Photoreal.wanted("car", []), "on without being asked for")
	assert_true(Photoreal.wanted("car", ["--photoreal=car,fair"]), "asked for and off")
	assert_true(not Photoreal.wanted("ground", ["--photoreal=car,fair"]), "on, though only others were asked for")
	assert_true(Photoreal.wanted("ground", ["--photoreal=all"]), "all left one out")
	assert_true(not Photoreal.wanted("moon", ["--photoreal=all"]), "a part that doesn't exist")


func test_photoreal_light_every_daytime_has_a_look_and_its_sky_exists() -> void:
	assert_true(Conditions.PHOTOREAL.size() == Conditions.CLEAR.size(), "a time of day has no look of its own")
	for daytime in Conditions.PHOTOREAL.size():
		var look: Dictionary = Conditions.PHOTOREAL[daytime]
		for key: String in look:
			assert_true(Conditions.CLEAR[daytime].has(key) or key == "saturation", "%s isn't something a look has" % key)
		assert_true(ResourceLoader.exists(look.get("sky", Conditions.CLEAR[daytime].sky)), "sky %d is missing" % daytime)


func test_photoreal_dust_color_keeps_smoke_grey_and_makes_dirt_pale() -> void:
	var smoke := PhotoDust.color_of(CarEffects.SMOKE_COLOR)
	assert_true(is_equal_approx(smoke.r, CarEffects.SMOKE_COLOR.r) and smoke.a < CarEffects.SMOKE_COLOR.a, "smoke changed colour or got thicker")
	assert_true(PhotoDust.color_of(CarEffects.DUST_COLOR) == PhotoDust.CLAY, "dirt dust isn't clay")


func test_photoreal_dust_meshes_have_their_pictures() -> void:
	assert_true(PhotoDust.material().get_shader_parameter("right_left_up_cover") != null, "dust has no picture")
	assert_true((PhotoDust.spatter().material as ShaderMaterial).get_shader_parameter("sheet") != null, "mud has no picture")
	assert_true((PhotoDust.spatter(true).material as ShaderMaterial).get_shader_parameter("sheet") != null, "snow has no picture")
	assert_true(PhotoDust.clod().get_aabb().size.length() < 0.2, "a clod is as big as a brick")
