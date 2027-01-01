# SPDX-License-Identifier: GPL-3.0-or-later
# What the walls, the fairground, the trailer and the crowd are made of in the
# photorealistic assets trial (--photoreal=fair, see Photoreal). The usual
# builders decide where everything goes and what's solid; they come here for
# another mesh or material. Assets: game/assets/photoreal/fair, see ASSETS.md.
class_name PhotorealFair
extends RefCounted

const FOLDER := "res://assets/photoreal/fair/"
const SIGN_SHADER := preload("res://shaders/photoreal/wall_sign.gdshader")

## For tests: true or false instead of asking the command line.
static var forced: Variant = null
static var _cache := {}


static func on() -> bool:
	return Photoreal.on("fair") if forced == null else forced


static func texture(set_name: String, map: String) -> Texture2D:
	return load(FOLDER + "textures/%s/%s.jpg" % [set_name, map])


# --- Walls ------------------------------------------------------------------

## What the barrier and the boards on it are made of: see wall_common. The walls
## themselves are PhotorealWalls'.
static func wall_material(shader: Shader, tall: float, paving := RaceTrack.Paving.DIRT) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for map in ["albedo", "normal", "orm"]:
		material.set_shader_parameter(map + "_tex", texture("concrete_wall_007", map))
	for map in ["albedo", "normal"]:
		material.set_shader_parameter("worn_" + map, texture("dirty_concrete", map))
	var clay := PhotoGround.TEXTURES + "brown_mud_dry/"
	material.set_shader_parameter("clay_surface", load(clay + "surface.webp"))
	material.set_shader_parameter("clay_detail", load(clay + "detail.jpg"))
	material.set_shader_parameter("clay_tint", PhotoGround.CLODS / PhotoGround.MEANS.brown_mud_dry)
	material.set_shader_parameter("clay_thrown", [1.0, 0.35, 0.85][paving])
	material.set_shader_parameter("winter", float(paving == RaceTrack.Paving.SNOW))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	material.set_shader_parameter("top", tall)
	return material


static func signs(tall: float, paving := RaceTrack.Paving.DIRT) -> ShaderMaterial:
	var material := wall_material(SIGN_SHADER, tall, paving)
	material.set_shader_parameter("signs", load(FOLDER + "signs/signs.jpg"))
	material.set_shader_parameter("middle", tall * 0.54)
	material.set_shader_parameter("size", TrackDetails.SIGN_SIZE)
	return material


# --- Models and what they're made of ----------------------------------------

const PARKED := {
	"parked_car": preload("res://shaders/photoreal/parked_car_near.gdshader"),
	"parked_car_far": preload("res://shaders/photoreal/parked_car_far.gdshader"),
	"parked_glass": preload("res://shaders/photoreal/parked_glass.gdshader"),
	"service_car": preload("res://shaders/photoreal/service_truck_near.gdshader"),
	"service_car_far": preload("res://shaders/photoreal/service_truck_far.gdshader"),
	"service_glass": preload("res://shaders/photoreal/service_glass.gdshader"),
}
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
	"roofing": {"scan": "rusty_metal_04", "tint": Color(0.27, 0.05, 0.035), "painted": 1.0, "gloss": 0.35, "wear": 0.42, "dirt": 0.3, "stains": 0.75, "sheets": 1.0, "chipped": 1.0, "ribs": 0.25, "rib_levels": Vector2(7.958, 7.994)},
	"primer": {"scan": "rusty_metal_04", "tint": Color(0.2, 0.21, 0.21), "painted": 1.0, "gloss": 0.3, "wear": 0.36, "dirt": 0.4, "chipped": 1.0},
	"fascia": {"scan": "rusty_metal_04", "tint": Color(0.56, 0.54, 0.48), "painted": 1.0, "gloss": 0.35, "wear": 0.3, "dirt": 0.5},
	"boards": {"scan": "weathered_planks", "tint": Color(0.72, 0.68, 0.58), "painted": 0.82, "wooden": 1.0, "gloss": 0.2, "wear": 0.3, "dirt": 0.6},
	"treads": {"scan": "weathered_planks", "tint": Color(1.55, 1.62, 1.66), "wear": 0.0, "dirt": 0.5, "stains": 1.0},
	"kicks": {"scan": "weathered_planks", "tint": Color(0.27, 0.3, 0.28), "painted": 0.85, "wooden": 1.0, "gloss": 0.12, "wear": 0.3, "dirt": 0.5, "stains": 0.6},
	"seat_boards": {"scan": "weathered_planks", "tint": Color(0.2, 0.27, 0.25), "painted": 0.72, "wooden": 1.0, "gloss": 0.25, "wear": 0.62, "dirt": 0.35, "stains": 0.5},
	"skirt": {"scan": "weathered_planks", "tint": Color(0.5, 0.48, 0.42), "painted": 0.8, "wooden": 1.0, "gloss": 0.15, "wear": 0.55, "dirt": 0.9, "stains": 0.6},
	"nosing": {"scan": "rusty_metal_04", "metal": 0.5, "tint": Color(0.75, 0.72, 0.7), "wear": 0.35, "dirt": 0.4},
	"lining": {"scan": "rusty_metal_04", "tint": Color(0.62, 0.58, 0.5), "painted": 1.0, "gloss": 0.4, "wear": 0.0, "dirt": 0.2},
	"canvas_b": {"scan": "dirty_concrete", "tint": Color(0.6, 0.57, 0.5), "painted": 1.0, "wooden": 1.0, "bump": 0.3, "gloss": 0.05, "wear": 0.0, "dirt": 0.5},
	"tent_red": {"scan": "dirty_concrete", "tint": Color(0.36, 0.035, 0.028), "painted": 1.0, "wooden": 1.0, "bump": 0.25, "gloss": 0.05, "wear": 0.0, "dirt": 0.45, "stains": 0.45},
	"tent_white": {"scan": "dirty_concrete", "tint": Color(0.62, 0.59, 0.52), "painted": 1.0, "wooden": 1.0, "bump": 0.25, "gloss": 0.05, "wear": 0.0, "dirt": 0.6, "stains": 0.6},
	"toilet": {"scan": "dirty_concrete", "tint": Color(0.035, 0.12, 0.2), "painted": 1.0, "wooden": 1.0, "bump": 0.15, "gloss": 0.35, "wear": 0.0, "dirt": 0.6},
	"toilet_door": {"scan": "dirty_concrete", "tint": Color(0.05, 0.16, 0.25), "painted": 1.0, "wooden": 1.0, "bump": 0.15, "gloss": 0.35, "wear": 0.0, "dirt": 0.6},
	"toilet_roof": {"scan": "dirty_concrete", "tint": Color(0.58, 0.57, 0.52), "painted": 1.0, "wooden": 1.0, "bump": 0.1, "gloss": 0.35, "wear": 0.0, "dirt": 0.5},
	"tote": {"scan": "dirty_concrete", "tint": Color(0.5, 0.53, 0.5), "painted": 1.0, "wooden": 1.0, "bump": 0.05, "gloss": 0.5, "wear": 0.0, "dirt": 0.4},
	"trailer_skin": {"scan": "rusty_metal_04", "tint": Color(0.56, 0.55, 0.51), "painted": 1.0, "gloss": 0.55, "wear": 0.1, "dirt": 0.6},
	"trailer_stripe": {"scan": "rusty_metal_04", "tint": Color(0.3, 0.04, 0.03), "painted": 1.0, "gloss": 0.45, "wear": 0.25, "dirt": 0.5},
	"barn_red": {"scan": "weathered_planks", "tint": Color(0.25, 0.045, 0.03), "painted": 0.8, "wooden": 1.0, "gloss": 0.1, "wear": 0.5, "dirt": 0.5},
	"barn_tin": {"scan": "corrugated_iron", "bump": 0.3, "tint": Color(0.75, 0.75, 0.74), "metal": 0.5, "wear": 0.4, "dirt": 0.5, "stains": 0.7},
	"cone": {"scan": "dirty_concrete", "tint": Color(0.62, 0.13, 0.02), "painted": 1.0, "wooden": 1.0, "bump": 0.1, "gloss": 0.2, "wear": 0.0, "dirt": 0.6},
	"wheel_white": {"scan": "rusty_metal_04", "tint": Color(0.6, 0.6, 0.58), "painted": 1.0, "gloss": 0.5, "wear": 0.25, "dirt": 0.4},
	"wheel_red": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.035, 0.03), "painted": 1.0, "gloss": 0.5, "wear": 0.3, "dirt": 0.5},
	"gondola": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.035, 0.03), "painted": 1.0, "gloss": 0.65, "wear": 0.2, "dirt": 0.4},
	"goods_red": {"scan": "rusty_metal_04", "tint": Color(0.4, 0.03, 0.025), "painted": 1.0, "gloss": 0.6, "wear": 0.0, "dirt": 0.1},
	"goods_white": {"scan": "rusty_metal_04", "tint": Color(0.66, 0.64, 0.6), "painted": 1.0, "gloss": 0.4, "wear": 0.0, "dirt": 0.1},
	"horn": {"scan": "rusty_metal_04", "tint": Color(0.5, 0.5, 0.46), "painted": 1.0, "gloss": 0.4, "wear": 0.25, "dirt": 0.3},
	"carton": {"scan": "dirty_concrete", "tint": Color(0.36, 0.24, 0.13), "painted": 1.0, "gloss": 0.05, "wear": 0.0, "dirt": 0.1},
	"straw": {"scan": "thatch_roof_angled", "tile": 1.1, "tint": Color(1.35, 1.15, 0.8), "wear": 0.0, "dirt": 0.5},
	"hay": {"scan": "thatch_roof_angled", "tile": 1.1, "tint": Color(1.35, 1.15, 0.8), "wear": 0.0, "dirt": 0.6},
	"tarpaulin": {"scan": "dirty_concrete", "tint": Color(0.11, 0.2, 0.24), "painted": 1.0, "wooden": 1.0, "bump": 0.2, "gloss": 0.07, "wear": 0.0, "dirt": 0.5, "stains": 0.6},
	"underside": {"scan": "rusty_metal_04", "tint": Color(0.012, 0.012, 0.012), "painted": 1.0, "gloss": 0.3, "wear": 0.0, "dirt": 0.4},
	"chrome": {"scan": "corrugated_iron", "bump": 0.0, "tint": Color(1.2, 1.2, 1.2), "metal": 1.0, "wear": 0.0, "dirt": 0.5},
	"rubber": {"scan": "rusty_metal_04", "tint": Color(0.022, 0.022, 0.022), "painted": 1.0, "gloss": 0.15, "wear": 0.0, "dirt": 0.8},
}
## Lamps and lenses: colour, and how bright when the fair's lights are on.
const GLASS := {
	"amber": [Color(0.75, 0.28, 0.02), 0.8],
	"red_lens": [Color(0.5, 0.02, 0.015), 0.8],
	"tape": [Color(0.62, 0.05, 0.04), 0.0],
	"lining_glass": [Color(0.03, 0.035, 0.04), 0.0],
	# These get what they show from PhotorealFairground.
	"lamp": [Color(0.6, 0.6, 0.6), 0.0],
	"bulb": [Color(0.6, 0.6, 0.6), 0.0],
	"strip_lamp": [Color(0.6, 0.6, 0.6), 0.0],
	"lettering": [Color(0.6, 0.6, 0.6), 0.0],
	"stand_name": [Color(0.6, 0.6, 0.6), 0.0],
	"flag": [Color(0.4, 0.05, 0.04), 0.0],
	"window": [Color(0.05, 0.06, 0.065), 0.0],
	"bottle": [Color(0.09, 0.035, 0.008), 0.0],
	"skylight": [Color(0.3, 0.31, 0.24), 0.0],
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
			var stuff := made_of(mesh, i)
			mesh.surface_set_material(i, surface(stuff.replace("parked_", "service_") if title.trim_suffix("_far") in SERVICE else stuff))
		scene.free()
		_cache[key] = mesh
	return _cache[key]


## What a surface of a model is made of, by the names above.
static func made_of(mesh: Mesh, index: int) -> String:
	return mesh.surface_get_material(index).resource_name


## A metre of ground with the shade of whatever's parked over it.
static func under_car() -> ArrayMesh:
	if not _cache.has("under_car"):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			tool.set_uv(corner)
			tool.set_normal(Vector3.UP)
			tool.add_vertex(Vector3(corner.x * 0.5, 0.0, corner.y * 0.5))
		var mesh := tool.commit()
		var shade := ShaderMaterial.new()
		shade.shader = UNDER_CAR_SHADER
		mesh.surface_set_material(0, shade)
		_cache["under_car"] = mesh
	return _cache["under_car"]


static func surface(title: String) -> Material:
	var key := "surface:" + title
	if not _cache.has(key):
		_cache[key] = _surface(title)
		_cache[key].resource_name = title
	return _cache[key]


## What stands out in the open and keeps its snow.
const SNOWED_ON := ["trailer_skin", "barn_tin", "toilet_roof", "tent_red", "tent_white", "tote", "tarpaulin", "hay", "parked_car", "parked_car_far", "parked_glass", "service_car", "service_car_far", "service_glass"]
const UNDER_CAR_SHADER := preload("res://shaders/photoreal/under_car.gdshader")
## Trucks that work the track: a parked car's stuffs, but worn like a derby car.
const SERVICE := ["parked_wrecker", "parked_ambulance", "parked_fire"]


## Dresses the tents and the trailers for the snow track, or back again:
## their materials outlive the round.
static func set_winter(snowy: bool) -> void:
	for title: String in SNOWED_ON:
		(surface(title) as ShaderMaterial).set_shader_parameter("snow", float(snowy))


## One of SURFACES in another colour, a material of its own.
static func painted(title: String, color: Color) -> ShaderMaterial:
	var material := surface(title).duplicate() as ShaderMaterial
	material.set_shader_parameter("tint", color)
	return material


static func _surface(title: String) -> Material:
	if PARKED.has(title):
		var paint := ShaderMaterial.new()
		paint.shader = PARKED[title]
		paint.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		if title.begins_with("service_car"):
			for map: String in PhotorealCar.MAPS:
				paint.set_shader_parameter(map, load(PhotorealCar.FOLDER + PhotorealCar.MAPS[map] + ".png"))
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
