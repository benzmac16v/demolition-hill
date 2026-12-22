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
const TROUSERS := Color(0.25, 0.0, 0.0)
const SKIN := Color(0.5, 0.0, 0.0)
const HAND := Color(0.5, 1.0, 0.0)
const HAIR := Color(0.75, 0.0, 0.0)
const CAP := Color(0.75, 0.0, 1.0)
const SHOES := Color(1.0, 0.0, 0.0)
const SHOULDER := Vector3(0.18, 0.47, 0.0)
const LIMB_SIDES := 5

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
	var chest := CylinderMesh.new()
	chest.top_radius = 0.17
	chest.bottom_radius = 0.145
	chest.height = 0.5
	chest.radial_segments = 8
	chest.rings = 1
	parts.add_mesh(st, chest, Transform3D(Basis.from_scale(Vector3(1.1, 1.0, 0.68)), Vector3(0.0, 0.25, 0.0)), TOP)
	_limb(parts, Vector3(0.0, 0.48, 0.0), Vector3(0.0, 0.6, -0.015), 0.055, 0.05, SKIN)
	_ball(parts, Vector3(0.0, 0.67, -0.02), Vector3(0.085, 0.115, 0.1), SKIN)
	if pose == Pose.SITTING_CAP:
		_ball(parts, Vector3(0.0, 0.72, -0.005), Vector3(0.096, 0.08, 0.108), CAP)
		parts.box(st, Vector3(0.13, 0.012, 0.1), Vector3(0.0, 0.715, -0.14), CAP)
	else:
		_ball(parts, Vector3(0.0, 0.7, 0.012), Vector3(0.096, 0.105, 0.105), HAIR)
	for side in [-1.0, 1.0]:
		var shoulder := SHOULDER * Vector3(side, 1.0, 1.0)
		var elbow := shoulder + Vector3(side * 0.05, -0.26, 0.02)
		var wrist := Vector3(side * 0.13, 0.14, -0.23)
		if pose == Pose.STANDING:
			wrist = elbow + Vector3(-side * 0.02, -0.2, -0.13)
		_ball(parts, shoulder, Vector3(0.062, 0.062, 0.062), TOP)
		_limb(parts, shoulder, elbow, 0.055, 0.045, ARM)
		_limb(parts, elbow, wrist, 0.045, 0.034, ARM)
		_limb(parts, wrist, wrist + (wrist - elbow).normalized() * 0.1, 0.038, 0.03, HAND)
		var hip := Vector3(side * 0.09, 0.03, 0.0)
		var knee := Vector3(side * 0.12, 0.05, -0.43)
		var ankle := Vector3(side * 0.12, -0.39, -0.4)
		if pose == Pose.STANDING:
			knee = Vector3(side * 0.1, -0.42, -0.02)
			ankle = Vector3(side * 0.11, -0.83, 0.02)
		_limb(parts, hip, knee, 0.085, 0.06, TROUSERS)
		_limb(parts, knee, ankle, 0.06, 0.045, TROUSERS)
		parts.box(st, Vector3(0.08, 0.07, 0.24), ankle + Vector3(0.0, -0.02, -0.06), SHOES)
	return st.commit()


static func _limb(parts: CarParts, from: Vector3, to: Vector3, start: float, end: float, color: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = start
	mesh.top_radius = end
	mesh.height = from.distance_to(to)
	mesh.radial_segments = LIMB_SIDES
	mesh.rings = 0
	mesh.cap_bottom = false
	parts.add_mesh(parts.paint, mesh, Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5), color)


static func _ball(parts: CarParts, at: Vector3, radii: Vector3, color: Color) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 7
	mesh.rings = 3
	parts.add_mesh(parts.paint, mesh, Transform3D(Basis.from_scale(radii), at), color)
