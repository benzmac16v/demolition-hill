# SPDX-License-Identifier: GPL-3.0-or-later
# The photoreal ground trial: it only changes looks, and shows what the
# physics does. The switch itself is in test_photoreal.gd.
extends "res://tests/test_base.gd"

## What the round tells the clay's shader, or both shaders must agree on.
const SHARED := [
	"wear_map", "wetness", "patches", "raining", "groove_center", "groove_width",
	"lap_length", "track_width", "start_line",
]


func test_ground_materials_without_the_switch_are_the_usual_ones() -> void:
	assert_true(SurfaceMaterials.track().shader == SurfaceMaterials.TRACK_SHADER, "the clay changed")
	assert_true(SurfaceMaterials.infield().shader.resource_path != PhotoGround.GROUND_SHADER, "the infield changed")
	assert_true(not PhotoGround.covers(RaceTrack.Paving.DIRT), "the trial is on without being asked for")


func test_photo_clay_takes_every_setting_the_usual_clay_has() -> void:
	var usual := _uniforms(SurfaceMaterials.TRACK_SHADER)
	var photo := _uniforms(PhotoGround.track().shader)
	for title: String in SHARED:
		assert_true(usual.has(title), "the usual clay has no %s any more" % title)
		assert_true(photo.get(title, "") == usual.get(title, ""), "%s: '%s' instead of '%s'" % [title, photo.get(title, ""), usual.get(title, "")])


func test_photo_clay_with_a_wear_map_and_ruts_draws_them() -> void:
	var wear := ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
	var track: RaceTrack = spawn(RaceTrack.new())
	var clay := PhotoGround.track(wear)
	track.ruts.apply(clay)
	assert_true(clay.get_shader_parameter("wear_map") == wear, "no wear")
	assert_true(clay.get_shader_parameter("rut_map") == track.ruts.texture and track.ruts.texture != null, "no ruts")


func test_photo_grass_on_every_layout_keeps_off_the_track() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for layout: int in RaceTrack.Layout.values():
		var track := RaceTrack.new()
		track.layout = layout
		spawn(track)
		var cover: PhotoCover = spawn(PhotoCover.new())
		var bounds := track.bounds().grow(track.track_width)
		var clear := track.track_width * 0.5 + track.wall_thickness
		var grown := 0
		var nearest := INF
		for i in 3000:
			var at := Vector3(rng.randf_range(bounds.position.x, bounds.end.x), 0.0, rng.randf_range(bounds.position.y, bounds.end.y))
			if cover.rooted(track, at, rng).w < INF:
				grown += 1
				nearest = minf(nearest, absf(track.track_coords(at).y))
		assert_true(grown > 100, "layout %d: grass in only %d of 3000 places" % [layout, grown])
		assert_true(nearest >= clear, "layout %d: grass %.2f m from the middle, wall at %.2f m" % [layout, nearest, clear])


func test_photo_grass_has_no_bodies_to_hit() -> void:
	var track: RaceTrack = spawn(RaceTrack.new())
	var cover: PhotoCover = spawn(PhotoCover.new())
	cover.build(track)
	assert_true(cover.find_children("*", "CollisionObject3D", true, false).is_empty(), "cars would hit the grass")


func test_photo_trees_sorted_into_beds_are_all_planted() -> void:
	var rng := RandomNumberGenerator.new()
	for kind in PhotoTrees.SCANS.size():
		var trees := []
		for i in 10:
			trees.append([Transform3D(Basis(), Vector3(i, 0, 0)), PhotoTrees.tint(rng)])
		var planted := 0
		for bed in PhotoTrees.beds("Trees", kind, trees, false):
			spawn(bed)
			planted += bed.multimesh.instance_count
		assert_true(planted == 10, "%d of 10 trees of kind %d" % [planted, kind])


func test_photo_ground_in_thick_fog_has_the_engines_fog() -> void:
	var field := PhotoGround.infield()
	SurfaceMaterials.fog_over(field, true)
	var thick := field.shader
	SurfaceMaterials.fog_over(field, false)
	assert_true(thick.code.contains("#define THICK_FOG"), "its own haze in thick fog")
	assert_true(field.shader.resource_path == PhotoGround.GROUND_SHADER, "still in thick fog after it cleared")


func test_photoreal_ground_folders_are_all_credited() -> void:
	var credits := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../ASSETS.md"))
	for scan: String in PhotoGround.MEANS:
		assert_true(credits.contains(scan), "%s isn't in ASSETS.md" % scan)
	for kind: Array in PhotoTrees.SCANS:
		for scan: Array in kind:
			assert_true(credits.contains(scan[0]), "%s isn't in ASSETS.md" % scan[0])


## Every uniform's whole declaration, by name.
func _uniforms(shader: Shader) -> Dictionary:
	var found := {}
	var pattern := RegEx.create_from_string("(?m)^uniform \\w+ (\\w+)[^;]*;")
	for line in pattern.search_all(shader.code):
		found[line.get_string(1)] = line.get_string()
	return found
