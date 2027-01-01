# SPDX-License-Identifier: GPL-3.0-or-later
# What the people who work in the infield wear in the photoreal trial.
extends "res://tests/test_base.gd"


func test_crew_shader_has_every_piece_worked_in() -> void:
	# The crowd's shader is somebody else's to change: say so if a line we go by is gone.
	for line: String in PhotorealCrew.PUT_IN:
		var found := PhotorealCrowd.PERSON_SHADER.code.count(line)
		assert_true(found == 1, "person.gdshader has %d of the line the crew's outfit goes before: %s" % [found, line])
	assert_true(PhotorealCrew.shader().get_shader_uniform_list().any(func(uniform: Dictionary) -> bool: return uniform.name == "outfit"), "no outfit to choose")


func test_crew_material_keeps_who_they_are() -> void:
	var own: ShaderMaterial = PhotorealCrowd.people()[3].material
	var dressed := PhotorealCrew.material(3, PhotorealCrew.Outfit.OVERALL)
	for setting: String in ["albedo_tex", "person", "neck", "motions"]:
		assert_true(dressed.get_shader_parameter(setting) == own.get_shader_parameter(setting), "a different %s" % setting)
	assert_true(own.get_shader_parameter("outfit") == null, "the spectator got dressed as well")


func test_crew_standing_side_by_side_are_different_people() -> void:
	var root: Node3D = spawn(Node3D.new())
	var spots: Array[Transform3D] = []
	for i in 5:
		spots.append(Transform3D(Basis.IDENTITY, Vector3(i, 0.0, 0.0)))
	PhotorealCrew.stand(root, spots)
	var who := {}
	for i in spots.size():
		who[(root.get_node("Crew%d_0" % i) as MultiMeshInstance3D).material_override.get_shader_parameter("person")] = true
	assert_true(who.size() == spots.size(), "%d people for %d spots" % [who.size(), spots.size()])


func test_crew_in_december_wear_coats_and_in_june_their_own_clothes_again() -> void:
	var before := PhotorealCrowd.season
	PhotorealCrowd.season = PhotorealCrowd.Season.SUMMER
	var june := PhotorealCrew.material(2, PhotorealCrew.Outfit.ORANGE_VEST)

	PhotorealCrowd.season = PhotorealCrowd.Season.WINTER
	var december := PhotorealCrew.material(2, PhotorealCrew.Outfit.ORANGE_VEST)
	var coat: Texture2D = PhotorealCrowd.people()[2].material.get_shader_parameter("albedo_tex")
	PhotorealCrowd.season = PhotorealCrowd.Season.SUMMER
	var june_again := PhotorealCrew.material(2, PhotorealCrew.Outfit.ORANGE_VEST)
	PhotorealCrowd.season = before

	assert_true(december.get_shader_parameter("albedo_tex") == coat, "summer clothes in the snow")
	assert_true(june_again == june, "still in a coat")


func test_crew_in_overalls_have_long_sleeves_and_trousers() -> void:
	var before := PhotorealCrowd.season
	for season: PhotorealCrowd.Season in PhotorealCrowd.WHO_COMES:
		PhotorealCrowd.season = season
		var overalls := 0
		for one: Array in PhotorealCrew.on_duty(12):
			var who: Dictionary = PhotorealCrowd.people()[one[0]]
			if one[1] == PhotorealCrew.Outfit.OVERALL:
				overalls += 1
				assert_true(who.cast == PhotorealCrowd.Season.SUMMER and who.number in PhotorealCrew.LONG_CLOTHES, "an overall over the clothes of %d in cast %d" % [who.number, who.cast])
			assert_true(who.cast != PhotorealCrowd.Season.SUMMER or not who.number in PhotorealCrew.SHORTS, "%d works in shorts" % who.number)
		assert_true((overalls > 0) == (season == PhotorealCrowd.Season.SUMMER), "%d overalls in season %d" % [overalls, season])
	PhotorealCrowd.season = before
