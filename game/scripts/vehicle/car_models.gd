# SPDX-License-Identifier: GPL-3.0-or-later
# Hand-made car models that replace a style's generated body. A model is a
# glTF file named after the style (sedan.glb, wagon.glb, ...) in one of
# `search_dirs`: imported ones in res://assets/cars ship with the game, and
# user://cars lets players and artists drop models in without rebuilding.
# The file needs a mesh node named "Body", optionally "Cabin", and any
# other mesh nodes become non-crushing details. docs/CAR_MODELS.md has the
# full contract (scale, axes, vertex density, panel colours).
class_name CarModels
extends RefCounted

static var search_dirs: Array[String] = ["res://assets/cars", "user://cars"]
static var _cache := {}


## {body: ArrayMesh, cabin: ArrayMesh or null, details: Array[Node3D],
## arches: Vector4} for a style name, or {} when there's no model.
static func find(style_name: String) -> Dictionary:
	if _cache.has(style_name):
		return _cache[style_name]
	var model := {}
	for dir in search_dirs:
		for extension in ["glb", "gltf"]:
			var path := "%s/%s.%s" % [dir, style_name, extension]
			var scene := _load_scene(path)
			if scene != null:
				model = _extract(scene)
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


static func _extract(scene: Node) -> Dictionary:
	var body: ArrayMesh
	var cabin: ArrayMesh
	var details: Array[Node3D] = []
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh == null:
			continue
		var to_car := _transform_to(scene, instance)
		match instance.name.to_lower():
			"body":
				body = _crushable(instance.mesh, to_car)
			"cabin":
				cabin = _crushable(instance.mesh, to_car)
			_:
				var part := instance.duplicate() as MeshInstance3D
				part.transform = to_car
				details.append(part)
	if body == null:
		push_warning("CarModels: %s has no mesh named Body" % scene.name)
		return {}
	# Models carry their own wheel openings, so the shader cuts no arches.
	return {"body": body, "cabin": cabin, "details": details, "arches": Vector4.ZERO}


static func _transform_to(root: Node, node: Node3D) -> Transform3D:
	var xform := node.transform
	var parent := node.get_parent()
	while parent != null and parent != root:
		if parent is Node3D:
			xform = (parent as Node3D).transform * xform
		parent = parent.get_parent()
	return xform


## One surface in car space with vertex colours, as DamageVisuals and the
## paint shader expect: surfaces are merged, and a model without colours
## is painted all over (white, alpha 1).
static func _crushable(mesh: Mesh, to_car: Transform3D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normal_basis := to_car.basis.inverse().transposed()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals = arrays[Mesh.ARRAY_NORMAL]
		var colors = arrays[Mesh.ARRAY_COLOR]
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		var indices = arrays[Mesh.ARRAY_INDEX]
		var order: PackedInt32Array = indices if indices != null else PackedInt32Array(range(vertices.size()))
		for idx in order:
			st.set_color((colors as PackedColorArray)[idx] if colors != null else Color.WHITE)
			if uvs != null:
				st.set_uv((uvs as PackedVector2Array)[idx])
			if normals != null:
				st.set_normal((normal_basis * (normals as PackedVector3Array)[idx]).normalized())
			st.add_vertex(to_car * vertices[idx])
	st.index()
	return st.commit()
