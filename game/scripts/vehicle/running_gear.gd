# SPDX-License-Identifier: GPL-3.0-or-later
# What a torn-off fender or a lost hood exposes: frame rails, the engine the car
# would have with its radiator hose and fan, control arms on coil springs, the
# steering linkage, brakes, and a solid rear axle on leaf springs. The suspension
# follows the wheels (running_gear.gdshader). Hidden, and free, until the car is
# hurt. A photoreal car has a modelled engine instead (EngineBay).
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
const CASTING := Color(0.42, 0.41, 0.4, 0.5)
const HOT := Color(0.26, 0.17, 0.12, 0.4)

static var _material: ShaderMaterial

var _st := SurfaceTool.new()
var _axle := 0
var _turns := false
## Vertex position to how far it follows the (left, right) wheel, 0..1.
var _follow := Callable()
## Where the shapes being added go.
var _at := Transform3D.IDENTITY
var _car: DHVehicle
var _rest_y := 0.0
var _engine := {}  # of EngineBay.KINDS
## The engine, and what hangs on the firewall, is a model of its own.
var _modelled := false
var _front_driven := false
## "coil" or "leaf" for a car with a live axle in front too (CarSpecs.SPECS).
var _solid := ""


static func install(details: Node3D, p: Dictionary, arch: Vector4, wheel_x: float, rng: RandomNumberGenerator) -> RunningGear:
	var gear := RunningGear.new()
	gear.name = "RunningGear"
	var car := details.get_parent() as Car
	gear._front_driven = car != null and float(CarSpecs.of(car.body_style).front_drive) >= 1.0
	gear._solid = CarSpecs.of(car.body_style).get("solid", "") if car != null else ""
	gear._modelled = car != null and PhotorealCar.wanted(car.body_style)
	gear._engine = EngineBay.KINDS[EngineBay.kind_of(car) if car != null else "small_block"]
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
	if _solid != "":
		_build_front_axle(arch, wheel_x, cowl, springs)
	else:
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
	var paint: Color = [Color(0.4, 0.1, 0.02, 0.15), Color(0.03, 0.09, 0.24, 0.15), Color(0.12, 0.12, 0.12, 0.2)][rng.randi_range(0, 2)]
	var covers: Color = [Color(0.6, 0.6, 0.6, 1.0), Color(0.35, 0.03, 0.02, 0.3), paint][rng.randi_range(0, 2)]
	if _modelled:
		return
	if _engine.get("late", false):
		paint = Color(0.2, 0.18, 0.16, 0.2)
		covers = CASTING
	var front: float = -float(p.length) * 0.5 + 0.24
	var mid := (front + cowl - 0.06) * 0.5 + 0.08
	var base := arch.z + 0.02
	var top := CarShape._curve(p.top, mid) - 0.08
	var bores: int = _engine.cylinders / (2 if _engine.vee else 1)
	var length := clampf(bores * 0.11 + 0.1, 0.35, maxf((cowl - front) * (0.42 if _engine.vee else 0.55), 0.4))
	if _engine.across:
		# Ahead of the axle, its pulleys to the right and its gearbox to the left.
		mid = minf(mid, arch.x - 0.3)
		length = minf(length, 0.46)
	var on := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0.08, 0.0, mid)) if _engine.across else Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, mid))
	_at = on
	if _engine.vee:
		_build_vee(base, top, length, bores, paint, covers)
	else:
		_build_inline(base, top, length, bores, paint, covers)
	_build_pulleys(base, base + (top - base) * 0.55, length)
	if _engine.across:
		_box(Vector3(0.28, 0.24, 0.26), Vector3(0.05, base + 0.1, length * 0.5 + 0.13), CASTING)
		_at = Transform3D.IDENTITY
		for side in [-1.0, 1.0]:
			_cylinder(Vector3(side * 0.15, base + 0.02, arch.x), Vector3(side * 0.6, arch.z, arch.x), 0.014, STEEL)
	else:
		_cylinder(Vector3(0.0, base + 0.09, length * 0.5), Vector3(0.0, base + 0.05, cowl + 0.05 - mid), 0.14, Color(0.28, 0.28, 0.28, 0.4), 12)
		_at = Transform3D.IDENTITY
	# A radiator hose, and the battery's empty tray.
	var bank := base + (top - base) * 0.58
	var nose := mid - (0.16 if _engine.across else length * 0.5)
	_pipe([Vector3(0.05, bank + 0.09, nose + 0.05), Vector3(0.12, bank + 0.12, nose - 0.08), Vector3(0.16, bank + 0.08, front + 0.12)], 0.026, BLACK)
	_box(Vector3(0.24, 0.02, 0.2), Vector3(-0.5, top - 0.2, front + 0.2), FRAME)


## Shapes from here to _build_pulleys are round the engine's middle, its front
## towards -Z: `_at` puts them in the car.
func _build_vee(base: float, top: float, length: float, bores: int, paint: Color, covers: Color) -> void:
	var bank := base + (top - base) * 0.58
	var step := length * 0.96 / bores
	_box(Vector3(0.3, bank - base, length), Vector3(0.0, (base + bank) * 0.5, 0.0), paint)
	_box(Vector3(0.22, 0.12, length * 0.8), Vector3(0.0, base - 0.05, 0.0), BLACK)  # sump
	for side in [-1.0, 1.0]:
		var lean := Basis(Vector3.BACK, -side * 0.75)
		_box(Vector3(0.17, 0.2, length * 0.98), Vector3(side * 0.16, bank - 0.01, 0.0), paint, lean)
		_box(Vector3(0.13, 0.07, length * 0.94), Vector3(side * 0.16, bank - 0.01, 0.0) + lean * Vector3(0.0, 0.13, 0.0), covers, lean)
		# Headers, or an iron manifold, down into a pipe.
		var collector := Vector3(side * 0.3, base - 0.06, length * 0.5)
		for k in bores:
			var port := Vector3(side * 0.26, bank - 0.05, (k - (bores - 1) * 0.5) * step)
			var bend := port + Vector3(side * 0.08, -0.05, 0.01)
			if _engine.get("headers", false):
				_pipe([port, bend, Vector3(side * 0.34, base + 0.06, port.z + 0.05), collector], 0.021, HOT)
			else:
				_cylinder(port, bend, 0.021, HOT)
		if not _engine.get("headers", false):
			_pipe([Vector3(side * 0.34, bank - 0.1, -length * 0.45), Vector3(side * 0.34, bank - 0.1, length * 0.45), collector], 0.028, HOT)
		_pipe([collector, collector + Vector3(0.0, -0.02, 0.5 if not _engine.across else 0.1)], 0.035, Color(0.2, 0.14, 0.1, 0.3))
	_box(Vector3(0.2, 0.08, length * 0.7), Vector3(0.0, bank + 0.06, 0.0), Color(0.32, 0.32, 0.32, 0.5))
	if _engine.injected:
		_box(Vector3(0.15, 0.07, length * 0.75), Vector3(0.0, bank + 0.15, 0.0), CASTING)
		_cylinder(Vector3(0.0, bank + 0.15, -length * 0.38), Vector3(0.0, bank + 0.15, -length * 0.38 - 0.09), 0.036, BLACK, 12)
		return
	_build_cleaner(Vector3(0.0, bank + 0.08, 0.0), top, 0.16, covers)


func _build_inline(base: float, top: float, length: float, bores: int, paint: Color, covers: Color) -> void:
	var deck := base + (top - base) * 0.72
	var step := length * 0.94 / bores
	_box(Vector3(0.2, deck - base, length), Vector3(0.0, (base + deck) * 0.5, 0.0), paint)
	_box(Vector3(0.18, 0.12, length * 0.9), Vector3(0.0, base - 0.05, 0.0), BLACK)
	_box(Vector3(0.14, top - deck - 0.03, length * 0.96), Vector3(0.0, (top + deck - 0.03) * 0.5, 0.0), covers)
	var out := 0.19
	for k in bores:
		var z := (k - (bores - 1) * 0.5) * step
		_cylinder(Vector3(-0.1, deck - 0.05, z), Vector3(-out, deck - 0.1, z), 0.021, HOT)
		_cylinder(Vector3(0.1, deck - 0.03, z), Vector3(out, deck - 0.01, z), 0.02, CASTING)
	_pipe([Vector3(-out, deck - 0.1, -length * 0.44), Vector3(-out, deck - 0.1, length * 0.3), Vector3(-out, base - 0.02, length * 0.4)], 0.028, HOT)
	_cylinder(Vector3(out, deck - 0.01, -length * 0.42), Vector3(out, deck - 0.01, length * 0.42), 0.032, CASTING, 10)
	if not _engine.injected:
		_build_cleaner(Vector3(out, deck, 0.0), top, 0.13, BLACK)


## Carburettor and a round air cleaner.
func _build_cleaner(foot: Vector3, top: float, radius: float, lid: Color) -> void:
	var at := Vector3(foot.x, top, foot.z)
	_cylinder(foot, at - Vector3(0.0, 0.05, 0.0), 0.055, Color(0.35, 0.3, 0.2, 0.5))
	_cylinder(at - Vector3(0.0, 0.06, 0.0), at, radius, BLACK, 18)
	_cylinder(at, at + Vector3(0.0, 0.012, 0.0), radius + 0.005, lid, 18)


## Pulleys and belt, and a fan unless the radiator has one of its own.
func _build_pulleys(base: float, bank: float, length: float) -> void:
	var nose := -length * 0.5
	for at in [Vector3(0.0, base + 0.05, 0.09), Vector3(0.0, bank - 0.03, 0.07), Vector3(0.2, bank + 0.02, 0.045)]:
		_cylinder(Vector3(at.x, at.y, nose - 0.06), Vector3(at.x, at.y, nose - 0.02), at.z, STEEL, 14)
	_pipe([Vector3(-0.08, base + 0.05, nose - 0.04), Vector3(-0.06, bank, nose - 0.04), Vector3(0.2, bank + 0.065, nose - 0.04), Vector3(0.24, bank, nose - 0.04), Vector3(0.09, base + 0.04, nose - 0.04)], 0.009, BLACK)
	if _engine.across:
		return
	for k in 5:
		var spin := Basis(Vector3.BACK, TAU * k / 5.0) * Basis(Vector3.UP, 0.45)
		_box(Vector3(0.07, 0.17, 0.006), Vector3(0.0, bank - 0.03, nose - 0.09) + spin * Vector3(0.0, 0.1, 0.0), STEEL, spin)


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
		if not _modelled:
			_box(Vector3(0.03, (high - low) * 0.5, 0.22), Vector3(side * (half - 0.2), high - (high - low) * 0.25, z - 0.1), FRAME)
	if _modelled:
		return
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


## An axle right across, with its differential off to the right so the shaft to
## it clears the engine, on coils and two radius arms.
func _build_front_axle(arch: Vector4, wheel_x: float, cowl: float, spring: Color) -> void:
	var y := arch.z
	var z := arch.x
	var joint := wheel_x - 0.17
	_axle = 2
	var across := func(v: Vector3) -> Vector2:
		var right := clampf(v.x / wheel_x * 0.5 + 0.5, 0.0, 1.0)
		return Vector2(1.0 - right, right)
	_follow = across
	for k in 4:
		_cylinder(Vector3(lerpf(-joint, joint, k / 4.0), y, z), Vector3(lerpf(-joint, joint, (k + 1) / 4.0), y, z), 0.04, ARM)
	_ball(Vector3(0.24, y, z), 0.13, ARM)
	for side: float in [-1.0, 1.0]:
		_ball(Vector3(side * joint, y, z), 0.075, STEEL)
		_follow = func(v: Vector3) -> Vector2: return _one_side(side, clampf(1.0 - (v.z - z) / 0.75, 0.0, 1.0))
		_cylinder(Vector3(side * 0.42, y - 0.03, z), Vector3(side * 0.37, y + 0.02, z + 0.75), 0.026, ARM)
		_coil(side, Vector3(side * 0.43, y + 0.05, z), Vector3(side * 0.4, y + 0.38, z), spring)
		_axle = 1
		_follow = func(_v: Vector3) -> Vector2: return _one_side(side, 1.0)
		_turns = true
		_brake(side, joint, wheel_x, y, z)
		_turns = false
		_axle = 2
	# The rod that keeps it under the car, and the shaft that turns it.
	_follow = func(v: Vector3) -> Vector2: return Vector2(0.0, clampf(v.x / 0.5 + 0.5, 0.0, 1.0))
	_cylinder(Vector3(-0.38, y + 0.12, z - 0.12), Vector3(0.46, y + 0.06, z - 0.12), 0.016, ARM)
	_follow = func(v: Vector3) -> Vector2: return Vector2.ONE * 0.5 * clampf((cowl + 0.2 - v.z) / (cowl + 0.2 - z), 0.0, 1.0)
	_cylinder(Vector3(0.24, y, z + 0.1), Vector3(0.2, y + 0.05, cowl + 0.2), 0.028, STEEL)
	_still()


## A coil on the axle, with a damper beside it.
func _coil(side: float, foot: Vector3, head: Vector3, spring: Color) -> void:
	_follow = func(v: Vector3) -> Vector2: return _one_side(side, 0.85 * clampf((head.y - v.y) / (head.y - foot.y), 0.0, 1.0))
	_spring(foot, head, 0.062, 6.0, spring)
	var beside := Vector3(side * 0.1, -0.02, 0.1)
	_cylinder(foot + beside, (foot + beside).lerp(head + beside, 0.55), 0.027, Color(0.5, 0.48, 0.44, 0.5))
	_cylinder(foot + beside, head + beside, 0.012, STEEL)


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
	for side in ([-1.0, 1.0] if _solid == "coil" else []):
		# Coils, and an arm from the frame to push the car along by.
		_coil(side, Vector3(side * 0.45, y + 0.05, z), Vector3(side * 0.42, y + 0.36, z), paint)
		_follow = func(v: Vector3) -> Vector2: return _one_side(side, clampf(1.0 - (z - v.z) / 0.8, 0.0, 1.0))
		_cylinder(Vector3(side * 0.44, y - 0.04, z), Vector3(side * 0.37, y + 0.02, z - 0.8), 0.026, ARM)
	for side in ([-1.0, 1.0] if _solid != "coil" else []):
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
	if _front_driven:
		_still()
		return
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
	at = _at * at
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
