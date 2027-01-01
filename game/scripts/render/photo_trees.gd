# SPDX-License-Identifier: GPL-3.0-or-later
# Trees of the photoreal ground trial: Poly Haven's scans, seen from sixteen
# sides (see shaders/include/tree_views.gdshaderinc). A tree is two triangles and
# all kinds share one material, so there can be whole woods of them.
class_name PhotoTrees
extends RefCounted

const VIEWS := "res://assets/textures/photoreal/trees/"
## The scans, in the order of scripts/pack-tree-views.sh: how wide a picture is
## for the height of the tree (printed by scripts/bake-tree-views.py), what
## brings its leaves to one summer, and how it compares in height with
## Countryside's own.
const KINDS := [
	["broad_a", 1.405, Vector3(0.84, 0.78, 0.71), 0.9],
	["broad_b", 1.064, Vector3(0.74, 0.92, 0.92), 1.1],
	["broad_c", 1.316, Vector3(0.66, 0.75, 0.9), 1.0],
	["broad_d", 1.91, Vector3(0.73, 0.92, 0.88), 0.8],
	["broad_e", 1.588, Vector3(0.67, 0.85, 0.76), 0.95],
	["bush_a", 2.032, Vector3(0.62, 0.78, 0.62), 0.3],
	["bush_b", 1.449, Vector3(0.62, 0.78, 0.65), 0.35],
	["fir_a", 1.02, Vector3(0.62, 0.74, 0.85), 1.5],
	["fir_b", 1.02, Vector3(0.62, 0.74, 0.85), 1.35],
	["fir_c", 1.02, Vector3(0.52, 0.66, 0.62), 1.0],
]
## Which of them stand for each Countryside.Kind.
const SCANS := [[1, 2, 5, 4, 0, 3, 6], [2, 0, 4], [7, 9, 8, 6]]
## In December: the broad ones have lost their leaves, and there's snow on all.
const WINTER_KINDS := [
	["bare_a", 1.405, Vector3(0.8, 0.8, 0.8), 0.9],
	["bare_b", 1.064, Vector3(0.62, 0.62, 0.62), 1.1],
	["bare_c", 1.316, Vector3(1.0, 1.15, 1.5), 1.0],
	["bare_d", 1.91, Vector3(0.7, 0.7, 0.7), 0.8],
	["bare_e", 1.588, Vector3(0.7, 0.7, 0.7), 0.95],
	["fir_a", 1.02, Vector3(0.5, 0.62, 0.68), 1.5],
	["fir_b", 1.02, Vector3(0.5, 0.62, 0.68), 1.35],
	["fir_c", 1.02, Vector3(0.45, 0.6, 0.56), 1.0],
]
const WINTER_SCANS := [[1, 2, 4, 0, 3], [2, 1, 0], [5, 6, 7, 5, 6]]
## The first of those with needles.
const NEEDLES := 5
## Those that also come as meshes, for the trees nearest the track; in the order
## of scripts/pack-near-trees.sh.
const NEAR := ["broad_b", "broad_c", "broad_d", "broad_e"]
const WINTER_NEAR := ["bare_b", "bare_c", "bare_e"]
## After those, in the winter files only: clumps of a fir for PhotoChristmas. As a
## mesh among the trees it looked worse than its pictures.
const CLUMPS := "fir_a"
const MESHES := "res://assets/models/photoreal/trees/"
## How many of those there are at most.
const MOST_NEAR := 48
## Trees are cheap here, so the hills get woods.
const MORE := 3.0
## Against white every tree shows, and bare ones cost more: their twigs need
## finer pictures.
const MORE_IN_WINTER := 1.9

static var _winter := false
static var _meshes := {}
static var _materials := {}
static var _card: ArrayMesh


## The trees from here on are those of December, or of summer again.
static func set_winter(on: bool) -> void:
	_winter = on


static func kinds() -> Array:
	return WINTER_KINDS if _winter else KINDS


static func scans() -> Array:
	return WINTER_SCANS if _winter else SCANS


static func near() -> Array:
	return WINTER_NEAR if _winter else NEAR


## A tree for Countryside.bed(): one of the scans for that Countryside.Kind, in
## a size of its own. `place` is where one of Countryside's trees would stand.
## `meshed` picks one that bed() can also build as a mesh.
static func pick(place: Transform3D, kind: int, rng: RandomNumberGenerator, meshed := false) -> Array:
	var from: Array = scans()[kind]
	if meshed:
		var with := from.filter(func(scan: int) -> bool: return kinds()[scan][0] in near())
		meshed = not with.is_empty()  # there are none of firs
		from = with if meshed else from
	var which: int = from[rng.randi() % from.size()]
	# Woods have saplings and giants, slim ones and wide ones.
	var size := float(kinds()[which][3]) * lerpf(0.75 if meshed else 0.45, 1.25, sqrt(rng.randf()))
	var wide := size * rng.randf_range(0.85, 1.2)
	var bright := rng.randf_range(0.62, 1.18)
	# Most are much the same green; a few are far bluer or yellower.
	var olive := clampf(rng.randfn(0.45, 0.24), 0.0, 1.0)
	# The shader reads the kind from the alpha, and whether it's mirrored; from
	# 100 on a mesh takes its place near the camera.
	var look := Color(bright * lerpf(0.85, 1.35, olive), bright, bright * lerpf(1.2, 0.8, olive), 100 + which * 2 if meshed else which * 2 + rng.randi() % 2)
	return [place.scaled_local(Vector3(wide, size, wide)), look]


## Countryside.bed() for trees from pick(), of any kinds.
static func bed(title: String, trees: Array, beyond: bool, shadows := false) -> MultiMeshInstance3D:
	var made := Countryside.bed(title, card(), trees, beyond)
	made.material_override = material(beyond)
	# The card turns in the shader: its own box is only half as deep as it gets.
	made.extra_cull_margin = 8.0
	if shadows:
		made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return made


## The meshes that stand in for those of `trees` picked as near ones, one node
## for each kind.
static func meshes(title: String, trees: Array, shadows: bool) -> Array[MultiMeshInstance3D]:
	var made: Array[MultiMeshInstance3D] = []
	for i in near().size():
		var ours := trees.filter(func(tree: Array) -> bool: return tree[1].a >= 100.0 and kinds()[int(tree[1].a - 100.0) / 2][0] == near()[i])
		if ours.is_empty():
			continue
		var bed := Countryside.bed("%s_%s" % [title, near()[i]], _mesh(near()[i]), ours, true)
		bed.material_override = near_material(i)
		if shadows:
			bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		made.append(bed)
	return made


static func _mesh(tree: String) -> Mesh:
	if not _meshes.has(tree):
		var scene: Node = (load(MESHES + tree + ".glb") as PackedScene).instantiate()
		_meshes[tree] = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		scene.free()
	return _meshes[tree]


## `which` in near(), or the one after them for CLUMPS.
static func near_material(which: int) -> ShaderMaterial:
	var tree: String = near()[which] if which < near().size() else CLUMPS
	var key := [tree, _winter]
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/tree_near.gdshader")
		for picture in ["look", "shape", "bark"]:
			made.set_shader_parameter(picture, load(VIEWS + ("winter_near_%s.webp" if _winter else "near_%s.webp") % picture))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("layer", float(which))
		for scan: Array in kinds():
			if scan[0] == tree:
				made.set_shader_parameter("tint", scan[2])
		made.set_shader_parameter("snow", 1.0 if _winter else 0.0)
		made.set_shader_parameter("needles", tree.begins_with("fir"))
		_materials[key] = made
	return _materials[key]


## One metre square, standing on its lower edge.
static func card() -> ArrayMesh:
	if _card == null:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(-0.5, 1, 0), Vector3(0.5, 1, 0), Vector3(0.5, 0, 0)])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		_card = ArrayMesh.new()
		_card.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _card


## `beyond` the fairground they have the haze of the hills.
static func material(beyond: bool) -> ShaderMaterial:
	var key := [beyond, _winter]
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/tree_views_far.gdshader" if beyond else "res://shaders/tree_views.gdshader")
		if beyond and PhotoSky.wanted():
			made.shader = load(PhotoSky.TREES)
		made.set_shader_parameter("look", load(VIEWS + ("winter_look.webp" if _winter else "look.webp")))
		made.set_shader_parameter("shape", load(VIEWS + ("winter_shape.webp" if _winter else "shape.webp")))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("spans", PackedFloat32Array(_ten(0.0, 1)))
		made.set_shader_parameter("tints", PackedVector3Array(_ten(Vector3.ONE, 2)))
		made.set_shader_parameter("snow", 1.0 if _winter else 0.0)
		made.set_shader_parameter("needles_from", float(NEEDLES))
		_materials[key] = made
	return _materials[key]


## One thing about each kind, as many as the shader has room for.
static func _ten(none: Variant, which: int) -> Array:
	var all := kinds().map(func(kind: Array) -> Variant: return kind[which])
	while all.size() < 10:
		all.append(none)
	return all
