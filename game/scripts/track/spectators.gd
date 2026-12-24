# SPDX-License-Identifier: GPL-3.0-or-later
# The people in the grandstand: three low-poly figures (sitting, sitting in a
# cap, standing) drawn as MultiMeshes and dressed by spectator.gdshader.
# Their hips are at the origin and they face -Z.
class_name Spectators
extends RefCounted

enum Pose { SITTING, SITTING_CAP, STANDING }

const SHADER := preload("res://shaders/spectator.gdshader")
const TOP := Color(0.0, 0.0, 0.0)
const ARM := Color(0.0, 1.0, 0.0)
# Half alpha: bare on people in short sleeves or shorts, or hair only some have.
const FOREARM := Color(0.0, 1.0, 0.0, 0.5)
const TROUSERS := Color(0.25, 0.0, 0.0)
const SHIN := Color(0.25, 0.0, 0.0, 0.5)
const SKIN := Color(0.5, 0.0, 0.0)
const HAND := Color(0.5, 1.0, 0.0)
const HAIR := Color(0.75, 0.0, 0.0)
const LONG_HAIR := Color(0.75, 0.0, 0.0, 0.5)
const CAP := Color(0.75, 0.0, 1.0)
const SHOES := Color(1.0, 0.0, 0.0)
const SHOULDER := Vector3(0.18, 0.47, 0.0)
const LIMB_SIDES := 6

static var _material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## 0-1: how much of the crowd is on its feet with its arms up.
static func set_excitement(amount: float) -> void:
	material().set_shader_parameter("excitement", clampf(amount, 0.0, 1.0))


static func figure(pose: Pose) -> ArrayMesh:
	var parts := CarParts.new()
	var st := parts.paint
	# Seat to collar: [height, depth offset, half width, half depth].
	_loft(parts, [[-0.07, 0.01, 0.14, 0.1], [0.05, 0.0, 0.15, 0.108]], TROUSERS, 8)
	_loft(parts, [[0.03, 0.0, 0.158, 0.118], [0.2, 0.0, 0.145, 0.102], [0.37, 0.0, 0.178, 0.115],
		[0.47, 0.008, 0.17, 0.092], [0.525, 0.01, 0.09, 0.07], [0.55, 0.008, 0.056, 0.055]], TOP, 8)
	_tube(parts, [Vector3(0.0, 0.52, 0.01), Vector3(0.0, 0.61, -0.01)], [0.05, 0.046], [SKIN])
	# Chin to crown.
	_loft(parts, [[0.562, -0.045, 0.026, 0.03], [0.592, -0.028, 0.052, 0.066], [0.65, -0.018, 0.068, 0.086], [0.71, -0.01, 0.075, 0.094], [0.765, -0.004, 0.06, 0.076]], SKIN, 9)
	parts.box(st, Vector3(0.02, 0.034, 0.03), Vector3(0.0, 0.662, -0.108), SKIN, Basis(Vector3.RIGHT, 0.35))
	if pose == Pose.SITTING_CAP:
		_ball(parts, Vector3(0.0, 0.728, 0.002), Vector3(0.09, 0.085, 0.119), CAP)
		parts.box(st, Vector3(0.12, 0.01, 0.09), Vector3(0.0, 0.73, -0.135), CAP, Basis(Vector3.RIGHT, -0.15))
	else:
		_ball(parts, Vector3(0.0, 0.722, 0.018), Vector3(0.087, 0.092, 0.098), HAIR)
		# Down to the shoulders on some; the shader tucks it away on the rest.
		_ball(parts, Vector3(0.0, 0.62, 0.052), Vector3(0.085, 0.13, 0.05), LONG_HAIR)
	for side in [-1.0, 1.0]:
		var shoulder := SHOULDER * Vector3(side, 1.0, 1.0)
		var elbow := shoulder + Vector3(side * 0.045, -0.27, 0.02)
		var wrist := Vector3(side * 0.12, 0.13, -0.235)
		if pose == Pose.STANDING:
			wrist = elbow + Vector3(-side * 0.02, -0.21, -0.12)
		_tube(parts, [shoulder + Vector3(-side * 0.055, 0.045, 0.0), shoulder + Vector3(side * 0.005, 0.0, 0.0), elbow + (shoulder - elbow) * 0.2, elbow + (wrist - elbow) * 0.2, wrist],
			[0.035, 0.06, 0.045, 0.043, 0.028], [ARM, ARM, ARM, FOREARM])
		var reach := (wrist - elbow).normalized()
		parts.box(st, Vector3(0.032, 0.105, 0.07), wrist + reach * 0.05, HAND, Basis(Quaternion(Vector3.UP, reach)))
		var hip := Vector3(side * 0.085, 0.02, 0.0)
		var knee := Vector3(side * 0.12, 0.05, -0.44)
		var ankle := Vector3(side * 0.12, -0.39, -0.41)
		if pose == Pose.STANDING:
			knee = Vector3(side * 0.1, -0.42, -0.02)
			ankle = Vector3(side * 0.11, -0.83, 0.02)
		_tube(parts, [hip, knee + (hip - knee) * 0.17, knee + (ankle - knee) * 0.17, ankle], [0.09, 0.067, 0.062, 0.043], [TROUSERS, TROUSERS, SHIN])
		parts.box(st, Vector3(0.085, 0.07, 0.25), ankle + Vector3(0.0, -0.02, -0.065), SHOES)
	return st.commit()


## Smooth skin over a stack of ovals, each [height, depth offset, half width,
## half depth].
static func _loft(parts: CarParts, rings: Array, color: Color, sides: int) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in rings.size():
		var ring: Array = rings[i]
		var below: Array = rings[maxi(i - 1, 0)]
		var above: Array = rings[mini(i + 1, rings.size() - 1)]
		var taper: float = (below[2] - above[2]) / (above[0] - below[0])
		for k in sides:
			var a := TAU * k / sides
			vertices.append(Vector3(cos(a) * ring[2], ring[0], ring[1] + sin(a) * ring[3]))
			normals.append(Vector3(cos(a) / ring[2], taper / ring[2], sin(a) / ring[3]).normalized())
			if i > 0:
				var next := (k + 1) % sides
				var low := (i - 1) * sides
				indices.append_array([low + k, low + next, low + sides + k, low + next, low + sides + next, low + sides + k])
	_add(parts, vertices, normals, indices, color)


## A bent limb through `path`, with a radius at each point and a colour for
## each stretch. Open at both ends: something always covers them.
static func _tube(parts: CarParts, path: Array, radii: Array, colors: Array) -> void:
	for i in colors.size():
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var indices := PackedInt32Array()
		for end in 2:
			var at: int = i + end
			var along := ((path[mini(at + 1, path.size() - 1)] as Vector3) - (path[maxi(at - 1, 0)] as Vector3)).normalized()
			# Across from side to side, so no stretch is twisted.
			var v := Vector3.RIGHT.cross(along).normalized()
			var u := along.cross(v)
			for k in LIMB_SIDES:
				var out := u * cos(TAU * k / LIMB_SIDES) + v * sin(TAU * k / LIMB_SIDES)
				vertices.append((path[at] as Vector3) + out * radii[at])
				normals.append(out)
		for k in LIMB_SIDES:
			var next := (k + 1) % LIMB_SIDES
			indices.append_array([k, next, LIMB_SIDES + k, next, LIMB_SIDES + next, LIMB_SIDES + k])
		_add(parts, vertices, normals, indices, colors[i])


static func _add(parts: CarParts, vertices: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array, color: Color) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	parts.add_mesh(parts.paint, mesh, Transform3D.IDENTITY, color)


static func _ball(parts: CarParts, at: Vector3, radii: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 7
	mesh.rings = 3
	parts.add_mesh(parts.paint, mesh, Transform3D(Basis.from_scale(radii), at), color)
