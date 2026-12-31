# SPDX-License-Identifier: GPL-3.0-or-later
# Trees of the photoreal ground trial: Poly Haven's scans, seen from sixteen
# sides (see shaders/include/tree_views.gdshaderinc). A tree is two triangles,
# so there can be whole woods of them.
class_name PhotoTrees
extends RefCounted

const VIEWS := "res://assets/textures/photoreal/trees/"
## For each Countryside.Kind: the scans, how wide a picture is for the height
## of the tree (printed by scripts/bake-tree-views.py), what brings its
## leaves to one summer, and how it compares in height with Countryside's own.
const BROAD_A := ["broad_a", 1.405, Vector3(0.84, 0.78, 0.71), 0.9]
const BROAD_B := ["broad_b", 1.064, Vector3(0.74, 0.92, 0.92), 1.1]
const BROAD_C := ["broad_c", 1.316, Vector3(0.66, 0.75, 0.9), 1.0]
const BROAD_D := ["broad_d", 1.91, Vector3(0.73, 0.92, 0.88), 0.8]
const BROAD_E := ["broad_e", 1.588, Vector3(0.67, 0.85, 0.76), 0.95]
const BUSH_A := ["bush_a", 2.032, Vector3(0.62, 0.78, 0.62), 0.3]
const BUSH_B := ["bush_b", 1.449, Vector3(0.62, 0.78, 0.65), 0.35]
const FIR_A := ["fir_a", 1.02, Vector3(0.62, 0.74, 0.85), 1.5]
const FIR_B := ["fir_b", 1.02, Vector3(0.62, 0.74, 0.85), 1.35]
const FIR_C := ["fir_c", 1.02, Vector3(0.52, 0.66, 0.62), 1.0]
const SCANS := [
	[BROAD_B, BROAD_C, BUSH_A, BROAD_E, BROAD_A, BROAD_D, BUSH_B],
	[BROAD_C, BROAD_A, BROAD_E],
	[FIR_A, FIR_C, FIR_B, BUSH_B],
]
## Trees are cheap here, so the hills get woods.
const MORE := 3.0

static var _materials := {}
static var _card: ArrayMesh


## Like Countryside.bed(), one for each scan of that `kind`. `trees` is a list
## of [transform, tint].
static func beds(title: String, kind: int, trees: Array, beyond: bool, shadows := false) -> Array[MultiMeshInstance3D]:
	var sorted: Array[Array] = []
	for scan in SCANS[kind]:
		sorted.append([])
	var rng := RandomNumberGenerator.new()
	rng.seed = title.hash()
	for i in trees.size():
		var which := i % sorted.size()
		# Woods have saplings and giants, slim ones and wide ones.
		var size := float(SCANS[kind][which][3]) * lerpf(0.45, 1.25, sqrt(rng.randf()))
		var wide := size * rng.randf_range(0.85, 1.2)
		var place: Transform3D = trees[i][0]
		sorted[which].append([place.scaled_local(Vector3(wide, size, wide)), trees[i][1]])
	var made: Array[MultiMeshInstance3D] = []
	for i in sorted.size():
		if sorted[i].is_empty():
			continue
		var bed := Countryside.bed("%s_%d" % [title, i], card(), sorted[i], beyond)
		bed.material_override = material(SCANS[kind][i], beyond)
		# The card turns in the shader: its own box is only half as deep as it gets.
		bed.extra_cull_margin = 8.0
		if shadows:
			bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		made.append(bed)
	return made


static func tint(rng: RandomNumberGenerator) -> Color:
	var bright := rng.randf_range(0.5, 1.15)
	# From blue-green to olive; the alpha mirrors every other one.
	var olive := rng.randf()
	return Color(bright * lerpf(0.85, 1.35, olive), bright, bright * lerpf(1.2, 0.8, olive), float(rng.randi() % 2))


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


static func material(scan: Array, beyond: bool) -> ShaderMaterial:
	var key := [scan[0], beyond]
	if not _materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = load("res://shaders/tree_views_far.gdshader" if beyond else "res://shaders/tree_views.gdshader")
		made.set_shader_parameter("look", load(VIEWS + scan[0] + "/look.webp"))
		made.set_shader_parameter("shape", load(VIEWS + scan[0] + "/shape.webp"))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("span", scan[1])
		made.set_shader_parameter("tint", scan[2])
		_materials[key] = made
	return _materials[key]


## The materials of the trees beyond the fairground, to give the haze to.
static func far_materials() -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for kind: Array in SCANS:
		for scan: Array in kind:
			var made := material(scan, true)
			if made not in found:
				found.append(made)
	return found
