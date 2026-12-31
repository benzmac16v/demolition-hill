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


func test_photo_asphalt_and_snow_take_every_setting_the_usual_ones_have() -> void:
	# What the tyres feel is worked out from these, so what's drawn must be too.
	for pair: Array in [[SurfaceMaterials.ASPHALT_SHADER, PhotoGround.asphalt().shader, ["patches", "raining"]],
			[SurfaceMaterials.SNOW_SHADER, PhotoGround.snow_track().shader, ["ruts"]]]:
		var usual := _uniforms(pair[0])
		var photo := _uniforms(pair[1])
		for title: String in pair[2] + ["wear_map", "groove_center", "groove_width", "lap_length", "track_width", "start_line"]:
			assert_true(usual.has(title), "the usual one has no %s any more" % title)
			assert_true(photo.get(title, "") == usual.get(title, ""), "%s: '%s' instead of '%s'" % [title, photo.get(title, ""), usual.get(title, "")])


func test_near_trees_have_a_mesh_and_pictures_in_the_same_place() -> void:
	var rng := RandomNumberGenerator.new()
	var trees := []
	for i in 30:
		trees.append(PhotoTrees.pick(Transform3D(Basis.IDENTITY, Vector3(i, 0, 0)), i % PhotoTrees.SCANS.size(), rng, true))
	var standing := 0
	for bed in PhotoTrees.meshes("Near", trees, false):
		standing += bed.multimesh.instance_count
		bed.free()
	# Firs are pictures only: near the camera one without a mesh would vanish.
	for i in trees.size():
		assert_true((trees[i][1].a >= 100.0) == (i % 3 != Countryside.Kind.CONIFER), "tree %d gives way to a mesh, or not, against its kind" % i)
	assert_true(standing == 20, "%d meshes for 20 broad trees" % standing)
	var far := [PhotoTrees.pick(Transform3D.IDENTITY, 0, rng)]
	assert_true(PhotoTrees.meshes("Far", far, false).is_empty(), "a far tree has a mesh too")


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


func test_photo_grass_over_the_oval_takes_few_nodes() -> void:
	var track: RaceTrack = spawn(RaceTrack.new())
	var cover: PhotoCover = spawn(PhotoCover.new())
	cover.build(track)
	# Each is looked at for the camera and for every lamp, in every frame.
	assert_true(cover.get_child_count() < 250, "%d nodes of grass" % cover.get_child_count())


func test_photo_trees_picked_for_every_kind_have_pictures() -> void:
	var rng := RandomNumberGenerator.new()
	var pictures: TextureLayered = PhotoTrees.material(true).get_shader_parameter("look")
	for kind in PhotoTrees.SCANS.size():
		for i in 40:
			var tree: Array = PhotoTrees.pick(Transform3D.IDENTITY, kind, rng)
			var which := int(tree[1].a) / 2
			assert_true(which in PhotoTrees.SCANS[kind], "a tree of kind %d looks like %d" % [kind, which])
			assert_true(which < pictures.get_layers(), "no picture of tree %d" % which)


func test_photo_trees_in_december_are_bare_or_firs() -> void:
	PhotoTrees.set_winter(true)
	var rng := RandomNumberGenerator.new()
	var pictures: TextureLayered = PhotoTrees.material(true).get_shader_parameter("look")
	for kind in PhotoTrees.scans().size():
		for i in 40:
			var which := int(PhotoTrees.pick(Transform3D.IDENTITY, kind, rng)[1].a) / 2
			var needles: bool = (PhotoTrees.kinds()[which][0] as String).begins_with("fir")
			assert_true(needles == (which >= PhotoTrees.NEEDLES), "%s is lit as the wrong sort" % PhotoTrees.kinds()[which][0])
			assert_true(needles == (kind == Countryside.Kind.CONIFER), "%s stands for kind %d" % [PhotoTrees.kinds()[which][0], kind])
			assert_true(which < pictures.get_layers(), "no picture of tree %d" % which)
	PhotoTrees.set_winter(false)
	assert_true(PhotoTrees.material(true).get_shader_parameter("snow") == 0.0, "snow on the trees in summer")


func test_christmas_lights_hang_all_over_the_tree_and_on_it() -> void:
	var bulbs := PhotoChristmas.strand(15.0)
	var highest := 0.0
	for bulb in bulbs:
		highest = maxf(highest, bulb.y)
		assert_true(bulb.y > 0.0 and Vector2(bulb.x, bulb.z).length() < 15.0 * 0.32, "a bulb in the air at %s" % bulb)
	assert_true(highest > 13.0, "nothing above %.1f m" % highest)
	for i in bulbs.size() - 1:
		assert_true(bulbs[i].distance_to(bulbs[i + 1]) < 1.0, "a gap of %.2f m in the string" % bulbs[i].distance_to(bulbs[i + 1]))


func test_snow_slab_stays_within_its_roof() -> void:
	var size := Vector3(4.3, 0.16, 3.2)
	var box := PhotoChristmas.slab(size).get_aabb()
	assert_true(box.size.x <= size.x + 0.01 and box.size.z <= size.z + 0.01, "sticks out: %s" % box)
	assert_true(box.position.y >= -size.y, "hangs below the roof: %s" % box)


func test_tall_grass_grows_by_walls_and_not_everywhere() -> void:
	var tall := 0
	for i in 400:
		var flat := Vector2(i % 20, i / 20) * 9.0
		assert_true(PhotoCover.unmown(flat, 0.3) > 0.0, "mown right up to the wall at %s" % flat)
		if PhotoCover.unmown(flat, 30.0) > 0.3:
			tall += 1
	assert_true(tall > 8 and tall < 200, "tall grass in %d of 400 places" % tall)


func test_fields_on_the_hills_have_edges_for_hedges() -> void:
	var by_edge := 0
	for i in 2000:
		var away := PhotoGround.hedge_at(Vector2(i * 7.3, i * 3.1))
		assert_true(away >= 0.0 and away <= 52.5, "%.1f m from the edge of a field" % away)
		if away < 5.0:
			by_edge += 1
	assert_true(by_edge > 100 and by_edge < 700, "%d of 2000 places at an edge" % by_edge)


func test_photo_ground_in_thick_fog_has_the_engines_fog() -> void:
	var field := PhotoGround.infield()
	SurfaceMaterials.fog_over(field, true)
	var thick := field.shader
	SurfaceMaterials.fog_over(field, false)
	assert_true(thick.code.contains("#define THICK_FOG"), "its own haze in thick fog")
	assert_true(field.shader.resource_path == PhotoGround.GROUND_SHADER, "still in thick fog after it cleared")
	var snow := PhotoGround.snowfield(0.25)
	SurfaceMaterials.fog_over(snow, true)
	assert_true(snow.shader == PhotoGround.foggy_ground(PhotoGround.SNOWFIELD_SHADER), "snow in thick fog has something else's shader")
	SurfaceMaterials.fog_over(snow, false)
	assert_true(snow.shader.resource_path == PhotoGround.SNOWFIELD_SHADER, "snow still in thick fog after it cleared")


func test_photoreal_ground_folders_are_all_credited() -> void:
	var credits := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../ASSETS.md"))
	for scan: String in PhotoGround.MEANS:
		assert_true(credits.contains(scan), "%s isn't in ASSETS.md" % scan)
	for scan: Array in PhotoTrees.KINDS + PhotoTrees.WINTER_KINDS:
		assert_true(credits.contains(scan[0]), "%s isn't in ASSETS.md" % scan[0])


## Every uniform's whole declaration, by name.
func _uniforms(shader: Shader) -> Dictionary:
	var found := {}
	if shader.code.contains("ruts.gdshaderinc"):
		found.ruts = "the ruts as the physics has them"
	var pattern := RegEx.create_from_string("(?m)^uniform \\w+ (\\w+)[^;]*;")
	for line in pattern.search_all(shader.code):
		found[line.get_string(1)] = line.get_string()
	return found
