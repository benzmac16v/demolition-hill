# SPDX-License-Identifier: GPL-3.0-or-later
# The shapes of the arcade items, for the track and the picture of them in the
# corner. Built from simple solids, one mesh each, the colours in the vertices.
class_name ArcadeModels
extends RefCounted

const Kind := ArcadeItems.Kind
const STEEL := Color(0.62, 0.64, 0.67)
const RUST := Color(0.42, 0.2, 0.1)
const RED := Color(0.72, 0.07, 0.05)
const BLACK := Color(0.03, 0.03, 0.035)
const YELLOW := Color(0.95, 0.68, 0.06)
const WOOD := Color(0.5, 0.32, 0.16)

static var _meshes := {}
static var _materials := {}

var _tools := {}


static func material(look: String) -> StandardMaterial3D:
	if not _materials.has(look):
		var made := StandardMaterial3D.new()
		made.vertex_color_use_as_albedo = true
		made.vertex_color_is_srgb = true
		match look:
			"metal":
				made.metallic = 0.85
				made.roughness = 0.35
			"glow":
				made.emission_enabled = true
				made.emission = Color(1.0, 0.72, 0.2)
				made.emission_energy_multiplier = 1.6
			_:
				made.roughness = 0.75
		_materials[look] = made
	return _materials[look]


func _add(look: String, mesh: PrimitiveMesh, at: Transform3D, color: Color) -> void:
	if not _tools.has(look):
		_tools[look] = SurfaceTool.new()
		_tools[look].begin(Mesh.PRIMITIVE_TRIANGLES)
	var st: SurfaceTool = _tools[look]
	var arrays := mesh.surface_get_arrays(0)
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var turn := at.basis.inverse().transposed()
	st.set_color(color)
	for index in arrays[Mesh.ARRAY_INDEX]:
		st.set_normal((turn * normals[index]).normalized())
		st.add_vertex(at * vertices[index])


func box(look: String, size: Vector3, at: Vector3, color: Color, turn := Vector3.ZERO) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(look, mesh, Transform3D(Basis.from_euler(turn), at), color)


func rod(look: String, from: Vector3, to: Vector3, radius: float, color: Color, end := -1.0) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if end < 0.0 else end
	mesh.height = from.distance_to(to)
	mesh.radial_segments = 14
	mesh.rings = 1
	_add(look, mesh, Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5), color)


func ball(look: String, radius: float, at: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 18
	mesh.rings = 9
	_add(look, mesh, Transform3D(Basis.IDENTITY, at), color)


## A ring round the X axis.
func ring(look: String, inner: float, outer: float, at: Vector3, color: Color) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 20
	mesh.ring_segments = 10
	_add(look, mesh, Transform3D(Basis(Vector3.BACK, PI * 0.5), at), color)


func done() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for look: String in _tools:
		_tools[look].commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(look))
	return mesh


## The mesh for something carried, about a metre across, or "crate".
static func of(what) -> ArrayMesh:
	if not _meshes.has(what):
		var made := ArcadeModels.new()
		if typeof(what) == TYPE_STRING:
			made._crate()
		else:
			made._item(what)
		_meshes[what] = made.done()
	return _meshes[what]


func _crate() -> void:
	const HALF := 0.55
	box("matte", Vector3.ONE * HALF * 1.86, Vector3.ZERO, WOOD * 0.8)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			box("matte", Vector3(0.14, HALF * 2.0, 0.14), Vector3(x, 0.0, z) * (HALF - 0.06), YELLOW)
			box("matte", Vector3(HALF * 2.0, 0.14, 0.14), Vector3(0.0, x, z) * (HALF - 0.06), YELLOW)
			box("matte", Vector3(0.14, 0.14, HALF * 2.0), Vector3(x, z, 0.0) * (HALF - 0.06), YELLOW)
	# A question mark on each side.
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI * 0.5)
		var dots := [Vector2(-0.16, 0.2), Vector2(-0.08, 0.3), Vector2(0.08, 0.3), Vector2(0.16, 0.2), Vector2(0.15, 0.08), Vector2(0.03, 0.0), Vector2(0.0, -0.12)]
		for i in dots.size() - 1:
			var a := turn * Vector3(dots[i].x, dots[i].y, HALF)
			var b := turn * Vector3(dots[i + 1].x, dots[i + 1].y, HALF)
			rod("glow", a, b, 0.045, Color.WHITE)
			ball("glow", 0.045, b, Color.WHITE)
		ball("glow", 0.06, turn * Vector3(0.0, -0.28, HALF), Color.WHITE)


func _item(kind: int) -> void:
	match kind:
		Kind.NITRO:
			rod("metal", Vector3(0, -0.4, 0), Vector3(0, 0.2, 0), 0.2, Color(0.08, 0.25, 0.75))
			ball("metal", 0.2, Vector3(0, 0.2, 0), Color(0.08, 0.25, 0.75))
			rod("metal", Vector3(0, 0.36, 0), Vector3(0, 0.52, 0), 0.06, STEEL)
			rod("metal", Vector3(-0.12, 0.48, 0), Vector3(0.12, 0.48, 0), 0.03, RED)
			rod("matte", Vector3(0, -0.14, 0), Vector3(0, 0.02, 0), 0.205, Color.WHITE)
		Kind.OIL:
			rod("metal", Vector3(0, -0.42, 0), Vector3(0, 0.42, 0), 0.28, Color(0.12, 0.13, 0.14))
			for y: float in [-0.4, -0.13, 0.13, 0.4]:
				rod("metal", Vector3(0, y - 0.025, 0), Vector3(0, y + 0.025, 0), 0.3, YELLOW if absf(y) < 0.2 else RUST)
		Kind.WRENCH:
			_wrench(Vector3.ZERO, 0.0)
		Kind.TOOLBOX:
			box("metal", Vector3(0.85, 0.34, 0.4), Vector3(0, -0.12, 0), RED)
			box("metal", Vector3(0.8, 0.1, 0.36), Vector3(0, 0.09, 0), RED * 0.8)
			rod("metal", Vector3(-0.22, 0.26, 0), Vector3(0.22, 0.26, 0), 0.03, BLACK)
			for x: float in [-0.22, 0.22]:
				rod("metal", Vector3(x, 0.12, 0), Vector3(x, 0.26, 0), 0.025, BLACK)
				box("metal", Vector3(0.08, 0.1, 0.03), Vector3(x * 1.2, 0.05, 0.2), STEEL)
		Kind.BOMB:
			ball("matte", 0.34, Vector3(0, -0.08, 0), RED)
			rod("metal", Vector3(0, 0.2, 0), Vector3(0, 0.32, 0), 0.09, STEEL)
			rod("matte", Vector3(0, 0.3, 0), Vector3(0.1, 0.48, 0), 0.025, Color(0.7, 0.62, 0.45))
			ball("glow", 0.06, Vector3(0.12, 0.5, 0), Color.WHITE)
		Kind.TIRE:
			ring("matte", 0.2, 0.4, Vector3.ZERO, BLACK)
			ring("matte", 0.24, 0.385, Vector3(0.07, 0, 0), BLACK)
			ring("matte", 0.24, 0.385, Vector3(-0.07, 0, 0), BLACK)
			rod("metal", Vector3(-0.05, 0, 0), Vector3(0.05, 0, 0), 0.24, Color(0.75, 0.74, 0.7))
			rod("metal", Vector3(-0.08, 0, 0), Vector3(0.08, 0, 0), 0.08, RUST)
		Kind.HOOK:
			var last := Vector3(0, 0.12, 0)
			for i in range(1, 13):
				var turn := i / 12.0 * PI * 1.35
				var next := Vector3(sin(turn) * 0.24, -0.12 + cos(turn) * 0.24, 0)
				rod("metal", last, next, lerpf(0.075, 0.035, i / 12.0), STEEL)
				ball("metal", lerpf(0.075, 0.035, i / 12.0), next, STEEL)
				last = next
			ring("metal", 0.05, 0.12, Vector3(0, 0.22, 0), STEEL)
			rod("matte", Vector3(0, 0.3, 0), Vector3(0, 0.55, 0), 0.03, YELLOW)
		Kind.MUD:
			rod("metal", Vector3(0, -0.36, 0), Vector3(0, 0.24, 0), 0.24, STEEL, 0.34)
			rod("matte", Vector3(0, 0.2, 0), Vector3(0, 0.28, 0), 0.32, Color(0.2, 0.11, 0.05))
			ball("matte", 0.18, Vector3(0.08, 0.26, 0.04), Color(0.23, 0.13, 0.06))
		Kind.ARMOR:
			box("metal", Vector3(0.75, 0.75, 0.05), Vector3.ZERO, STEEL * 0.8, Vector3(0, 0, 0.08))
			for i in 4:
				box("matte", Vector3(0.1, 0.72, 0.056), Vector3(-0.27 + i * 0.18, 0, 0), YELLOW if i % 2 == 0 else BLACK, Vector3(0, 0, 0.08))
			for x: float in [-0.31, 0.31]:
				for y: float in [-0.31, 0.31]:
					ball("metal", 0.04, Vector3(x, y, 0.03), STEEL)
		Kind.REPAIR:
			rod("matte", Vector3(-0.13, 0, 0), Vector3(0.13, 0, 0), 0.36, Color(0.55, 0.56, 0.58))
			rod("matte", Vector3(-0.135, 0, 0), Vector3(0.135, 0, 0), 0.2, Color(0.62, 0.45, 0.26))
			box("matte", Vector3(0.24, 0.02, 0.35), Vector3(0, -0.35, 0.18), Color(0.6, 0.61, 0.63))


func _wrench(at: Vector3, lean: float) -> void:
	var turn := Basis(Vector3.BACK, lean)
	box("metal", Vector3(0.11, 0.62, 0.05), at, STEEL, Vector3(0, 0, lean))
	for end: float in [-1.0, 1.0]:
		var head := at + turn * Vector3(0, 0.36 * end, 0)
		box("metal", Vector3(0.26, 0.12, 0.07), head, STEEL, Vector3(0, 0, lean))
		for side: float in [-1.0, 1.0]:
			box("metal", Vector3(0.08, 0.16, 0.07), head + turn * Vector3(0.09 * side, 0.11 * end, 0), STEEL, Vector3(0, 0, lean))
