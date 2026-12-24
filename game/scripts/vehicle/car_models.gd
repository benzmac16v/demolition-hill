# SPDX-License-Identifier: GPL-3.0-or-later
# Hand-made car models that replace a style's generated body. A model is a
# glTF file named after the style (sedan.glb, wagon.glb, ...) in one of
# `search_dirs`: imported ones in res://assets/cars ship with the game, and
# user://cars lets players and artists drop models in without rebuilding.
# Cars from mods bring theirs along (ModModels). The names of the objects say
# what they are: "Body" is needed, the rest is optional. docs/CAR_MODELS.md has
# the full contract (scale, axes, names, vertex density, panel colours).
class_name CarModels
extends RefCounted

## Skin: takes the player's paint, rust and dents.
const SKINS := ["body", "cabin", "hood", "trunk"]
## Everything whose name starts like this belongs to that piece.
const PIECES := {"frontbumper": "FrontBumper", "rearbumper": "RearBumper"}
const LAMPS := {"headlamp": Color(1.0, 0.95, 0.85, 0.55), "headlight": Color(1.0, 0.95, 0.85, 0.55),
	"taillamp": Color(0.9, 0.04, 0.03, 0.4), "taillight": Color(0.9, 0.04, 0.03, 0.4)}
## Places rather than things. Empties will do.
const MARKS := ["number", "driver", "mountroof", "mounthood", "mounttrunk", "mountfront", "mountrear", "mountsides"]

static var search_dirs: Array[String] = ["res://assets/cars", "user://cars"]
static var _cache := {}


## The model for a style name (see extract()), or {} when there's none.
static func find(style_name: String) -> Dictionary:
	if _cache.has(style_name):
		return _cache[style_name]
	var model := {}
	for dir in search_dirs:
		for extension in ["glb", "gltf"]:
			var path := "%s/%s.%s" % [dir, style_name, extension]
			var scene := _load_scene(path)
			if scene != null:
				model = extract(scene)
				scene.free()
				if not model.is_empty():
					break
		if not model.is_empty():
			break
	_cache[style_name] = model
	return model


## Forgets loaded models (tests, or after adding files at runtime).
static func clear_cache() -> void:
	_cache.clear()


static func _load_scene(path: String) -> Node:
	if path.begins_with("res://"):
		if not ResourceLoader.exists(path):
			return null
		var packed := load(path) as PackedScene
		return packed.instantiate() if packed != null else null
	if not FileAccess.file_exists(path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		push_warning("CarModels: could not read %s" % path)
		return null
	return document.generate_scene(state)


## What an object is, from its name: "Hood.001" and "hood_2" are both "hood".
static func role(object: String) -> String:
	var name := object.to_lower().replace(" ", "").replace("_", "").replace(".", "").replace("-", "")
	for start: String in PIECES.keys() + LAMPS.keys():
		if name.begins_with(start):
			return start
	return name.rstrip("0123456789")


## Everything a model holds, sorted and in car space:
## {body, cabin, hood, trunk}: {mesh, art} for each that's there, one surface
##   with vertex colours; `art` is the picture on its material, or null
## parts: {"" or a piece's name: [{mesh, material}]}, a surface per material;
##   a null material is the car's own paint
## lamps: ArrayMesh or null
## marks: {name: Transform3D}
## interior: whether it brings its own
## {} if there's no body and there has to be one.
static func extract(scene: Node, needs_body := true) -> Dictionary:
	var skins := {}
	var parts := {}
	var lamps: Dictionary = _pile()
	var marks := {}
	var interior := false
	var everything := scene.find_children("*", "Node3D", true, false)
	if scene is Node3D:
		everything.push_front(scene)
	for node: Node3D in everything:
		var kind := role(node.name)
		var place := _transform_to(scene, node)
		if needs_body and kind in MARKS:
			marks[kind] = place
			continue
		var instance := node as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		interior = interior or kind == "interior"
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var material := instance.get_active_material(surface) as BaseMaterial3D
			if needs_body and kind in SKINS:
				if not skins.has(kind):
					skins[kind] = {"pile": _pile(), "art": null}
				_pour(skins[kind].pile, arrays, place)
				if material != null and material.albedo_texture != null and skins[kind].art == null:
					skins[kind].art = material.albedo_texture
			elif needs_body and LAMPS.has(kind):
				_pour(lamps, arrays, place, LAMPS[kind])
			else:
				var piece: String = PIECES.get(kind, "") if needs_body else ""
				if material != null and material.resource_name.to_lower().begins_with("paint"):
					material = null
				if not parts.has(piece):
					parts[piece] = {}
				if not parts[piece].has(material):
					parts[piece][material] = _pile()
				_pour(parts[piece][material], arrays, place)
	if needs_body and not skins.has("body"):
		push_warning("CarModels: %s has no mesh named Body" % scene.name)
		return {}
	var model := {"parts": {}, "marks": marks, "interior": interior, "lamps": null}
	for kind in skins:
		model[kind] = {"mesh": _heap(skins[kind].pile, true), "art": skins[kind].art}
	if not lamps.vertices.is_empty():
		var plain := PackedVector2Array()
		plain.resize(lamps.vertices.size())
		plain.fill(CarParts.PLAIN_LENS)
		lamps.uvs = plain
		model.lamps = _heap(lamps, false)
	for piece in parts:
		model.parts[piece] = []
		for material: BaseMaterial3D in parts[piece]:
			var pile: Dictionary = parts[piece][material]
			if material != null:
				material.vertex_color_use_as_albedo = pile.colored
			model.parts[piece].append({"mesh": _heap(pile, material == null or material.normal_enabled), "material": material})
	return model


## A copy of a mesh from extract(), moved; mirrored if `to` mirrors.
static func moved(mesh: ArrayMesh, to: Transform3D) -> ArrayMesh:
	var pile := _pile()
	var arrays := mesh.surface_get_arrays(0)
	_pour(pile, arrays, to)
	return _heap(pile, arrays[Mesh.ARRAY_TANGENT] != null)


static func _transform_to(root: Node, node: Node3D) -> Transform3D:
	if node == root:
		return Transform3D.IDENTITY
	var xform := node.transform
	var parent := node.get_parent()
	while parent != null and parent != root:
		if parent is Node3D:
			xform = (parent as Node3D).transform * xform
		parent = parent.get_parent()
	return xform


static func _pile() -> Dictionary:
	return {"vertices": PackedVector3Array(), "normals": PackedVector3Array(), "colors": PackedColorArray(), "uvs": PackedVector2Array(),
		"indices": PackedInt32Array(), "colored": false}


## Adds a surface to a pile, in car space. Without colours of its own it's white
## with alpha 1, which the paint shader takes for paint all over.
static func _pour(pile: Dictionary, arrays: Array, place: Transform3D, color = null) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var count := vertices.size()
	var from: int = pile.vertices.size()
	var indices := PackedInt32Array(range(count)) if arrays[Mesh.ARRAY_INDEX] == null else (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate()
	if place.basis.determinant() < 0.0:
		indices.reverse()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	if normals.size() != count:
		normals = DHCrush.normals(vertices, indices)
	var turned := place.basis.inverse().transposed()
	for i in count:
		normals[i] = (turned * normals[i]).normalized()
	for i in indices.size():
		indices[i] += from
	var colors := PackedColorArray()
	if color == null and arrays[Mesh.ARRAY_COLOR] != null:
		colors = arrays[Mesh.ARRAY_COLOR]
		pile.colored = true
	else:
		colors.resize(count)
		colors.fill(color if color != null else Color.WHITE)
	var uvs := PackedVector2Array()
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		uvs = arrays[Mesh.ARRAY_TEX_UV]
	else:
		# Any will do, as long as they aren't all the same: see _heap().
		uvs.resize(count)
		for i in count:
			uvs[i] = Vector2(vertices[i].z + vertices[i].x * 0.31, vertices[i].y + vertices[i].x * 0.73)
	pile.vertices += place * vertices
	pile.normals += normals
	pile.colors += colors
	pile.uvs += uvs
	pile.indices += indices


## One surface out of a pile. Bumpy surfaces, the paint's among them, need
## tangents.
static func _heap(pile: Dictionary, tangents: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pile.vertices
	arrays[Mesh.ARRAY_NORMAL] = pile.normals
	arrays[Mesh.ARRAY_COLOR] = pile.colors
	arrays[Mesh.ARRAY_TEX_UV] = pile.uvs
	arrays[Mesh.ARRAY_INDEX] = pile.indices
	if tangents:
		var st := SurfaceTool.new()
		st.create_from_arrays(arrays)
		st.generate_tangents()
		return st.commit()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
