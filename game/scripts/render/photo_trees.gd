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
## Those that also come as meshes, for the trees nearest the track; in the order
## of scripts/pack-near-trees.sh.
const NEAR := ["broad_b", "broad_c", "broad_d", "broad_e", "fir_a"]
const MESHES := "res://assets/models/photoreal/trees/"
## How many of those there are at most.
const MOST_NEAR := 48
## Trees are cheap here, so the hills get woods.
const MORE := 3.0

static var _meshes := {}
static var _materials := {}
static var _card: ArrayMesh


## A tree for Countryside.bed(): one of the scans for that Countryside.Kind, in
## a size of its own. `place` is where one of Countryside's trees would stand.
## `near` picks one that bed() can also build as a mesh.
static func pick(place: Transform3D, kind: int, rng: RandomNumberGenerator, near := false) -> Array:
	var from: Array = SCANS[kind]
	if near:
		from = from.filter(func(scan: int) -> bool: return KINDS[scan][0] in NEAR)
	var which: int = from[rng.randi() % from.size()]
	# Woods have saplings and giants, slim ones and wide ones.
	var size := float(KINDS[which][3]) * lerpf(0.75 if near else 0.45, 1.25, sqrt(rng.randf()))
	var wide := size * rng.randf_range(0.85, 1.2)
	var bright := rng.randf_range(0.5, 1.15)
	var olive := rng.randf()  # from blue-green
	# The shader reads the kind from the alpha, and whether it's mirrored; from
	# 100 on a mesh takes its place near the camera.
	var look := Color(bright * lerpf(0.85, 1.35, olive), bright, bright * lerpf(1.2, 0.8, olive), 100 + which * 2 if near else which * 2 + rng.randi() % 2)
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
	for i in NEAR.size():
		var ours := trees.filter(func(tree: Array) -> bool: return tree[1].a >= 100.0 and KINDS[int(tree[1].a - 100.0) / 2][0] == NEAR[i])
		if ours.is_empty():
			continue
		var bed := Countryside.bed("%s_%s" % [title, NEAR[i]], _mesh(NEAR[i]), ours, true)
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


static func near_material(which: int) -> ShaderMaterial:
	var key := NEAR[which] as String
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/tree_near.gdshader")
		for picture in ["look", "shape", "bark"]:
			made.set_shader_parameter(picture, load(VIEWS + "near_%s.webp" % picture))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("layer", float(which))
		for scan: Array in KINDS:
			if scan[0] == key:
				made.set_shader_parameter("tint", scan[2])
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
