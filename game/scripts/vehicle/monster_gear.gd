# SPDX-License-Identifier: GPL-3.0-or-later
# What moves under a monster truck: two solid axles hung from four links each,
# two nitrogen shocks to a wheel, and the shafts that drive them. It only
# follows where the simulation has the wheels (DHVehicle.get_wheel_transform).
# Three things to draw a truck.
class_name MonsterGear
extends Node3D

const AXLE_Z := 1.825
const WHEEL_X := 1.3
## On the axle, in from the wheels.
const LINK_X := 0.5
## No alpha: bare metal (monster_frame.gdshader).
const ALLOY := Color(0.62, 0.63, 0.64, 0.0)
const POLISHED := Color(0.85, 0.85, 0.86, 0.0)

var color := Color.DIM_GRAY
var _car: DHVehicle
var _axles: Array[MeshInstance3D] = []
var _bars: MultiMesh

static var _axle_meshes := {}
static var _unit: CylinderMesh


## Where a shock is bolted to the frame. `side` and `end` are -1 or 1 (left,
## front), `fore` says which of the wheel's two it is.
static func shock_top(side: float, end: float, fore: float) -> Vector3:
	return Vector3(side * 0.60, -0.16, end * AXLE_Z + fore * 0.24)


func _ready() -> void:
	var node := get_parent()
	while node != null and not node is DHVehicle:
		node = node.get_parent()
	_car = node as DHVehicle
	for end in 2:
		var axle := MeshInstance3D.new()
		axle.name = ["FrontAxle", "RearAxle"][end]
		axle.mesh = axle_mesh(color)
		axle.material_override = MonsterLooks.metal()
		axle.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(axle)
		_axles.append(axle)
	_bars = _many("Links", 30)
	_follow()


func _process(_delta: float) -> void:
	_follow()


func _many(title: String, count: int) -> MultiMesh:
	if _unit == null:
		_unit = CylinderMesh.new()
		_unit.top_radius = 1.0
		_unit.bottom_radius = 1.0
		_unit.height = 1.0
		_unit.radial_segments = 12
		_unit.rings = 1
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = true
	many.mesh = _unit
	many.instance_count = count
	var drawn := MultiMeshInstance3D.new()
	drawn.name = title
	drawn.multimesh = many
	drawn.material_override = MonsterLooks.metal()
	drawn.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Wherever the axles go, they stay near the truck.
	drawn.custom_aabb = AABB(Vector3(-1.5, -2.6, -3.0), Vector3(3.0, 3.0, 6.0))
	add_child(drawn)
	return many


## An axle's place from its two wheels: between them, in line with both.
static func axle_place(left: Vector3, right: Vector3) -> Transform3D:
	var across := (right - left).normalized()
	var back := across.cross(Vector3.UP).normalized()
	return Transform3D(Basis(across, back.cross(across), back), (left + right) * 0.5)


func _follow() -> void:
	if _car == null:
		return
	var bar := 0
	for end in 2:
		var way := -1.0 if end == 0 else 1.0
		var axle := axle_place(_car.get_wheel_transform(end * 2).origin, _car.get_wheel_transform(end * 2 + 1).origin)
		_axles[end].transform = axle
		for side: float in [-1.0, 1.0]:
			# Two links a side, splayed: from amidships to below and above the tube.
			_put(_bars, bar, Vector3(side * 0.42, -0.98, way * 0.45), axle * Vector3(side * LINK_X, -0.12, -way * 0.06), 0.036, color)
			_put(_bars, bar + 1, Vector3(side * 0.50, -0.70, way * 0.62), axle * Vector3(side * 0.20, 0.24, -way * 0.04), 0.030, color)
			bar += 2
			for fore: float in [-1.0, 1.0]:
				var top := shock_top(side, way, fore)
				var foot := axle * Vector3(side * 0.68, 0.10, fore * 0.17)
				# Gas above, a polished rod below that slides up into it.
				var along := (foot - top).normalized()
				_put(_bars, bar, top, top + along * 0.56, 0.062, ALLOY)
				_put(_bars, bar + 1, top + along * 0.5, foot, 0.030, POLISHED)
				bar += 2
		# The ram that steers, and the drive shaft.
		_put(_bars, bar, axle * Vector3(-0.66, 0.02, way * 0.24), axle * Vector3(0.66, 0.02, way * 0.24), 0.024, POLISHED)
		_put(_bars, bar + 1, axle * Vector3(-0.26, 0.02, way * 0.24), axle * Vector3(0.26, 0.02, way * 0.24), 0.045, ALLOY)
		_put(_bars, bar + 2, Vector3(0.0, -0.88, 0.1 + way * 0.35), axle * Vector3(0.0, 0.02, -way * 0.26), 0.045, Color(0.30, 0.31, 0.32))
		bar += 3


static func _put(many: MultiMesh, index: int, from: Vector3, to: Vector3, radius: float, tint: Color) -> void:
	var along := to - from
	var length := maxf(along.length(), 0.01)
	var basis := Basis(Quaternion(Vector3.UP, along / length)) if along.y > -length * 0.9999 else Basis(Vector3.RIGHT, PI)
	many.set_instance_transform(index, Transform3D(basis.scaled_local(Vector3(radius, length, radius)), (from + to) * 0.5))
	many.set_instance_color(index, tint)


## Housing, differential and truss, across X; the same at both ends.
static func axle_mesh(tint: Color) -> ArrayMesh:
	if _axle_meshes.has(tint):
		return _axle_meshes[tint]
	var parts := CarParts.new()
	var st := parts.dark
	parts.tube(st, Vector3(-0.78, 0.0, 0.0), Vector3(0.78, 0.0, 0.0), 0.10, tint, 20)
	var ball := SphereMesh.new()
	ball.radius = 0.25
	ball.height = 0.5
	ball.radial_segments = 24
	ball.rings = 12
	var cast := Color(0.34, 0.35, 0.36)
	parts.add_mesh(st, ball, Transform3D(Basis().scaled(Vector3(0.78, 1.0, 1.0)), Vector3.ZERO), cast)
	parts.cylinder_z(st, 0.20, 0.46, Vector3.ZERO, cast * 0.85, 24)
	for side: float in [-1.0, 1.0]:
		# Truss over the tube, flange, and the knuckle's upright.
		parts.pipe(st, [Vector3(side * 0.74, 0.09, 0.0), Vector3(side * 0.42, 0.26, 0.0), Vector3(0.0, 0.30, 0.0)], 0.026, tint, 10)
		parts.tube(st, Vector3(side * 0.42, 0.26, 0.0), Vector3(side * 0.42, 0.06, 0.0), 0.02, tint)
		parts.tube(st, Vector3(side * 0.74, 0.0, 0.0), Vector3(side * 0.86, 0.0, 0.0), 0.20, cast, 24)
		parts.tube(st, Vector3(side * 0.80, -0.25, 0.0), Vector3(side * 0.80, 0.25, 0.0), 0.05, cast, 12)
		parts.box(st, Vector3(0.05, 0.10, 0.42), Vector3(side * 0.68, 0.10, 0.0), tint)
	st.index()
	var mesh := st.commit()
	_axle_meshes[tint] = mesh
	return mesh
