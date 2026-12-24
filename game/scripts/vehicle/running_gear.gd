# SPDX-License-Identifier: GPL-3.0-or-later
# What a torn-off fender or a lost hood exposes: frame rails, a V8 with its
# radiator hose and fan, control arms on coil springs, the steering linkage,
# brakes, and a solid rear axle on leaf springs. The suspension follows the
# wheels (running_gear.gdshader). Hidden, and free, until the car is hurt.
class_name RunningGear
extends MeshInstance3D

const SHADER := preload("res://shaders/running_gear.gdshader")
## Shown once the nose, tail or any wheel corner is below this health, well
## before the hood pops or a panel goes.
const SHOW_BELOW := 90.0
const FRAME := Color(0.1, 0.075, 0.06, 0.1)
const ARM := Color(0.15, 0.13, 0.12, 0.3)
const STEEL := Color(0.4, 0.38, 0.36, 0.8)
const BLACK := Color(0.03, 0.03, 0.032, 0.15)

static var _material: ShaderMaterial

var _st := SurfaceTool.new()
var _axle := 0
var _turns := false
## Vertex position to how far it follows the (left, right) wheel, 0..1.
var _follow := Callable()
var _car: DHVehicle
var _rest_y := 0.0


static func install(details: Node3D, p: Dictionary, arch: Vector4, wheel_x: float, rng: RandomNumberGenerator) -> RunningGear:
	var gear := RunningGear.new()
	gear.name = "RunningGear"
	gear._build(p, arch, wheel_x, rng)
	details.add_child(gear)
	return gear


func _ready() -> void:
	var node := get_parent()
	while node != null and not (node is DHVehicle):
		node = node.get_parent()
	_car = node as DHVehicle
	visible = false


func _process(_delta: float) -> void:
	if _car == null:
		return
	if not visible:
		visible = exposed(_car)
		if not visible:
			return
	var travel := Vector4.ZERO
	for i in 4:
		travel[i] = clampf(_car.get_wheel_transform(i).origin.y - _rest_y, -0.2, 0.2)
	set_instance_shader_parameter("travel", travel)
	var across := _car.get_wheel_transform(0).basis.x
	set_instance_shader_parameter("steer", atan2(-across.z, across.x))


## Whether anything could show this car's insides.
static func exposed(car: DHVehicle) -> bool:
	for zone in [Car.Zone.FRONT, Car.Zone.REAR, Car.Zone.LEFT, Car.Zone.RIGHT, Car.Zone.WHEEL_FL, Car.Zone.WHEEL_FR, Car.Zone.WHEEL_RL, Car.Zone.WHEEL_RR]:
		if car.get_zone_health(zone) < SHOW_BELOW:
			return true
	return false


# --- Building ----------------------------------------------------------------------

func _build(p: Dictionary, arch: Vector4, wheel_x: float, rng: RandomNumberGenerator) -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_rest_y = arch.z
	var half: float = p.length * 0.5
	var cowl: float = p.cabin.z - p.cabin.length * 0.5
	for side in [-1.0, 1.0]:
		_box(Vector3(0.07, 0.11, half * 2.0 - 0.6), Vector3(side * 0.37, arch.z - 0.03, 0.0), FRAME)
	for z in [-half + 0.34, arch.x, half - 0.34]:
		_box(Vector3(0.74, 0.08, 0.1), Vector3(0.0, arch.z - 0.06, z), FRAME)
	_build_engine(p, arch, cowl, rng)
	_build_firewall(p, arch, cowl)
	var springs: Color = [Color(0.4, 0.05, 0.03, 0.3), Color(0.35, 0.28, 0.04, 0.3), Color(0.08, 0.08, 0.085, 0.4)][rng.randi_range(0, 2)]
	for side in [-1.0, 1.0]:
		_build_front_corner(side, arch, wheel_x, springs)
	_build_steering(arch, wheel_x, cowl)
	_build_rear(arch, wheel_x, cowl, springs)
	_st.index()
	mesh = _st.commit()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		_material.set_shader_parameter("rust_albedo", load("res://assets/textures/rust009/albedo.jpg"))
		_material.set_shader_parameter("rust_orh", load("res://assets/textures/rust009/orh.jpg"))
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_instance_shader_parameter("hub", Vector2(wheel_x, arch.x))


func _build_engine(p: Dictionary, arch: Vector4, cowl: float, rng: RandomNumberGenerator) -> void:
	var front: float = -float(p.length) * 0.5 + 0.24
	var mid := (front + cowl - 0.06) * 0.5 + 0.08
	var length := clampf((cowl - front) * 0.42, 0.4, 0.62)
	var top := CarShape._curve(p.top, mid) - 0.08
	var base := arch.z + 0.02
	var paint: Color = [Color(0.4, 0.1, 0.02, 0.15), Color(0.03, 0.09, 0.24, 0.15), Color(0.12, 0.12, 0.12, 0.2)][rng.randi_range(0, 2)]
	var covers: Color = [Color(0.6, 0.6, 0.6, 1.0), Color(0.35, 0.03, 0.02, 0.3), paint][rng.randi_range(0, 2)]
	var bank := base + (top - base) * 0.58
	_box(Vector3(0.3, bank - base, length), Vector3(0.0, (base + bank) * 0.5, mid), paint)
	_box(Vector3(0.22, 0.12, length * 0.8), Vector3(0.0, base - 0.05, mid), BLACK)  # sump
	for side in [-1.0, 1.0]:
		var lean := Basis(Vector3.BACK, -side * 0.75)
		_box(Vector3(0.17, 0.2, length * 0.98), Vector3(side * 0.16, bank - 0.01, mid), paint, lean)
		_box(Vector3(0.13, 0.07, length * 0.94), Vector3(side * 0.16, bank - 0.01, mid) + lean * Vector3(0.0, 0.13, 0.0), covers, lean)
		# Headers: four pipes a side, down into a collector.
		var collector := Vector3(side * 0.3, base - 0.06, mid + length * 0.5)
		for k in 4:
			var port := Vector3(side * 0.26, bank - 0.05, mid + (k - 1.5) * length * 0.24)
			var bend := port + Vector3(side * 0.1, -0.05, 0.01)
			_pipe([port, bend, Vector3(side * 0.34, base + 0.06, port.z + 0.05), collector], 0.021, Color(0.26, 0.17, 0.12, 0.4))
		_pipe([collector, collector + Vector3(0.0, -0.02, 0.5)], 0.035, Color(0.2, 0.14, 0.1, 0.3))
	# Intake, carburettor and a round air cleaner.
	_box(Vector3(0.2, 0.08, length * 0.7), Vector3(0.0, bank + 0.06, mid), Color(0.32, 0.32, 0.32, 0.5))
	_cylinder(Vector3(0.0, bank + 0.08, mid), Vector3(0.0, top - 0.05, mid), 0.055, Color(0.35, 0.3, 0.2, 0.5))
	_cylinder(Vector3(0.0, top - 0.06, mid), Vector3(0.0, top, mid), 0.16, BLACK, 18)
	_cylinder(Vector3(0.0, top, mid), Vector3(0.0, top + 0.012, mid), 0.165, covers, 18)
	# Pulleys, belt and fan.
	var nose := mid - length * 0.5
	for at in [Vector3(0.0, base + 0.05, 0.09), Vector3(0.0, bank - 0.03, 0.07), Vector3(0.2, bank + 0.02, 0.045)]:
		_cylinder(Vector3(at.x, at.y, nose - 0.06), Vector3(at.x, at.y, nose - 0.02), at.z, STEEL, 14)
	_pipe([Vector3(-0.08, base + 0.05, nose - 0.04), Vector3(-0.06, bank, nose - 0.04), Vector3(0.2, bank + 0.065, nose - 0.04), Vector3(0.24, bank, nose - 0.04), Vector3(0.09, base + 0.04, nose - 0.04)], 0.009, BLACK)
	for k in 5:
		var spin := Basis(Vector3.BACK, TAU * k / 5.0) * Basis(Vector3.UP, 0.45)
		_box(Vector3(0.07, 0.17, 0.006), Vector3(0.0, bank - 0.03, nose - 0.09) + spin * Vector3(0.0, 0.1, 0.0), STEEL, spin)
	_pipe([Vector3(0.05, bank + 0.09, nose + 0.05), Vector3(0.12, bank + 0.12, nose - 0.08), Vector3(0.16, bank + 0.08, front + 0.12)], 0.026, BLACK)
	# Gearbox back through the firewall, and the battery's empty tray.
	_cylinder(Vector3(0.0, base + 0.09, mid + length * 0.5), Vector3(0.0, base + 0.05, cowl + 0.05), 0.14, Color(0.28, 0.28, 0.28, 0.4), 12)
	_box(Vector3(0.24, 0.02, 0.2), Vector3(-0.5, top - 0.2, front + 0.2), FRAME)


## The wall between engine and driver: pressed ribs, a seam along the cowl,
## heater box, brake booster and wiring, with the inner wings' stubs.
func _build_firewall(p: Dictionary, arch: Vector4, cowl: float) -> void:
	var z := cowl - 0.06
	var half: float = p.half_width - 0.1
	var low := CarShape._curve(p.bottom, z) + 0.08
	var high := CarShape._curve(p.top, z) - 0.05
	var mid := (low + high) * 0.5
	var steel := Color(0.17, 0.16, 0.15, 0.25)
	_box(Vector3(half * 2.0, high - low, 0.025), Vector3(0.0, mid, z), steel)
	_box(Vector3(half * 2.0, 0.035, 0.06), Vector3(0.0, high - 0.02, z - 0.03), steel)
	_box(Vector3(half * 2.0, 0.02, 0.035), Vector3(0.0, mid - 0.05, z - 0.02), steel)
	for x in [-0.72, -0.56, 0.36, 0.52, 0.68]:
		_box(Vector3(0.05, (high - low) * 0.42, 0.022), Vector3(x, low + (high - low) * 0.25, z - 0.018), steel)
	for side in [-1.0, 1.0]:
		# Door hinge pillar and the kick panel ahead of it.
		_box(Vector3(0.05, high - low, 0.16), Vector3(side * (half - 0.01), mid, z + 0.06), steel)
		_box(Vector3(0.03, (high - low) * 0.5, 0.22), Vector3(side * (half - 0.2), high - (high - low) * 0.25, z - 0.1), FRAME)
	# Brake booster and master cylinder, on the driver's side.
	var booster := Vector3(-0.44, high - 0.17, z)
	_cylinder(booster, booster + Vector3(0, 0, -0.1), 0.115, BLACK, 18)
	_cylinder(booster + Vector3(0, 0, -0.1), booster + Vector3(0, 0, -0.13), 0.08, BLACK, 18)
	_box(Vector3(0.05, 0.06, 0.13), booster + Vector3(0, 0.01, -0.19), STEEL)
	_box(Vector3(0.06, 0.035, 0.12), booster + Vector3(0, 0.055, -0.19), BLACK)
	_pipe([booster + Vector3(0.02, -0.01, -0.2), booster + Vector3(0.1, -0.12, -0.12), Vector3(-0.36, arch.z, z - 0.05)], 0.006, STEEL)
	# Heater box with its two hoses, and a loom clipped along the top.
	_box(Vector3(0.3, 0.17, 0.1), Vector3(0.42, high - 0.15, z - 0.06), BLACK)
	for x in [0.34, 0.42]:
		_pipe([Vector3(x, high - 0.17, z - 0.1), Vector3(x - 0.05, high - 0.13, z - 0.2), Vector3(0.18, high - 0.16, z - 0.32)], 0.014, BLACK)
	_pipe([Vector3(-0.7, high - 0.06, z - 0.03), Vector3(-0.3, high - 0.075, z - 0.035), Vector3(0.1, high - 0.055, z - 0.035), Vector3(0.7, high - 0.07, z - 0.03)], 0.011, BLACK)
	_pipe([Vector3(0.1, high - 0.055, z - 0.035), Vector3(0.12, high - 0.1, z - 0.2), Vector3(0.05, high - 0.12, z - 0.4)], 0.009, Color(0.35, 0.03, 0.02, 0.1))
	# A rubber boot where the steering column goes through.
	_cylinder(Vector3(-0.375, 0.09, z - 0.03), Vector3(-0.375, 0.09, z), 0.04, BLACK, 10)


func _build_front_corner(side: float, arch: Vector4, wheel_x: float, spring: Color) -> void:
	var y := arch.z
	var z := arch.x
	var inner := 0.38
	var joint := wheel_x - 0.17
	_axle = 1
	_follow = func(v: Vector3) -> Vector2: return _one_side(side, clampf((absf(v.x) - inner) / (joint - inner), 0.0, 1.0))
	for dz in [-0.17, 0.17]:
		_cylinder(Vector3(side * inner, y - 0.09, z + dz), Vector3(side * joint, y - 0.13, z), 0.023, ARM)
		_cylinder(Vector3(side * inner, y + 0.12, z + dz * 0.6), Vector3(side * joint, y + 0.13, z), 0.017, ARM)
	_box(Vector3(0.16, 0.02, 0.13), Vector3(side * (joint - 0.1), y - 0.115, z), ARM)
	# Coil over shock, from the lower arm up to a tower on the frame.
	var foot := Vector3(side * (joint - 0.1), y - 0.1, z)
	var head := Vector3(side * 0.43, y + 0.36, z)
	var share := clampf((joint - 0.1 - inner) / (joint - inner), 0.0, 1.0)
	_follow = func(v: Vector3) -> Vector2: return _one_side(side, share * clampf((head.y - v.y) / (head.y - foot.y), 0.0, 1.0))
	_spring(foot, head, 0.058, 6.0, spring)
	_cylinder(foot, foot.lerp(head, 0.55), 0.027, Color(0.5, 0.48, 0.44, 0.5))
	_cylinder(foot, head, 0.012, STEEL)
	# Upright, hub and brake turn with the wheel.
	_follow = func(_v: Vector3) -> Vector2: return _one_side(side, 1.0)
	_turns = true
	_box(Vector3(0.05, 0.29, 0.07), Vector3(side * joint, y, z), ARM)
	_brake(side, joint, wheel_x, y, z)
	_turns = false
	_still()
	_box(Vector3(0.05, 0.42, 0.16), Vector3(side * 0.39, y + 0.2, z), FRAME)
	_box(Vector3(0.12, 0.03, 0.17), Vector3(side * 0.43, y + 0.38, z), FRAME)


func _brake(side: float, joint: float, wheel_x: float, y: float, z: float) -> void:
	var inboard := wheel_x - 0.145
	_cylinder(Vector3(side * joint, y, z), Vector3(side * wheel_x, y, z), 0.045, STEEL, 12)
	_cylinder(Vector3(side * (inboard - 0.02), y, z), Vector3(side * inboard, y, z), 0.155, Color(0.3, 0.2, 0.15, 0.7), 20)
	_box(Vector3(0.07, 0.13, 0.08), Vector3(side * (inboard - 0.012), y + 0.05, z + 0.12), Color(0.2, 0.19, 0.18, 0.3))


func _build_steering(arch: Vector4, wheel_x: float, cowl: float) -> void:
	var y := arch.z - 0.02
	var z := arch.x + 0.2
	var joint := wheel_x - 0.18
	_cylinder(Vector3(-0.36, y, z), Vector3(0.36, y, z), 0.018, STEEL)
	_box(Vector3(0.1, 0.16, 0.14), Vector3(-0.34, y + 0.1, z), Color(0.18, 0.17, 0.16, 0.4))
	_cylinder(Vector3(-0.34, y + 0.16, z), Vector3(-0.38, 0.16, cowl + 0.2), 0.013, STEEL)  # column
	_axle = 1
	for side in [-1.0, 1.0]:
		_follow = func(v: Vector3) -> Vector2: return _one_side(side, clampf((absf(v.x) - 0.34) / (joint - 0.34), 0.0, 1.0))
		_cylinder(Vector3(side * 0.34, y, z), Vector3(side * joint, y, z - 0.06), 0.013, STEEL)
		_ball(Vector3(side * 0.34, y, z), 0.026, BLACK)
		_ball(Vector3(side * joint, y, z - 0.06), 0.026, BLACK)
	_follow = Callable()
	_still()


func _build_rear(arch: Vector4, wheel_x: float, cowl: float, paint: Color) -> void:
	var y := arch.z
	var z := arch.y
	var spring_x := 0.5
	# The solid axle tilts between its two wheels.
	_axle = 2
	_follow = func(v: Vector3) -> Vector2:
		var right := clampf(v.x / wheel_x * 0.5 + 0.5, 0.0, 1.0)
		return Vector2(1.0 - right, right)
	for k in 4:
		var from := lerpf(-wheel_x + 0.1, wheel_x - 0.1, k / 4.0)
		_cylinder(Vector3(from, y, z), Vector3(lerpf(-wheel_x + 0.1, wheel_x - 0.1, (k + 1) / 4.0), y, z), 0.042, ARM)
	_ball(Vector3(0.0, y, z), 0.145, ARM)
	for side in [-1.0, 1.0]:
		_brake(side, wheel_x - 0.2, wheel_x, y, z)
		_box(Vector3(0.09, 0.05, 0.14), Vector3(side * spring_x, y - 0.06, z), FRAME)
	for side in [-1.0, 1.0]:
		# Leaf springs: pinned at both ends, moving with the axle in the middle.
		_follow = func(v: Vector3) -> Vector2: return _one_side(side, 0.85 * (1.0 - pow(clampf(absf(v.z - z) / 0.62, 0.0, 1.0), 2.0)))
		for leaf in 3:
			var reach := 0.62 - leaf * 0.17
			for k in 6:
				var a := lerpf(-reach, reach, k / 6.0)
				var b := lerpf(-reach, reach, (k + 1) / 6.0)
				var from := Vector3(side * spring_x, y - 0.09 - leaf * 0.013 + a * a * 0.42, z + a)
				var to := Vector3(side * spring_x, y - 0.09 - leaf * 0.013 + b * b * 0.42, z + b)
				_box(Vector3(0.06, 0.01, from.distance_to(to) + 0.004), (from + to) * 0.5, ARM, Basis(Vector3.RIGHT, -atan2(to.y - from.y, to.z - from.z)))
		var foot := Vector3(side * 0.6, y - 0.04, z + 0.07)
		var head := Vector3(side * 0.44, y + 0.38, z + 0.16)
		_follow = func(v: Vector3) -> Vector2: return _one_side(side, 0.85 * clampf((head.y - v.y) / (head.y - foot.y), 0.0, 1.0))
		_cylinder(foot, foot.lerp(head, 0.55), 0.028, paint)
		_cylinder(foot, head, 0.012, STEEL)
	# Driveshaft, from the gearbox to the axle.
	_follow = func(v: Vector3) -> Vector2: return Vector2.ONE * 0.5 * clampf((v.z - cowl) / (z - cowl), 0.0, 1.0)
	_cylinder(Vector3(0.0, y + 0.06, cowl + 0.05), Vector3(0.0, y, z - 0.1), 0.035, STEEL)
	_still()


# --- Shapes ------------------------------------------------------------------------

func _still() -> void:
	_axle = 0
	_follow = Callable()


static func _one_side(side: float, amount: float) -> Vector2:
	return Vector2(amount, 0.0) if side < 0.0 else Vector2(0.0, amount)


func _add(shape: PrimitiveMesh, at: Transform3D, color: Color) -> void:
	var arrays := shape.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array):
		var v := at * vertices[i]
		_st.set_color(color)
		_st.set_normal((at.basis * normals[i]).normalized())
		_st.set_uv(Vector2(_axle, 1.0 if _turns else 0.0))
		_st.set_uv2(_follow.call(v) if _follow.is_valid() else Vector2.ZERO)
		_st.add_vertex(v)


func _box(size: Vector3, centre: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var shape := BoxMesh.new()
	shape.size = size
	_add(shape, Transform3D(basis, centre), color)


func _cylinder(from: Vector3, to: Vector3, radius: float, color: Color, segments := 8) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = from.distance_to(to)
	shape.radial_segments = segments
	shape.rings = 0
	var along := (to - from).normalized()
	var basis := Basis(Vector3.RIGHT, PI) if along.y < -0.9999 else Basis(Quaternion(Vector3.UP, along))
	_add(shape, Transform3D(basis, (from + to) * 0.5), color)


func _pipe(points: Array, radius: float, color: Color) -> void:
	for i in points.size() - 1:
		_cylinder(points[i], points[i + 1], radius, color, 7)
		if i > 0:
			_ball(points[i], radius, color)


func _ball(centre: Vector3, radius: float, color: Color) -> void:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 8
	shape.rings = 4
	_add(shape, Transform3D(Basis.IDENTITY, centre), color)


func _spring(foot: Vector3, head: Vector3, radius: float, turns: float, color: Color) -> void:
	var along := (head - foot).normalized()
	var u := along.cross(Vector3.BACK).normalized()
	var v := along.cross(u)
	var steps := int(turns * 9.0)
	var last := foot + u * radius
	for i in range(1, steps + 1):
		var f := float(i) / steps
		var a := TAU * turns * f
		var next := foot.lerp(head, f) + (u * cos(a) + v * sin(a)) * radius
		_cylinder(last, next, 0.0095, color, 5)
		last = next
