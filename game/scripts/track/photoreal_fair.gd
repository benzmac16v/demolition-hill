# SPDX-License-Identifier: GPL-3.0-or-later
# What the walls, the fairground, the trailer and the crowd are made of in the
# photorealistic assets trial (--photoreal=fair, see Photoreal). The usual
# builders decide where everything goes and what's solid; they come here for
# another mesh or material. Assets: game/assets/photoreal/fair, see ASSETS.md.
class_name PhotorealFair
extends RefCounted

const FOLDER := "res://assets/photoreal/fair/"
const WALL_SHADER := preload("res://shaders/photoreal/wall.gdshader")
const SIGN_SHADER := preload("res://shaders/photoreal/wall_sign.gdshader")
## Panels are cast this much short of each other.
const JOINT := 0.012
const CHAMFER := 0.03

## For tests: true or false instead of asking the command line.
static var forced: Variant = null
static var _cache := {}


static func on() -> bool:
	return Photoreal.on("fair") if forced == null else forced


static func texture(set_name: String, map: String) -> Texture2D:
	return load(FOLDER + "textures/%s/%s.jpg" % [set_name, map])


# --- Walls ------------------------------------------------------------------

static func _wall_material(shader: Shader, tall: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for map in ["albedo", "normal", "orm"]:
		material.set_shader_parameter(map + "_tex", texture("concrete_wall_007", map))
	for map in ["albedo", "normal"]:
		material.set_shader_parameter("worn_" + map, texture("dirty_concrete", map))
		material.set_shader_parameter("mud_" + map, load(SurfaceMaterials.TEXTURES + "muddytracks/%s.jpg" % map))
	material.set_shader_parameter("mud_height", load(SurfaceMaterials.TEXTURES + "muddytracks/orh.jpg"))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	material.set_shader_parameter("top", tall)
	return material


## The barrier as separate panels. `places` are the solid boxes, as
## RaceTrack stands them: a metre long, scaled to length.
static func walls(places: Array[Transform3D], thickness: float, tall: float, footing: float) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _panel(thickness, tall + footing)
	multimesh.instance_count = places.size()
	for i in places.size():
		var length := places[i].basis.z.length()
		# The solid ones overlap by 15 cm, these stop just short.
		multimesh.set_instance_transform(i, places[i].scaled_local(Vector3(1.0, 1.0, (length - 0.15 - JOINT) / length)))
	var walls := MultiMeshInstance3D.new()
	walls.multimesh = multimesh
	var material := _wall_material(WALL_SHADER, tall)
	material.set_shader_parameter("footing", footing)
	walls.material_override = material
	return walls


## A metre of barrier with its corners taken off, never outside the solid box,
## and a narrower core that's seen through the joints.
static func _panel(thickness: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := thickness * 0.5
	var y := height * 0.5
	var outline := [Vector2(-x, -y), Vector2(-x, y - CHAMFER), Vector2(-x + CHAMFER, y), Vector2(x - CHAMFER, y), Vector2(x, y - CHAMFER), Vector2(x, -y)]
	_extrude(st, outline, 0.5)
	var inner := x - 0.05
	_extrude(st, [Vector2(-inner, -y), Vector2(-inner, y - 0.05), Vector2(inner, y - 0.05), Vector2(inner, -y)], 0.53)
	st.generate_normals()
	return st.commit()


static func _extrude(st: SurfaceTool, outline: Array, half: float) -> void:
	st.set_smooth_group(-1)
	for i in outline.size() - 1:
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[i + 1]
		for corner in [[a, half], [a, -half], [b, -half], [a, half], [b, -half], [b, half]]:
			st.add_vertex(Vector3(corner[0].x, corner[0].y, corner[1]))
	for end: float in [-1.0, 1.0]:
		for i in range(1, outline.size() - 1):
			var fan := [outline[0], outline[i], outline[i + 1]] if end > 0.0 else [outline[0], outline[i + 1], outline[i]]
			for point: Vector2 in fan:
				st.add_vertex(Vector3(point.x, point.y, end * half))


static func signs(tall: float) -> ShaderMaterial:
	var material := _wall_material(SIGN_SHADER, tall)
	material.set_shader_parameter("signs", load(FOLDER + "signs/signs.jpg"))
	material.set_shader_parameter("middle", tall * 0.54)
	material.set_shader_parameter("size", TrackDetails.SIGN_SIZE)
	return material


# --- Models and what they're made of ----------------------------------------

const CAR_PAINT := preload("res://shaders/photoreal/carpaint.gdshader")
const SURFACE_SHADER := preload("res://shaders/photoreal/surface.gdshader")
## Materials by the name they have in the models. `scan` is a folder of
## textures, `tile` how many metres it covers; the rest are the shader's.
const SURFACES := {
	"steel": {"scan": "rusty_metal_04", "tint": Color(0.05, 0.052, 0.055), "painted": 1.0, "gloss": 0.45, "wear": 0.36, "dirt": 0.8},
	"yellow": {"scan": "rusty_metal_04", "tint": Color(0.56, 0.36, 0.04), "painted": 1.0, "gloss": 0.4, "wear": 0.62, "dirt": 0.7},
	"plate": {"scan": "diamondplate008c", "tile": 1.1, "metal": 0.8, "tint": Color(0.62, 0.62, 0.64), "wear": 0.3, "dirt": 0.95, "tracks": 1.0},
	"rust": {"scan": "rusty_metal_04", "metal": 0.35, "wear": 0.6, "dirt": 0.7},
	"planks": {"scan": "weathered_planks", "tint": Color(1.05, 1.0, 0.95), "wear": 0.0, "dirt": 0.95, "tracks": 1.0},
	"galv": {"scan": "corrugated_iron", "bump": 0.0, "tint": Color(0.95, 0.95, 0.94), "metal": 0.7, "wear": 0.05, "dirt": 0.5},
	"concrete": {"scan": "dirty_concrete", "tile": 2.6, "tint": Color(0.86, 0.83, 0.78), "wear": 0.0, "dirt": 0.45, "stains": 1.0},
	"aluminium": {"scan": "corrugated_iron", "bump": 0.0, "tint": Color(0.8, 0.8, 0.81), "metal": 0.75, "wear": 0.0, "dirt": 0.35},
	"roofing": {"scan": "rusty_metal_04", "tint": Color(0.27, 0.05, 0.035), "painted": 1.0, "gloss": 0.35, "wear": 0.42, "dirt": 0.3, "stains": 0.75, "sheets": 1.0, "ribs": 0.25, "rib_levels": Vector2(7.958, 7.994)},
	"primer": {"scan": "rusty_metal_04", "tint": Color(0.2, 0.21, 0.21), "painted": 1.0, "gloss": 0.3, "wear": 0.36, "dirt": 0.4},
	"fascia": {"scan": "rusty_metal_04", "tint": Color(0.56, 0.54, 0.48), "painted": 1.0, "gloss": 0.35, "wear": 0.3, "dirt": 0.5},
	"boards": {"scan": "weathered_planks", "tint": Color(0.72, 0.68, 0.58), "painted": 0.82, "wooden": 1.0, "gloss": 0.2, "wear": 0.3, "dirt": 0.6},
	"lining": {"scan": "rusty_metal_04", "tint": Color(0.62, 0.58, 0.5), "painted": 1.0, "gloss": 0.4, "wear": 0.0, "dirt": 0.2},
	"canvas_b": {"scan": "dirty_concrete", "tint": Color(0.6, 0.57, 0.5), "painted": 1.0, "wooden": 1.0, "bump": 0.3, "gloss": 0.05, "wear": 0.0, "dirt": 0.5},
	"tent_red": {"scan": "dirty_concrete", "tint": Color(0.36, 0.035, 0.028), "painted": 1.0, "wooden": 1.0, "bump": 0.25, "gloss": 0.05, "wear": 0.0, "dirt": 0.45, "stains": 0.45},
	"tent_white": {"scan": "dirty_concrete", "tint": Color(0.62, 0.59, 0.52), "painted": 1.0, "wooden": 1.0, "bump": 0.25, "gloss": 0.05, "wear": 0.0, "dirt": 0.6, "stains": 0.6},
	"wheel_white": {"scan": "rusty_metal_04", "tint": Color(0.6, 0.6, 0.58), "painted": 1.0, "gloss": 0.5, "wear": 0.25, "dirt": 0.4},
	"wheel_red": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.035, 0.03), "painted": 1.0, "gloss": 0.5, "wear": 0.3, "dirt": 0.5},
	"gondola": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.035, 0.03), "painted": 1.0, "gloss": 0.65, "wear": 0.2, "dirt": 0.4},
	"goods_red": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.03, 0.025), "painted": 1.0, "gloss": 0.6, "wear": 0.0, "dirt": 0.1},
	"goods_white": {"scan": "rusty_metal_04", "tint": Color(0.66, 0.64, 0.6), "painted": 1.0, "gloss": 0.4, "wear": 0.0, "dirt": 0.1},
	"horn": {"scan": "rusty_metal_04", "tint": Color(0.5, 0.5, 0.46), "painted": 1.0, "gloss": 0.4, "wear": 0.25, "dirt": 0.3},
	"carton": {"scan": "dirty_concrete", "tint": Color(0.36, 0.24, 0.13), "painted": 1.0, "gloss": 0.05, "wear": 0.0, "dirt": 0.1},
	"straw": {"scan": "thatch_roof_angled", "tile": 1.1, "tint": Color(1.35, 1.15, 0.8), "wear": 0.0, "dirt": 0.5},
	"underside": {"scan": "rusty_metal_04", "tint": Color(0.012, 0.012, 0.012), "painted": 1.0, "gloss": 0.3, "wear": 0.0, "dirt": 0.4},
	"chrome": {"scan": "corrugated_iron", "bump": 0.0, "tint": Color(1.2, 1.2, 1.2), "metal": 1.0, "wear": 0.0, "dirt": 0.5},
	"rubber": {"scan": "rusty_metal_04", "tint": Color(0.022, 0.022, 0.022), "painted": 1.0, "gloss": 0.15, "wear": 0.0, "dirt": 0.8},
}
## Lamps and lenses: colour, and how bright when the fair's lights are on.
const GLASS := {
	"amber": [Color(0.75, 0.28, 0.02), 0.8],
	"red_lens": [Color(0.5, 0.02, 0.015), 0.8],
	"tape": [Color(0.62, 0.05, 0.04), 0.0],
	"tail_lamp": [Color(0.32, 0.012, 0.01), 0.0],
	"car_lamp": [Color(0.75, 0.77, 0.78), 0.0],
	"car_glass": [Color(0.012, 0.014, 0.015), 0.0],
	"lining_glass": [Color(0.03, 0.035, 0.04), 0.0],
	# These get what they show from PhotorealFairground.
	"lamp": [Color(0.6, 0.6, 0.6), 0.0],
	"bulb": [Color(0.6, 0.6, 0.6), 0.0],
	"strip_lamp": [Color(0.6, 0.6, 0.6), 0.0],
	"lettering": [Color(0.6, 0.6, 0.6), 0.0],
	"stand_name": [Color(0.6, 0.6, 0.6), 0.0],
	"flag": [Color(0.4, 0.05, 0.04), 0.0],
	"window": [Color(0.05, 0.06, 0.065), 0.0],
	"tent_lamp": [Color(1.0, 0.8, 0.55), 0.0],
	"canvas_a": [Color(0.4, 0.05, 0.04), 0.0],
}
## Plain and thin: seen from both sides.
const THREADS := {"twine": Color(0.5, 0.2, 0.07), "straws": Color(0.5, 0.38, 0.17)}


## A model from the assets, dressed. Shared: change nothing on it.
static func model(title: String) -> ArrayMesh:
	var key := "model:" + title
	if not _cache.has(key):
		var scene := (load(FOLDER + "models/%s.glb" % title) as PackedScene).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		if scene is MeshInstance3D:
			found.append(scene)
		var mesh := (found[0] as MeshInstance3D).mesh as ArrayMesh
		for i in mesh.get_surface_count():
			mesh.surface_set_material(i, surface(made_of(mesh, i)))
		scene.free()
		_cache[key] = mesh
	return _cache[key]


## What a surface of a model is made of, by the names above.
static func made_of(mesh: Mesh, index: int) -> String:
	return mesh.surface_get_material(index).resource_name


static func surface(title: String) -> Material:
	var key := "surface:" + title
	if not _cache.has(key):
		_cache[key] = _surface(title)
		_cache[key].resource_name = title
	return _cache[key]


## One of SURFACES in another colour, a material of its own.
static func painted(title: String, color: Color) -> ShaderMaterial:
	var material := surface(title).duplicate() as ShaderMaterial
	material.set_shader_parameter("tint", color)
	return material


static func _surface(title: String) -> Material:
	if title == "carpaint":
		var paint := ShaderMaterial.new()
		paint.shader = CAR_PAINT
		paint.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		return paint
	if THREADS.has(title):
		var thread := StandardMaterial3D.new()
		thread.albedo_color = THREADS[title]
		thread.roughness = 0.9
		thread.cull_mode = BaseMaterial3D.CULL_DISABLED
		return thread
	if GLASS.has(title):
		var glass := StandardMaterial3D.new()
		glass.albedo_color = GLASS[title][0]
		glass.roughness = 0.18
		glass.clearcoat_enabled = true
		glass.emission_enabled = GLASS[title][1] > 0.0
		glass.emission = GLASS[title][0]
		glass.emission_energy_multiplier = GLASS[title][1]
		return glass
	var look: Dictionary = SURFACES[title]
	var material := ShaderMaterial.new()
	material.shader = SURFACE_SHADER
	for map in ["albedo", "normal", "orm"]:
		material.set_shader_parameter(map + "_tex", texture(look.scan, map))
	material.set_shader_parameter("rust_albedo", texture("rusty_metal_04", "albedo"))
	material.set_shader_parameter("mud_albedo", load(SurfaceMaterials.TEXTURES + "muddytracks/albedo.jpg"))
	material.set_shader_parameter("mud_normal", load(SurfaceMaterials.TEXTURES + "muddytracks/normal.jpg"))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	for setting: String in look:
		if setting != "scan":
			material.set_shader_parameter(setting, look[setting])
	return material


## A scanned prop with its own textures. An instance's colour tints it.
static func prop(title: String) -> ArrayMesh:
	var key := "prop:" + title
	if not _cache.has(key):
		var path := FOLDER + "props/" + title
		var scene := (load(path + ".glb") as PackedScene).instantiate()
		var mesh := (scene.find_child(title, true, false) as MeshInstance3D).mesh as ArrayMesh
		scene.free()
		for i in mesh.get_surface_count():
			var maps := path + (str(i) if i > 0 and ResourceLoader.exists("%s%d_albedo.jpg" % [path, i]) else "")
			var material := ORMMaterial3D.new()
			material.albedo_texture = load(maps + "_albedo.jpg")
			material.orm_texture = load(maps + "_orm.jpg")
			material.normal_enabled = true
			material.normal_texture = load(maps + "_normal.jpg")
			material.vertex_color_use_as_albedo = true
			mesh.surface_set_material(i, material)
		_cache[key] = mesh
	return _cache[key]


static func instance(title: String, at := Transform3D.IDENTITY) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title.to_pascal_case()
	node.mesh = model(title)
	node.transform = at
	return node


# --- The trailer ------------------------------------------------------------

## Draws the trailer's frame, deck, ramp and tongue in place of the plain ones,
## which go on being what's solid.
static func dress_trailer(trailer: Trailer) -> void:
	for child in trailer.get_children():
		if child is MeshInstance3D:
			child.visible = false
	for title in ["trailer", "ramp", "tongue"]:
		var part := instance(title)
		part.name = "Photoreal" + title.to_pascal_case()
		trailer.add_child(part)


# --- The crowd --------------------------------------------------------------

const PERSON_SHADER := preload("res://shaders/photoreal/person.gdshader")
const CROWD_FOLDER := FOLDER + "people/"
## The stand is seated in stretches this long, and each swaps to simpler
## people as it gets further off than these.
const CROWD_SECTION := 7.0
const CROWD_RANGES := [18.0, 48.0]
## The seat a person is built on is this far above the step.
const SEAT := 0.46

static var _people: Array[Dictionary] = []


## [{"meshes": near to far, "material"}], built once from the assets.
static func people() -> Array[Dictionary]:
	if not _people.is_empty():
		return _people
	var crowd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CROWD_FOLDER + "crowd.json"))
	var motions := _motions(crowd)
	for i in crowd.people.size():
		var material := ShaderMaterial.new()
		material.shader = PERSON_SHADER
		material.set_shader_parameter("albedo_tex", load(CROWD_FOLDER + "person_%d.webp" % i))
		material.set_shader_parameter("detail_tex", load(CROWD_FOLDER + "person_%d_detail.webp" % i))
		material.set_shader_parameter("motions", motions)
		material.set_shader_parameter("person", float(i))
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		var neck: Array = crowd.people[i].neck
		material.set_shader_parameter("neck", Vector3(neck[0], neck[1], neck[2]))
		var scene := (load(CROWD_FOLDER + "person_%d.glb" % i) as PackedScene).instantiate()
		var meshes: Array[Mesh] = []
		for level in 3:
			meshes.append((scene.find_child("lod%d" % level, true, false) as MeshInstance3D).mesh)
		scene.free()
		_people.append({"meshes": meshes, "material": material})
	return _people


## Every bone in every frame of every motion, for the shader: three texels a
## bone, a row a frame, with each motion's first frame again after its last so
## the card can blend from one to the next.
static func _motions(crowd: Dictionary) -> ImageTexture:
	var row := int(crowd.bones) * 48
	var frames := int(crowd.frames)
	var bytes := PackedByteArray()
	for person: Dictionary in crowd.people:
		var all := Marshalls.base64_to_raw(person.matrices)
		for clip in crowd.clips.size():
			var from: int = clip * frames * row
			bytes.append_array(all.slice(from, from + frames * row))
			bytes.append_array(all.slice(from, from + row))
	var image := Image.create_from_data(int(crowd.bones) * 3, bytes.size() / row, false, Image.FORMAT_RGBAF, bytes)
	image.convert(Image.FORMAT_RGBAH)  # half the size, and still under a millimetre
	return ImageTexture.create_from_image(image)


## 0-1, as Spectators.set_excitement.
static func set_excitement(amount: float) -> void:
	for one in _people:
		(one.material as ShaderMaterial).set_shader_parameter("excitement", clampf(amount, 0.0, 1.0))


## Fills most of the seats. `seats`: a transform for every place on a bench,
## facing the track; `along`: how far down the stand each is, metres.
static func seat_crowd(root: Node3D, seats: Array[Transform3D], along: PackedFloat32Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var cast := people()
	var places := {}
	var last := -1
	for i in seats.size():
		if rng.randf() > 0.84:
			continue
		var person := rng.randi_range(0, cast.size() - 1)
		if person == last:  # no twins side by side
			person = (person + rng.randi_range(1, cast.size() - 1)) % cast.size()
		last = person
		var size := rng.randf_range(0.92, 1.05)
		var girth := size * rng.randf_range(0.95, 1.1)
		var at := seats[i]
		# Sized from the feet, which stay on the step.
		at.origin += Vector3.UP * SEAT * (size - 1.0)
		at.basis = at.basis.scaled_local(Vector3(girth, size, girth))
		var dye: Color = DYES[rng.randi_range(0, DYES.size() - 1)] * rng.randf_range(0.8, 1.15)
		places.get_or_add(Vector2i(int(along[i] / CROWD_SECTION), person), []).append([at, Color(dye, rng.randf_range(0.001, 1.0))])
	_draw_people(root, "Crowd", places)


static var _still_person: Shader

const DYES := [Color(0.05, 0.08, 0.17), Color(0.02, 0.02, 0.024), Color(0.13, 0.13, 0.14), Color(0.55, 0.54, 0.5), Color(0.62, 0.61, 0.58),
	Color(0.27, 0.025, 0.02), Color(0.07, 0.09, 0.04), Color(0.26, 0.19, 0.11), Color(0.06, 0.13, 0.24), Color(0.36, 0.23, 0.05),
	Color(0.3, 0.32, 0.36), Color(0.36, 0.12, 0.05), Color(0.04, 0.16, 0.14), Color(0.42, 0.2, 0.24)]


## People on their feet about the fairground; `spots` on the ground, -Z the
## way they face.
static func stand_people(root: Node3D, spots: Array[Transform3D]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var places := {}
	for i in spots.size():
		var person := (i * 5 + rng.randi_range(0, 2)) % people().size()
		var size := rng.randf_range(0.93, 1.04)
		var at := spots[i].translated(Vector3.UP * SEAT * size).scaled_local(Vector3.ONE * size)
		places.get_or_add(Vector2i(int(spots[i].origin.x / 20.0) * 100 + int(spots[i].origin.z / 20.0), person), []).append(
			[at, Color(DYES[rng.randi_range(0, DYES.size() - 1)], 1.0 + rng.randf_range(0.01, 0.99))])
	_draw_people(root, "Folk", places)
	for key: Vector2i in places:
		root.add_child(_still_shadows(key.y, places[key]))


## What people on their feet throw on the ground. They stand still in it: a
## shader that moves would have the lamps redraw their shadows every frame.
static func _still_shadows(person: int, here: Array) -> MultiMeshInstance3D:
	var moving := people()[person].material as ShaderMaterial
	if _still_person == null:
		_still_person = Shader.new()
		_still_person.code = moving.shader.code.replace("TIME", "0.0")
	var still := moving.duplicate() as ShaderMaterial
	still.shader = _still_person
	for uniform in moving.shader.get_shader_uniform_list():
		still.set_shader_parameter(uniform.name, moving.get_shader_parameter(uniform.name))
	still.set_shader_parameter("slimmer", 0.045)
	var node := _people_mesh(people()[person].meshes[1], here)
	node.name = "FolkShadow"
	node.material_override = still
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	node.visibility_range_end = 60.0
	return node


static func _people_mesh(mesh: Mesh, here: Array) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = here.size()
	var box := AABB(here[0][0].origin, Vector3.ZERO)
	for i in here.size():
		multimesh.set_instance_transform(i, here[i][0])
		multimesh.set_instance_custom_data(i, here[i][1])
		box = box.expand(here[i][0].origin)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	# The bones move them out of the box the engine works out.
	node.custom_aabb = box.grow(1.6)
	return node


## `places`: who sits or stands where, [transform, custom data], by
## Vector2i(stretch, person).
static func _draw_people(root: Node3D, prefix: String, places: Dictionary) -> void:
	var cast := people()
	for key: Vector2i in places:
		var here: Array = places[key]
		for level in 3:
			var node := _people_mesh(cast[key.y].meshes[level], here)
			node.name = "%s%d_%d_%d" % [prefix, key.x, key.y, level]
			node.material_override = cast[key.y].material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_begin = CROWD_RANGES[level - 1] if level > 0 else 0.0
			node.visibility_range_end = CROWD_RANGES[level] if level < 2 else 0.0
			root.add_child(node)
