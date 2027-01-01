# SPDX-License-Identifier: GPL-3.0-or-later
# What lies on the ground in the photoreal trial: tufts of scanned grass and
# weeds over the infield and outside the walls, and clods on the clay. All
# MultiMeshes that only draw near the camera; the shader does the fading, plant
# by plant, so the pieces can be large: the processor looks at every node for
# the camera and for each lamp. The meshes are made by
# scripts/build-ground-cover.py.
class_name PhotoCover
extends Node3D

const MODELS: Array[String] = ["res://assets/models/photoreal/ground_cover.glb", "res://assets/models/photoreal/ground_cover_weeds.glb"]
const PLANTS := "res://assets/textures/photoreal/plants/"
const SHADER := "res://shaders/grass_photo.gdshader"
const PATCH := 32.0  # metres
## Of stalks in snow there are so few that fewer, larger pieces draw faster.
const PATCH_IN_SNOW := 48.0
const FAR_PER_M2 := 15.0
const WEEDS_PER_M2 := 0.35
## Real blades between the cards, where a camera can get close: along the walls.
const NEAR_PER_M2 := 2.5
const NEAR_STRIP := 11.0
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
const ROUGH_PER_M2 := 1.1
const ROUGH_PATCH := 96.0
## Docks and the like, knee-high with a stalk of leaves: where it isn't mown.
const DOCKS_PER_M2 := 0.3
const DOCKS := Vector4(-2.0, -1.0, 55.0, 80.0)
## Weeds of other kinds, each scanned: the plant's texture, how far it shows, how
## tall it is and how bright (see _material).
const HERBS := {
	"Nettles": ["nettle", Vector4(-2.0, -1.0, 55.0, 80.0), 0.75, 0.56],
	"Dock": ["dock", Vector4(-2.0, -1.0, 30.0, 44.0), 0.12, 0.7],
	"Sorrel": ["sorrel", Vector4(-2.0, -1.0, 17.0, 26.0), 0.12, 0.66],
}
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
## The scan's stalks with seeds on them, in the same way.
const STALKS := [
	[Rect2(0.938, 0.225, 0.058, 0.33), 0.11],
	[Rect2(0.925, 0.01, 0.062, 0.245), 0.14],
	[Rect2(0.515, 0.31, 0.063, 0.29), 0.12],
]

static var _models := {}

var _materials := {}
var _snowy := false
var _infield: PhotorealInfield
var _patch := PATCH
## By which piece of ROUGH_PATCH metres: what grows too thinly for small ones.
var _rough := {}
## Half-metre squares with a bale on them, where nothing tall comes through.
var _covered := {}
var _weeds := {}
var _docks := {}
var _herbs := {"Nettles": {}, "Dock": {}, "Sorrel": {}}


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
	_patch = PATCH_IN_SNOW if snowy else PATCH
	var details := track.get_node_or_null("Details") as TrackDetails
	if details != null:
		_covered = covered_by(details.bale_places)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var bounds := track.bounds().grow(track.track_width * 0.5 + BELT)
	var columns := ceili(bounds.size.x / _patch)
	var rows := ceili(bounds.size.y / _patch)
	for column in columns:
		for row in rows:
			_grow(track, bounds.position + Vector2(column, row) * _patch, rng)
	if not snowy:
		(_material("far", "grass", FAR, 0.14, 0.88)).set_shader_parameter("half_ends", HALF_ENDS)
	_plant_pieces("Rough", _tall_tuft(), _rough, _material("rough", "grass", ROUGH, 0.5, 0.72), ROUGH.w)
	_plant_pieces("Weeds", model("Weed"), _weeds, _material("weeds", "dandelion", WEEDS, 0.1, 0.8), WEEDS.w)
	if not snowy:
		_plant_pieces("Docks", _dock(), _docks, _material("docks", "dandelion", DOCKS, 0.9, 0.62), DOCKS.w)
		for title: String in HERBS:
			var look: Array = HERBS[title]
			_plant_pieces(title, model(title), _herbs[title], _material(title, look[0], look[1], look[2], look[3]), look[1].w)


## The squares `places` and a hand's width round them take up.
static func covered_by(places: Array[Transform3D]) -> Dictionary:
	var squares := {}
	for place in places:
		for x: float in [-0.65, -0.2, 0.2, 0.65]:
			for z: float in [-0.75, -0.25, 0.25, 0.75]:
				var at := place * Vector3(x, 0.0, z)
				squares[Vector2i((Vector2(at.x, at.z) * 2.0).floor())] = true
	return squares


static func _add(pieces: Dictionary, place: Transform3D, tint: Color) -> void:
	var piece := Vector2i(floori(place.origin.x / ROUGH_PATCH), floori(place.origin.z / ROUGH_PATCH))
	if not pieces.has(piece):
		pieces[piece] = []
	pieces[piece].append([place, tint])


func _plant_pieces(title: String, mesh: Mesh, pieces: Dictionary, material: Material, range_end: float) -> void:
	for piece: Vector2i in pieces:
		var centre := Vector3(piece.x + 0.5, 0.0, piece.y + 0.5) * ROUGH_PATCH
		_plant(title, mesh, pieces[piece].map(func(plant: Array) -> Array: return [plant[0].translated(-centre), plant[1]]),
			centre, material, range_end, ROUGH_PATCH)
	pieces.clear()


func _grow(track: RaceTrack, corner: Vector2, rng: RandomNumberGenerator) -> void:
	var centre := Vector3(corner.x + _patch * 0.5, 0.0, corner.y + _patch * 0.5)
	var reach := track.track_width * 0.5 + track.wall_thickness
	var here := absf(track.track_coords(centre).y)
	if here > reach + BELT + _patch and track.infield_depth(centre) < 0.0:
		return
	var near := []
	var far := []
	# Their own chances, so the grass stands where it always has.
	var herb := RandomNumberGenerator.new()
	herb.seed = hash(corner)
	for i in int(_patch * _patch * FAR_PER_M2):
		var at := Vector3(corner.x + rng.randf() * _patch, 0.0, corner.y + rng.randf() * _patch)
		var root := rooted(track, at, rng)
		if root.w == INF:
			continue
		at.y = root.y
		var worn := root.w
		if rng.randf() > 1.0 - smoothstep(0.3, 0.95, worn):
			continue
		if _snowy and rng.randf() > lerpf(0.005, 0.07, smoothstep(0.45, 0.75, SurfaceMaterials.macro_at(Vector2(at.x, at.z) * 0.05))):
			continue
		var dry := 1.0 if _snowy else clampf(worn * 1.1 + rng.randf_range(-0.12, 0.16), 0.0, 1.0)
		var bright := rng.randf_range(0.88, 1.1)
		if _snowy:
			bright *= 0.62  # last summer's, wet through
		var tint := Color(bright * rng.randf_range(0.9, 1.12), bright, bright * (1.3 if _snowy else 0.9), dry)
		var size := rng.randf_range(0.45, 1.15) * lerpf(1.1, 0.7, clampf(worn, 0.0, 1.0))
		if not _snowy:
			var flat := Vector2(at.x, at.z)
			# In tussocks, lusher here and yellower there.
			size *= lerpf(0.5, 1.5, smoothstep(0.3, 0.7, SurfaceMaterials.macro_at(flat * 0.24)))
			var lush := smoothstep(0.36, 0.64, SurfaceMaterials.macro_at(flat * 0.021 + Vector2(0.6, 0.3)))
			tint *= Color(lerpf(1.16, 0.78, lush), lerpf(1.06, 0.88, lush), lerpf(0.9, 0.85, lush), 1.0)
			var wild := unmown(flat, absf(track.track_coords(at).y) - reach)
			tint *= mown(at, track).lerp(Color.WHITE, minf(1.0, wild * 2.0))
			# Each clump its own kind of grass: bluish, yellow-green, or brown
			# with seed.
			var kind := SurfaceMaterials.macro_at(flat * 0.47 + Vector2(0.3, 0.8))
			tint *= Color(0.8, 0.95, 1.1).lerp(Color(1.1, 1.02, 0.76), smoothstep(0.38, 0.62, kind))
			dry = clampf(dry + 0.45 * smoothstep(0.62, 0.74, kind) + 0.15 * wild, 0.0, 1.0)
			tint.a = dry
			size *= 1.0 + 0.75 * wild
			var open := not _covered.has(Vector2i((flat * 2.0).floor()))
			if rng.randf() < DOCKS_PER_M2 / FAR_PER_M2 * (0.1 + wild) * (1.0 + 2.0 * smoothstep(0.5, 0.9, worn)):
				var tall := rng.randf_range(0.5, 1.2)
				var turn := rng.randf() * TAU
				var browned := 0.35 * rng.randf() * rng.randf()
				if open:
					_add(_docks, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(tall, tall, tall)), at),
						Color(bright * 1.05, bright, bright * 0.9, browned))
			var which := herb_at(flat, worn, absf(track.track_coords(at).y) - reach, wild, herb.randf())
			if which != "" and open:
				var tall: float = herb.randf_range(0.65, 1.3) * {"Nettles": 1.0, "Dock": 1.25, "Sorrel": 1.5}[which]
				# Flat to the ground where feet go, and each leaning its own way.
				var lies := Basis(Vector3.UP, herb.randf() * TAU).scaled(Vector3(tall, tall * herb.randf_range(0.8, 1.15), tall))
				var pale := herb.randf_range(0.85, 1.12)
				_add(_herbs[which], Transform3D(lies, at), Color(pale * 0.88, pale, pale * 0.84, 0.5 * pow(herb.randf(), 3.0)))
			if rng.randf() < ROUGH_PER_M2 / FAR_PER_M2 * wild:
				var high := rng.randf_range(0.55, 1.25)
				_add(_rough, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(high, high, high)), at),
					Color(tint.r, tint.g, tint.b, clampf(dry + rng.randf_range(0.1, 0.65), 0.0, 1.0)))
		var place := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(size, size, size)), at - centre)
		if _snowy:
			near.append([place, tint])
			continue
		far.append([place, tint])
		if rng.randf() < NEAR_PER_M2 / FAR_PER_M2 and absf(track.track_coords(at).y) < reach + NEAR_STRIP:
			near.append([place, tint])
		if rng.randf() < WEEDS_PER_M2 / FAR_PER_M2 and not _snowy:
			_add(_weeds, Transform3D(place.basis, at), Color(bright, bright, bright, 0.0))
	var range_near := NEAR_IN_SNOW if _snowy else NEAR
	_plant("Near", model("GrassNear"), near, centre, _material("near", "grass", range_near, 0.25, 2.2 if _snowy else 1.7), range_near.w, _patch)
	_plant("Far", _cards(0), far, centre, _material("far", "grass", FAR, 0.14, 0.88), FAR.w, _patch)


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
		var worn := wear_at(at, PhotoGround.INFIELD_WORN)
		if inside < 7.0:
			worn += edge_wear(inside, SurfaceMaterials.macro_at(Vector2(at.x, at.z) * 0.15 + Vector2(0.2, 0.9)))
		if _infield != null:
			worn += _infield.wear_at(Vector2(at.x, at.z))
		# Nothing drives or mows right along the wall.
		return Vector4(at.x, 0.02, at.z, minf(worn, lerpf(0.45, worn, smoothstep(0.35, 0.8, beyond))))
	if rng.randf() < smoothstep(BELT_THINS, BELT, beyond):
		return NOWHERE  # ever sparser, so there's no line where it ends
	var ground := track.point_at(coords.x, coords.y)
	if Vector2(ground.x - at.x, ground.z - at.z).length() > 0.5:
		return NOWHERE  # nearer to another stretch of the lap
	return Vector4(at.x, ground.y, at.z, wear_at(at, 0.24 if ground.y > 0.03 else 0.62))


## The clay thrown over the wall keeps a ragged strip behind it bare, `inside`
## metres from it; the same as in ground_photo.gdshader.
static func edge_wear(inside: float, small: float) -> float:
	return smoothstep(4.5, 0.3, inside + (small - 0.5) * 5.0) * 0.5


## How likely tall grass stands at `flat`: along the walls, `beyond` metres from
## them, where a mower can't get, and in patches further off.
static func unmown(flat: Vector2, beyond: float) -> float:
	var patchy := smoothstep(0.555, 0.585, SurfaceMaterials.macro_at(flat * 0.0135 + Vector2(0.15, 0.45)) + (SurfaceMaterials.macro_at(flat * 0.11) - 0.5) * 0.05)
	var ragged := SurfaceMaterials.macro_at(flat * 0.11)
	return clampf(patchy * smoothstep(0.3, 0.6, ragged) + smoothstep(1.3, 0.35, beyond) * (0.35 + ragged), 0.0, 1.0)


## Which of HERBS comes up at `flat` beside a tuft, if any; `chance` is 0-1.
## Nettles in beds along the walls and in rough corners, docks where the ground
## has been opened, and sorrel in mats in the thin turf.
static func herb_at(flat: Vector2, worn: float, beyond: float, wild: float, chance: float) -> String:
	var bed := smoothstep(0.5, 0.6, SurfaceMaterials.macro_at(flat * 0.083 + Vector2(0.9, 0.2)))
	var nettles := 0.17 * bed * smoothstep(0.35, 0.8, wild) * (1.0 - smoothstep(0.5, 0.8, worn)) * smoothstep(0.1, 0.25, beyond)
	var docks := 0.045 * smoothstep(0.3, 0.55, worn) + 0.012 * wild
	var mat := smoothstep(0.58, 0.66, SurfaceMaterials.macro_at(flat * 0.19 + Vector2(0.4, 0.7)))
	var sorrel := 0.24 * mat * (1.0 - wild) * smoothstep(0.1, 0.3, worn) * (1.0 - smoothstep(0.7, 0.9, worn))
	if chance < nettles:
		return "Nettles"
	if chance < nettles + docks:
		return "Dock"
	return "Sorrel" if chance < nettles + docks + sorrel else ""


## The stripes a mower leaves on the infield, going up and down it; the same as
## in ground_photo.gdshader.
static func mown(at: Vector3, track: RaceTrack) -> Color:
	if track.infield_depth(at) < 0.0:
		return Color.WHITE
	var way := at.z + (SurfaceMaterials.macro_at(Vector2(at.x, at.z) * 0.006) - 0.5) * 9.0
	var shade := lerpf(0.9, 1.08, smoothstep(-0.25, 0.25, sin(way * TAU / 5.2)))
	return Color(shade, shade, shade, 1.0)


## The same sums as ground_photo.gdshader, so the grass thins out where the
## ground under it is worn. `worn` is the material's.
func wear_at(at: Vector3, worn: float) -> float:
	var flat := Vector2(at.x, at.z)
	var macro := SurfaceMaterials.macro_at(flat * 0.009)
	var middling := SurfaceMaterials.macro_at(flat * 0.037 + Vector2(0.5, 0.2))
	var small := SurfaceMaterials.macro_at(flat * 0.15 + Vector2(0.2, 0.9))
	var path := SurfaceMaterials.macro_at(flat * 0.0045 + Vector2(0.7, 0.1))
	var trampled := smoothstep(0.035, 0.008, absf(path - 0.5)) * 0.42
	return worn + trampled + (macro - 0.5) * 1.1 + (middling - 0.5) * 0.7 + (small - 0.5) * 0.35


func _plant(title: String, mesh: Mesh, plants: Array, centre: Vector3, material: Material, range_end: float, across: float) -> void:
	if plants.is_empty():
		return
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = tinted(mesh, plants)
	instance.material_override = material
	instance.position = centre
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = range_end + across * 0.71  # it's measured from the middle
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
