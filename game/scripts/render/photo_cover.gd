# SPDX-License-Identifier: GPL-3.0-or-later
# What lies on the ground in the photoreal trial: tufts of scanned grass and
# weeds over the infield and outside the walls, and clods on the clay. All
# MultiMeshes that only draw near the camera; the shader does the fading, plant
# by plant, so the pieces can be large: the processor looks at every node for
# the camera and for each lamp. The meshes are made by
# scripts/build-ground-cover.py.
class_name PhotoCover
extends Node3D

const MODELS := "res://assets/models/photoreal/ground_cover.glb"
const PLANTS := "res://assets/textures/photoreal/plants/"
const SHADER := "res://shaders/grass_photo.gdshader"
const PATCH := 32.0  # metres
const FAR_PER_M2 := 15.0
const WEEDS_PER_M2 := 0.35
## Real blades between the cards, where a camera can get close: along the walls.
const NEAR_PER_M2 := 2.5
const NEAR_STRIP := 11.0
## Metres from the camera where each grows in and shrinks away.
const NEAR := Vector4(-2.0, -1.0, 9.0, 14.0)
## Stalks in snow are few, and pictures of whole clumps look like clods there.
const NEAR_IN_SNOW := Vector4(-2.0, -1.0, 28.0, 45.0)
const FAR := Vector4(0.5, 2.0, 50.0, 80.0)
## Half the cards end sooner: further off the rest cover the ground by themselves.
const MIDDLE := Vector4(0.5, 2.0, 20.0, 40.0)
const WEEDS := Vector4(-2.0, -1.0, 24.0, 36.0)
## How far outside the walls it grows, and from where on it gets sparse.
const BELT := 46.0
const BELT_THINS := 14.0
## The clumps photographed on the grass scan: x, y, width, height of each in
## the texture, and how wide it is in metres.
const CARDS := [
	[Rect2(0.19, 0.758, 0.31, 0.124), 0.42],
	[Rect2(0.585, 0.762, 0.22, 0.09), 0.3],
	[Rect2(0.027, 0.871, 0.175, 0.106), 0.28],
	[Rect2(0.238, 0.89, 0.262, 0.095), 0.38],
	[Rect2(0.575, 0.862, 0.225, 0.13), 0.3],
]

static var _models := {}

var _materials := {}
var _snowy := false
var _noise: Image = SurfaceMaterials.macro_noise_image()


static func model(title: String) -> Mesh:
	if not _models.has(title):
		var scene: Node = (load(MODELS) as PackedScene).instantiate()
		for thing: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			_models[String(thing.name)] = thing.mesh
		scene.free()
	return _models[title]


## The infield and the ground outside the walls.
## In snow only dry tufts here and there stick out.
func build(track: RaceTrack, snowy := false) -> void:
	_snowy = snowy
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var bounds := track.bounds().grow(track.track_width * 0.5 + BELT)
	var columns := ceili(bounds.size.x / PATCH)
	var rows := ceili(bounds.size.y / PATCH)
	for column in columns:
		for row in rows:
			_grow(track, bounds.position + Vector2(column, row) * PATCH, rng)


func _grow(track: RaceTrack, corner: Vector2, rng: RandomNumberGenerator) -> void:
	var centre := Vector3(corner.x + PATCH * 0.5, 0.0, corner.y + PATCH * 0.5)
	var reach := track.track_width * 0.5 + track.wall_thickness
	var here := absf(track.track_coords(centre).y)
	if here > reach + BELT + PATCH and track.infield_depth(centre) < 0.0:
		return
	var near := []
	var far := []
	var middle := []
	var weeds := []
	for i in int(PATCH * PATCH * FAR_PER_M2):
		var at := Vector3(corner.x + rng.randf() * PATCH, 0.0, corner.y + rng.randf() * PATCH)
		var root := rooted(track, at, rng)
		if root.w == INF:
			continue
		at.y = root.y
		var worn := root.w
		if rng.randf() > 1.0 - smoothstep(0.3, 0.95, worn):
			continue
		if _snowy and rng.randf() > lerpf(0.01, 0.1, smoothstep(0.45, 0.75, _noise_at(Vector2(at.x, at.z) * 0.05))):
			continue
		var dry := 1.0 if _snowy else clampf(worn * 1.1 + rng.randf_range(-0.12, 0.16), 0.0, 1.0)
		var bright := rng.randf_range(0.88, 1.1)
		if _snowy:
			bright *= 0.62  # last summer's, wet through
		var tint := Color(bright * rng.randf_range(0.9, 1.12), bright, bright * (1.3 if _snowy else 0.9), dry)
		var size := rng.randf_range(0.45, 1.15) * lerpf(1.1, 0.7, clampf(worn, 0.0, 1.0))
		var place := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size, size)), at - centre)
		if _snowy:
			near.append([place, tint])
			continue
		(far if i % 2 == 0 else middle).append([place, tint])
		if rng.randf() < NEAR_PER_M2 / FAR_PER_M2 and absf(track.track_coords(at).y) < reach + NEAR_STRIP:
			near.append([place, tint])
		if rng.randf() < WEEDS_PER_M2 / FAR_PER_M2 and not _snowy:
			weeds.append([place, Color(bright, bright, bright, 0.0)])
	var range_near := NEAR_IN_SNOW if _snowy else NEAR
	_plant("Near", model("GrassNear"), near, centre, _material("near", "grass", range_near, 0.25, 2.2), range_near.w)
	_plant("Far", _cards(0), far, centre, _material("far", "grass", FAR, 0.14, 1.15), FAR.w)
	_plant("Middle", _cards(1), middle, centre, _material("middle", "grass", MIDDLE, 0.14, 1.15), MIDDLE.w)
	_plant("Weeds", model("Weed"), weeds, centre, _material("weeds", "dandelion", WEEDS, 0.1, 0.8), WEEDS.w)


## Where a plant at `at` stands, and in w how worn the ground is there; w is
## INF where nothing grows: on the track, under its walls and far outside.
func rooted(track: RaceTrack, at: Vector3, rng: RandomNumberGenerator) -> Vector4:
	const NOWHERE := Vector4(0.0, 0.0, 0.0, INF)
	var coords := track.track_coords(at)
	var beyond := absf(coords.y) - track.track_width * 0.5 - track.wall_thickness
	if beyond < 0.12:
		return NOWHERE
	var inside := track.infield_depth(at)
	if inside >= 0.0:
		var edge := smoothstep(0.82, 1.0, 1.0 - clampf(inside / 40.0, 0.0, 1.0)) * 0.75
		return Vector4(at.x, 0.02, at.z, wear_at(at, PhotoGround.INFIELD_WORN) + edge)
	if rng.randf() < smoothstep(BELT_THINS, BELT, beyond):
		return NOWHERE  # ever sparser, so there's no line where it ends
	var ground := track.point_at(coords.x, coords.y)
	if Vector2(ground.x - at.x, ground.z - at.z).length() > 0.5:
		return NOWHERE  # nearer to another stretch of the lap
	return Vector4(at.x, ground.y, at.z, wear_at(at, 0.24 if ground.y > 0.03 else 0.62))


## The same sums as ground_photo.gdshader, so the grass thins out where the
## ground under it is worn. `worn` is the material's.
func wear_at(at: Vector3, worn: float) -> float:
	var flat := Vector2(at.x, at.z)
	var macro := _noise_at(flat * 0.009)
	var middling := _noise_at(flat * 0.037 + Vector2(0.5, 0.2))
	var small := _noise_at(flat * 0.15 + Vector2(0.2, 0.9))
	var path := _noise_at(flat * 0.0045 + Vector2(0.7, 0.1))
	var trampled := smoothstep(0.035, 0.008, absf(path - 0.5)) * 0.42
	return worn + trampled + (macro - 0.5) * 1.1 + (middling - 0.5) * 0.7 + (small - 0.5) * 0.35


func _noise_at(uv: Vector2) -> float:
	var size := _noise.get_size()
	return _noise.get_pixel(posmod(int(floorf(uv.x * size.x)), size.x), posmod(int(floorf(uv.y * size.y)), size.y)).r


func _plant(title: String, mesh: Mesh, plants: Array, centre: Vector3, material: Material, range_end: float) -> void:
	if plants.is_empty():
		return
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = tinted(mesh, plants)
	instance.material_override = material
	instance.position = centre
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = range_end + PATCH * 0.71  # it's measured from the middle
	add_child(instance, true)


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
				var across := Vector3.RIGHT.rotated(Vector3.UP, turn + side * PI * 0.5) * wide * 0.5
				var high := Vector3.UP * wide * on.size.y / on.size.x
				for corner: Vector2 in [Vector2(-1, 0), Vector2(-1, 1), Vector2(1, 1), Vector2(-1, 0), Vector2(1, 1), Vector2(1, 0)]:
					st.set_normal(Vector3.UP)
					st.set_uv(Vector2(on.position.x + on.size.x * (corner.x * 0.5 + 0.5), on.end.y - on.size.y * corner.y))
					st.add_vertex(root + across * corner.x + high * corner.y)
		_models[key] = st.commit()
	return _models[key]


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
