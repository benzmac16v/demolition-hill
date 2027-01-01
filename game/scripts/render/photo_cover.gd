# SPDX-License-Identifier: GPL-3.0-or-later
# What lies on the ground in the photoreal trial: tufts of scanned grass and
# weeds over the infield and outside the walls, and clods on the clay. All
# MultiMeshes that only draw near the camera; the shader does the fading, plant
# by plant, so the pieces can be large: the processor looks at every node for
# the camera and for each lamp. Where they stand is worked out by
# DHGroundCover. The meshes are made by scripts/build-ground-cover.py.
class_name PhotoCover
extends Node3D

const MODELS: Array[String] = ["res://assets/models/photoreal/ground_cover.glb", "res://assets/models/photoreal/ground_cover_weeds.glb"]
const PLANTS := "res://assets/textures/photoreal/plants/"
const SHADER := "res://shaders/grass_photo.gdshader"
const PATCH := 32.0  # metres
## Of stalks in snow there are so few that fewer, larger pieces draw faster.
const PATCH_IN_SNOW := 48.0
## Metres from the camera where each grows in and shrinks away.
const NEAR := Vector4(-2.0, -1.0, 9.0, 14.0)
## Stalks in snow are few, and pictures of whole clumps look like clods there.
const NEAR_IN_SNOW := Vector4(-2.0, -1.0, 20.0, 32.0)
const FAR := Vector4(0.5, 2.0, 38.0, 64.0)
## Half the cards end sooner, from x to y: further off the rest cover the ground
## by themselves.
const HALF_ENDS := Vector2(20.0, 40.0)
const WEEDS := Vector4(-2.0, -1.0, 24.0, 36.0)
## Where nobody mows: tall tufts gone to seed, which give a field its height
## from far off. In larger pieces, as they're few.
const ROUGH := Vector4(-2.0, -1.0, 115.0, 160.0)
const ROUGH_PATCH := 96.0  # as in DHGroundCover
## Docks and the like, knee-high with a stalk of leaves: where it isn't mown.
const DOCKS := Vector4(-2.0, -1.0, 55.0, 80.0)
## Weeds of other kinds, each scanned: the plant's texture, how far it shows, how
## tall it is and how bright (see _material).
const HERBS := {
	"Nettles": ["nettle", Vector4(-2.0, -1.0, 55.0, 80.0), 0.75, 0.56],
	"Dock": ["dock", Vector4(-2.0, -1.0, 30.0, 44.0), 0.12, 0.7],
	"Sorrel": ["sorrel", Vector4(-2.0, -1.0, 17.0, 26.0), 0.12, 0.66],
}
## How far outside the walls it grows, as in DHGroundCover, whose kinds of
## plants these are, in its order.
const BELT := 46.0
const KINDS: Array[String] = ["Near", "Far", "Rough", "Weeds", "Docks", "Nettles", "Dock", "Sorrel", ""]
## The clumps photographed on the grass scan: x, y, width, height of each in
## the texture, and how wide it is in metres.
const CARDS := [
	[Rect2(0.19, 0.758, 0.31, 0.124), 0.42],
	[Rect2(0.585, 0.762, 0.22, 0.09), 0.3],
	[Rect2(0.027, 0.871, 0.175, 0.106), 0.28],
	[Rect2(0.238, 0.89, 0.262, 0.095), 0.38],
	[Rect2(0.575, 0.862, 0.225, 0.13), 0.3],
]
## The scan's stalks with seeds on them, in the same way.
const STALKS := [
	[Rect2(0.938, 0.225, 0.058, 0.33), 0.11],
	[Rect2(0.925, 0.01, 0.062, 0.245), 0.14],
	[Rect2(0.515, 0.31, 0.063, 0.29), 0.12],
]

static var _models := {}
static var _noisy: DHGroundCover

var _materials := {}
var _snowy := false
var _infield: PhotorealInfield
## Half-metre squares with a bale on them, where nothing tall comes through.
var _covered := {}
var _places: DHGroundCover
var _places_on: RaceTrack


static func model(title: String) -> Mesh:
	if not _models.has(title):
		for path in MODELS:
			var scene: Node = (load(path) as PackedScene).instantiate()
			for thing: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
				_models[String(thing.name)] = thing.mesh
			scene.free()
	return _models[title]


## The infield and the ground outside the walls.
## In snow only dry tufts here and there stick out.
## `infield`: where it's been driven and walked on.
func build(track: RaceTrack, snowy := false, infield: PhotorealInfield = null) -> void:
	_snowy = snowy
	_infield = infield
	var details := track.get_node_or_null("Details") as TrackDetails
	if details != null:
		_covered = covered_by(details.bale_places)
	var patch := PATCH_IN_SNOW if snowy else PATCH
	var area := track.bounds().grow(track.track_width * 0.5 + BELT)
	for bed: Dictionary in _places_of(track).grow(area, patch, snowy):
		_plant(KINDS[bed.kind], bed.buffer, bed.middle, patch)
	if not snowy:
		(_material("far", "grass", FAR, 0.14, 0.88)).set_shader_parameter("half_ends", HALF_ENDS)


## What works out where things grow on `track`.
func _places_of(track: RaceTrack) -> DHGroundCover:
	if _places == null or _places_on != track:
		_places_on = track
		_places = DHGroundCover.new()
		_places.set_noise(SurfaceMaterials.noise_bytes())
		_places.set_track(track.path, track.track_width * 0.5 + track.wall_thickness)
		if _infield != null:
			_infield.tell(_places)
		for square: Vector2i in _covered:
			_places.cover(square)
	return _places


## The squares `places` and a hand's width round them take up.
static func covered_by(places: Array[Transform3D]) -> Dictionary:
	var squares := {}
	for place in places:
		for x: float in [-0.65, -0.2, 0.2, 0.65]:
			for z: float in [-0.75, -0.25, 0.25, 0.75]:
				var at := place * Vector3(x, 0.0, z)
				squares[Vector2i((Vector2(at.x, at.z) * 2.0).floor())] = true
	return squares


## `title` is one of KINDS, in a piece `patch` metres across.
func _plant(title: String, buffer: PackedFloat32Array, middle: Vector3, patch: float) -> void:
	var mesh: Mesh
	var material: ShaderMaterial
	var range_end: float
	var across := ROUGH_PATCH
	match title:
		"Near":
			var near := NEAR_IN_SNOW if _snowy else NEAR
			mesh = model("GrassNear")
			material = _material("near", "grass", near, 0.25, 2.2 if _snowy else 1.7)
			range_end = near.w
			across = patch
		"Far":
			mesh = _cards(0)
			material = _material("far", "grass", FAR, 0.14, 0.88)
			range_end = FAR.w
			across = patch
		"Rough":
			mesh = _tall_tuft()
			material = _material("rough", "grass", ROUGH, 0.5, 0.72)
			range_end = ROUGH.w
		"Weeds":
			mesh = model("Weed")
			material = _material("weeds", "dandelion", WEEDS, 0.1, 0.8)
			range_end = WEEDS.w
		"Docks":
			mesh = _dock()
			material = _material("docks", "dandelion", DOCKS, 0.9, 0.62)
			range_end = DOCKS.w
		_:
			var look: Array = HERBS[title]
			mesh = model(title)
			material = _material(title, look[0], look[1], look[2], look[3])
			range_end = look[1].w
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = mesh
	many.instance_count = buffer.size() / 16
	many.buffer = buffer
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = many
	instance.material_override = material
	instance.position = middle
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = range_end + across * 0.71  # it's measured from the middle
	add_child(instance, true)


## Where a plant at `at` stands, and in w how worn the ground is there; w is
## INF where nothing grows: on the track, under its walls and far outside.
func rooted(track: RaceTrack, at: Vector3, rng: RandomNumberGenerator) -> Vector4:
	return _places_of(track).rooted(at, rng.randf())


## How likely tall grass stands at `flat`: along the walls, `beyond` metres from
## them, and in patches further off.
static func unmown(flat: Vector2, beyond: float) -> float:
	return _anywhere().unmown(flat, beyond)


## Which of HERBS comes up at `flat` beside a tuft, if any; `chance` is 0-1.
static func herb_at(flat: Vector2, worn: float, beyond: float, wild: float, chance: float) -> String:
	return KINDS[_anywhere().herb_at(flat, worn, beyond, wild, chance)]


static func _anywhere() -> DHGroundCover:
	if _noisy == null:
		_noisy = DHGroundCover.new()
		_noisy.set_noise(SurfaceMaterials.noise_bytes())
	return _noisy


## `things` is a list of [transform, colour].
static func tinted(mesh: Mesh, things: Array) -> MultiMesh:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = mesh
	many.instance_count = things.size()
	for i in things.size():
		many.set_instance_transform(i, things[i][0])
		many.set_instance_color(i, things[i][1])
	return many


func _material(key: String, plant: String, shown: Vector4, tall: float, bright: float) -> ShaderMaterial:
	if not _materials.has(key):
		var material := ShaderMaterial.new()
		material.shader = load(SHADER)
		material.set_shader_parameter("blades", load(PLANTS + plant + ".webp"))
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		material.set_shader_parameter("shown", shown)
		material.set_shader_parameter("tall", tall)
		material.set_shader_parameter("bright", bright)
		_materials[key] = material
	return _materials[key]


## Clumps strewn over a metre, each two cards across each other.
static func _cards(which: int) -> Mesh:
	const CLUMPS := 7
	var key := "cards%d" % which
	if not _models.has(key):
		var rng := RandomNumberGenerator.new()
		rng.seed = 21 + which
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in CLUMPS:
			var card: Array = CARDS[i % CARDS.size()]
			var on: Rect2 = card[0]
			var root := Vector3(sqrt(rng.randf()) * 0.5, -0.01, 0.0).rotated(Vector3.UP, rng.randf() * TAU)
			var turn := rng.randf() * TAU
			var wide: float = card[1] * rng.randf_range(0.8, 1.15)
			for side in 2:
				_stand(st, on, root, Vector3.RIGHT.rotated(Vector3.UP, turn + side * PI * 0.5) * wide * 0.5, Vector3.UP * wide * on.size.y / on.size.x)
		_models[key] = st.commit()
	return _models[key]


## Tall grass: stretched clumps with stalks standing out of them.
static func _tall_tuft() -> Mesh:
	if not _models.has("tuft"):
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 9:
			var stalk := i >= 5
			var card: Array = STALKS[i % STALKS.size()] if stalk else CARDS[i % CARDS.size()]
			var on: Rect2 = card[0]
			var root := Vector3(sqrt(rng.randf()) * 0.42, -0.01, 0.0).rotated(Vector3.UP, rng.randf() * TAU)
			var turn := rng.randf() * TAU
			var wide: float = card[1] * rng.randf_range(0.85, 1.2) * (1.0 if stalk else 1.35)
			var tall := wide * on.size.y / on.size.x * (1.0 if stalk else 1.7)
			var lean := Vector3(rng.randf_range(-0.2, 0.2), 0.0, rng.randf_range(-0.2, 0.2)) if stalk else Vector3.ZERO
			# A stalk is not in the middle of its card: two crossed would come apart.
			for side in (1 if stalk else 2):
				_stand(st, on, root, Vector3.RIGHT.rotated(Vector3.UP, turn + side * PI * 0.5) * wide * 0.5, Vector3.UP * tall + lean)
		_models["tuft"] = st.commit()
	return _models["tuft"]


## A weed gone up into a stalk: large leaves at its foot, ever smaller ones up
## the stem, and a spike of rusty seed on top. Made of the scanned dandelion's
## leaves and stem.
static func _dock() -> Mesh:
	const LEAVES := [Rect2(0.02, 0.22, 0.145, 0.7), Rect2(0.2, 0.18, 0.19, 0.6)]
	const STEM := Rect2(0.36, 0.4, 0.6, 0.05)
	const WITHERED := Rect2(0.15, 0.68, 0.15, 0.3)
	if not _models.has("dock"):
		var rng := RandomNumberGenerator.new()
		rng.seed = 8
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for stalk in 2:
			var root := Vector3(0.05 * stalk, -0.01, 0.03 * stalk)
			var top := root + Vector3(rng.randf_range(-0.12, 0.12), 0.85 - 0.25 * stalk, rng.randf_range(-0.12, 0.12))
			for side in 2:
				var across := Vector3.RIGHT.rotated(Vector3.UP, side * PI * 0.5) * 0.007
				_quad(st, [root - across, top - across, top + across, root + across], STEM, true)
			for i in 11:
				var t := i / 11.0
				var from := root.lerp(top, t * 0.8)
				var out := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + rng.randf_range(-0.3, 0.3))
				var long := lerpf(0.34, 0.09, t) * rng.randf_range(0.8, 1.15)
				var wide := out.cross(Vector3.UP) * long * 0.17
				var middle := from + out * long * 0.55 + Vector3.UP * long * lerpf(0.5, 0.3, t)
				var tip := from + out * long + Vector3.UP * long * lerpf(0.25, 0.1, t)
				var on: Rect2 = LEAVES[i % 2]
				# Bent over in the middle, its tip at the top of the picture.
				_quad(st, [from - wide, middle - wide, middle + wide, from + wide], Rect2(on.position.x, on.position.y + on.size.y * 0.5, on.size.x, on.size.y * 0.5))
				_quad(st, [middle - wide, tip - wide, tip + wide, middle + wide], Rect2(on.position.x, on.position.y, on.size.x, on.size.y * 0.5))
			for i in 16:
				# Little whorls of seed, slimmer toward the top.
				var from := root.lerp(top, 0.7 + i * 0.02)
				var across := Vector3.RIGHT.rotated(Vector3.UP, i * 2.1) * (0.017 - i * 0.0008)
				var up := Vector3.UP * 0.026 + across.rotated(Vector3.UP, 1.5) * 0.5
				_quad(st, [from - across * 0.3, from - across + up, from + across + up, from + across * 0.3], Rect2(WITHERED.position + Vector2(0.0, 0.016 * i), Vector2(0.05, 0.05)))
		_models["dock"] = st.commit()
	return _models["dock"]


## Four corners from the lower left round over the top, with the piece `on` of
## the picture upright on them, or lying on its side.
static func _quad(st: SurfaceTool, corners: Array, on: Rect2, lying := false) -> void:
	for k: int in [0, 1, 2, 0, 2, 3]:
		var u := 1.0 if k >= 2 else 0.0
		var v := 0.0 if k in [1, 2] else 1.0
		st.set_normal(Vector3.UP)
		st.set_uv(on.position + on.size * (Vector2(1.0 - v, u) if lying else Vector2(u, v)))
		st.add_vertex(corners[k])


## A card at `root`, `across` its half width, with the piece `on` of the picture.
static func _stand(st: SurfaceTool, on: Rect2, root: Vector3, across: Vector3, high: Vector3) -> void:
	for corner: Vector2 in [Vector2(-1, 0), Vector2(-1, 1), Vector2(1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(1, 0)]:
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(on.position.x + on.size.x * (corner.x * 0.5 + 0.5), on.end.y - on.size.y * corner.y))
		st.add_vertex(root + across * corner.x + high * corner.y)


## Lumps of the same clay as the track's.
static func clod_material() -> StandardMaterial3D:
	if not _models.has("clay"):
		var material := StandardMaterial3D.new()
		var scan := PhotoGround.TEXTURES + "brown_mud_dry/"
		var tint := PhotoGround.CLODS / PhotoGround.MEANS.brown_mud_dry * 0.8
		material.albedo_texture = load(scan + "surface.webp")
		material.albedo_color = Color(tint.x, tint.y, tint.z).linear_to_srgb()
		material.vertex_color_use_as_albedo = true
		material.normal_enabled = true
		material.normal_texture = load(scan + "detail.jpg")
		material.roughness = 1.0
		material.metallic_specular = 0.2
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 0.6
		_models["clay"] = material
	return _models["clay"]
