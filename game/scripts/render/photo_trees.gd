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
## Trees are cheap here, so the hills get woods.
const MORE := 3.0

static var _materials := {}
static var _card: ArrayMesh


## A tree for Countryside.bed(): one of the scans for that Countryside.Kind, in
## a size of its own. `place` is where one of Countryside's trees would stand.
static func pick(place: Transform3D, kind: int, rng: RandomNumberGenerator) -> Array:
	var which: int = SCANS[kind][rng.randi() % SCANS[kind].size()]
	# Woods have saplings and giants, slim ones and wide ones.
	var size := float(KINDS[which][3]) * lerpf(0.45, 1.25, sqrt(rng.randf()))
	var wide := size * rng.randf_range(0.85, 1.2)
	var bright := rng.randf_range(0.5, 1.15)
	var olive := rng.randf()  # from blue-green
	# The shader reads the kind from the alpha, and whether it's mirrored.
	var look := Color(bright * lerpf(0.85, 1.35, olive), bright, bright * lerpf(1.2, 0.8, olive), which * 2 + rng.randi() % 2)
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
	if not _materials.has(beyond):
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/tree_views_far.gdshader" if beyond else "res://shaders/tree_views.gdshader")
		made.set_shader_parameter("look", load(VIEWS + "look.webp"))
		made.set_shader_parameter("shape", load(VIEWS + "shape.webp"))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("spans", PackedFloat32Array(KINDS.map(func(kind: Array) -> float: return kind[1])))
		made.set_shader_parameter("tints", PackedVector3Array(KINDS.map(func(kind: Array) -> Vector3: return kind[2])))
		_materials[beyond] = made
	return _materials[beyond]
