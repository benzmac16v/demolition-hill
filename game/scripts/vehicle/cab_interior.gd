# SPDX-License-Identifier: GPL-3.0-or-later
# The cab behind the open windows: a gutted floor pan, dash, bucket seat,
# battery box, and a belted-in driver who steers and gets thrown about.
# Everything is one mesh; car_interior.gdshader moves the parts, so a car's
# whole interior is a single draw call.
class_name CabInterior
extends MeshInstance3D

const SHADER := preload("res://shaders/car_interior.gdshader")
enum Part { FIXED, WHEEL, ARM, HEAD, BODY }
const COLUMN := Vector3(0.0, 0.42, 0.9075)  # as in the shader
## Steering wheel turns per front wheel turn.
const STEERING_RATIO := 4.0
## Metres the head moves per g.
const SWAY := 0.075
## Middle of the helmet above the hips.
const HELMET := Vector3(0.0, 0.768, 0.05)
const SKINS := [Color(0.5, 0.33, 0.24, 0.04), Color(0.3, 0.18, 0.12, 0.04), Color(0.14, 0.08, 0.055, 0.04)]

static var _material: ShaderMaterial

var layout := {}
var _st := SurfaceTool.new()
var _part := Part.FIXED
var _car: DHVehicle
var _last_velocity := Vector3.ZERO
var _sway := Vector2.ZERO


## Cuts the body open under the windows and fits a cab for this profile.
static func install(details: Node3D, body: MeshInstance3D, p: Dictionary, arch: Vector4, truck: bool, rng: RandomNumberGenerator) -> CabInterior:
	var cab := CabInterior.new()
	cab.name = "Cab"
	cab.layout = plan(p, arch)
	if body != null:
		_open_body(body, cab.layout)
	cab._build(truck, rng)
	details.add_child(cab)
	return cab


## Where everything sits (car local) for a body profile.
static func plan(p: Dictionary, arch: Vector4) -> Dictionary:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var back: float = c.z + c.length * 0.5
	var deck := CarShape._curve(p.top, c.z)
	var front := cowl + 0.1
	var rear := back - 0.22
	var floor_y := CarShape._curve(p.bottom, 0.0) + 0.16
	if p.get("cab_over", false):
		# The driver sits on top of the front wheels, on a floor above them.
		floor_y = maxf(floor_y, arch.z + arch.w + 0.03) if arch.w > 0.0 else 0.11
	elif arch.w > 0.0:
		# Between the wheel wells.
		front = maxf(front, arch.x + arch.w + 0.04)
		rear = minf(rear, arch.y - arch.w - 0.04)
	var roof: float = deck + c.height - 0.06
	var hip := Vector3(-float(c.get("half_width", 0.88)) * 0.43,
		clampf(roof - 0.98, floor_y + 0.13, maxf(0.12, floor_y + 0.13)),
		minf(maxf(cowl + (1.08 if p.get("cab_over", false) else 1.0), front + 0.88), rear - 0.3))
	return {"cowl": cowl, "back": back, "front": front, "rear": rear, "deck": deck, "floor": floor_y,
		"dash": maxf(deck, CarShape._curve(p.top, cowl + 0.14)) + 0.02,
		"half": float(c.get("half_width", 0.88)) - 0.13, "hip": hip, "roof": roof}


## Drops the body's top skin inside the cab, so you look down to the floor.
static func _open_body(body: MeshInstance3D, at: Dictionary) -> void:
	var arrays := (body.mesh as ArrayMesh).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	# Whole quads (two triangles) go, so the edge is straight, the dash and
	# shelf cover it, and _split_lids can still work in quads.
	for t in range(0, indices.size(), 6):
		var quad := indices.slice(t, t + 6)
		var centre := Vector3.ZERO
		var up := 0.0
		var from := INF
		var to := -INF
		for index in quad:
			centre += vertices[index] / quad.size()
			up += normals[index].y / quad.size()
			from = minf(from, vertices[index].z)
			to = maxf(to, vertices[index].z)
		if up > 0.6 and absf(centre.x) < at.half + 0.03 and from < at.rear and to > at.front and centre.z > at.cowl + 0.2:
			continue
		keep.append_array(quad)
	arrays[Mesh.ARRAY_INDEX] = keep
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	body.mesh = mesh


func _ready() -> void:
	var node := get_parent()
	while node != null and not (node is DHVehicle):
		node = node.get_parent()
	_car = node as DHVehicle


func _process(delta: float) -> void:
	if _car == null or not _car.is_inside_tree() or delta <= 0.0:
		return
	var axle := _car.get_wheel_transform(0).basis.x
	set_instance_shader_parameter("steer", atan2(-axle.z, axle.x) * STEERING_RATIO)
	var velocity := _car.linear_velocity
	var pull := _car.global_basis.inverse() * (velocity - _last_velocity) / delta / 9.8
	_last_velocity = velocity
	_sway = _sway.lerp(sway_for(pull), 1.0 - exp(-9.0 * delta))
	set_instance_shader_parameter("sway", _sway)


## Head movement (sideways, fore-aft) for an acceleration in g, car local:
## away from the push, and only as far as the belts allow.
static func sway_for(pull: Vector3) -> Vector2:
	return Vector2(clampf(-pull.x * SWAY, -0.1, 0.1), clampf(-pull.z * SWAY, -0.12, 0.05))


# --- Building ----------------------------------------------------------------------

func _build(truck: bool, rng: RandomNumberGenerator) -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_shell(truck, rng)
	_build_seat()
	_build_driver(truck, rng)
	_st.index()
	mesh = _st.commit()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_instance_shader_parameter("wheel_pivot", _wheel_centre())
	set_instance_shader_parameter("head_pivot", layout.hip + HELMET)


func _wheel_centre() -> Vector3:
	return layout.hip + Vector3(0.0, 0.36, -0.45)


func _build_shell(truck: bool, rng: RandomNumberGenerator) -> void:
	var half: float = layout.half
	var front: float = layout.front
	var rear: float = layout.rear
	var deck: float = layout.deck
	var ground: float = layout.floor
	var length := rear - front
	var mid := (front + rear) * 0.5
	var steel := Color(0.13, 0.125, 0.12, 0.05)
	var bare := Color(0.2, 0.195, 0.185, 0.12)
	var black := Color(0.025, 0.025, 0.026, 0.1)
	# Floor pan with a tunnel down the middle, bulkheads and gutted doors.
	_box(Vector3(half * 2.0, 0.03, length), Vector3(0.0, ground, mid), steel)
	_loft([[Vector3(0.0, ground, front), Vector3(0.15, 0, 0), Vector3(0, 0.19, 0)], [Vector3(0.0, ground, rear), Vector3(0.12, 0, 0), Vector3(0, 0.13, 0)]], bare)
	var wall := deck - ground
	_box(Vector3(half * 2.0, wall, 0.03), Vector3(0.0, ground + wall * 0.5, front), steel)
	_box(Vector3(half * 2.0, wall, 0.03), Vector3(0.0, ground + wall * 0.5, rear), bare)
	for side in [-1.0, 1.0]:
		var x: float = side * half
		_box(Vector3(0.03, wall, length), Vector3(x, ground + wall * 0.5, mid), steel)
		# Bracing where the door card used to be, and a padded sill.
		_box(Vector3(0.03, 0.05, length * 0.9), Vector3(x - side * 0.02, ground + wall * 0.45, mid), bare)
		_box(Vector3(0.03, wall * 0.8, 0.06), Vector3(x - side * 0.02, ground + wall * 0.5, mid - length * 0.2), bare)
		# It stops short of the windscreen pillar, which leans back over it.
		_box(Vector3(0.12, 0.035, length - 0.15), Vector3(x + side * 0.03, deck + 0.012, mid + 0.125), black)
	# What's left of the parcel shelf or load floor.
	var shelf: float = layout.back - 0.16 - rear
	if shelf > 0.05:
		_box(Vector3(half * 2.0 + 0.04, 0.05, shelf), Vector3(0.0, deck + 0.03, rear + shelf * 0.5), Color(0.06, 0.058, 0.055, 0.0))
	# Dash: a padded top, a face with a cluster in front of the driver.
	var hip: Vector3 = layout.hip
	var face: float = hip.z - 0.63
	var dash_front: float = layout.cowl + 0.14
	var depth := maxf(face - dash_front, 0.1)
	_box(Vector3(half * 2.0 - 0.06, 0.07, depth), Vector3(0.0, layout.dash, face - depth * 0.5), Color(0.05, 0.047, 0.043, 0.08))
	_box(Vector3(half * 2.0 - 0.06, 0.2, 0.07), Vector3(0.0, deck - 0.1, face - 0.05), Color(0.085, 0.078, 0.07, 0.06))
	_box(Vector3(0.4, 0.13, 0.09), Vector3(hip.x, deck + 0.02, face), black)
	for k in 3:
		var at := Vector3(hip.x + (k - 1) * 0.12, deck + 0.025, face + 0.047)
		_disc(at, 0.045, Color(0.55, 0.54, 0.5, 0.3))
		_disc(at + Vector3(0, 0, 0.002), 0.036, black)
		_box(Vector3(0.004, 0.03, 0.002), at + Vector3(0.006, 0.01, 0.004), Color(0.8, 0.15, 0.05, 0.2))
	# Gear lever on the tunnel.
	_limb([hip + Vector3(0.36, ground - hip.y + 0.15, -0.3), hip + Vector3(0.33, 0.12, -0.24)], [0.011, 0.009], bare)
	_ball(hip + Vector3(0.33, 0.14, -0.24), Vector3.ONE * 0.027, Color(0.05, 0.05, 0.05, 0.7))
	if truck:
		return
	# Derby kit on the passenger side: battery strapped to the floor, an
	# extinguisher against the tunnel, a fuel can behind.
	var beside := Vector3(half * 0.55, ground, hip.z)
	_box(Vector3(0.27, 0.19, 0.18), beside + Vector3(0.0, 0.11, -0.25), black)
	_box(Vector3(0.29, 0.02, 0.04), beside + Vector3(0.0, 0.21, -0.25), Color(0.55, 0.32, 0.03, 0.1))
	for x in [-0.08, 0.08]:
		_ball(beside + Vector3(x, 0.215, -0.29), Vector3(0.018, 0.02, 0.018), Color(0.35, 0.34, 0.3, 0.5))
	_limb([beside + Vector3(-0.2, 0.09, 0.0), beside + Vector3(-0.2, 0.09, 0.36)], [0.06, 0.06], Color(0.5, 0.03, 0.02, 0.6))
	_limb([beside + Vector3(-0.2, 0.09, -0.05), beside + Vector3(-0.2, 0.09, 0.0)], [0.02, 0.03], black)
	var can_z := minf(rear - 0.14, hip.z + 0.55)
	_box(Vector3(0.3, 0.3, 0.17), Vector3(beside.x, ground + 0.17, can_z), Color(0.42, 0.04, 0.03, 0.25) if rng.randf() < 0.6 else Color(0.5, 0.42, 0.06, 0.25))


func _build_seat() -> void:
	var hip: Vector3 = layout.hip
	var pad := Color(0.045, 0.045, 0.048, 0.06)
	var shell := Color(0.09, 0.09, 0.095, 0.25)
	_loft([[hip + Vector3(0, -0.12, 0.16), Vector3(0.21, 0, 0), Vector3(0, 0.05, 0)], [hip + Vector3(0, -0.09, -0.3), Vector3(0.21, 0, 0), Vector3(0, 0.05, 0)]], pad, 4.0)
	# A bucket back, waisted, with wings beside the ribs and the helmet.
	_loft([
		[hip + Vector3(0, -0.12, 0.17), Vector3(0.22, 0, 0), Vector3(0, 0, 0.05)],
		[hip + Vector3(0, 0.2, 0.21), Vector3(0.21, 0, 0), Vector3(0, 0, 0.045)],
		[hip + Vector3(0, 0.5, 0.25), Vector3(0.25, 0, 0), Vector3(0, 0, 0.04)],
		[hip + Vector3(0, 0.6, 0.265), Vector3(0.15, 0, 0), Vector3(0, 0, 0.04)],
		[hip + Vector3(0, 0.88, 0.28), Vector3(0.13, 0, 0), Vector3(0, 0, 0.035)]], shell, 4.0)
	for side in [-1.0, 1.0]:
		_loft([
			[hip + Vector3(side * 0.215, -0.1, 0.06), Vector3(0.022, 0, 0), Vector3(0, 0, 0.15)],
			[hip + Vector3(side * 0.215, 0.2, 0.13), Vector3(0.022, 0, 0), Vector3(0, 0, 0.1)],
			[hip + Vector3(side * 0.25, 0.42, 0.2), Vector3(0.022, 0, 0), Vector3(0, 0, 0.05)]], pad, 4.0)


func _build_driver(truck: bool, rng: RandomNumberGenerator) -> void:
	var hip: Vector3 = layout.hip
	var ground: float = layout.floor - hip.y
	var suits := [Color(0.07, 0.1, 0.24, 0.04), Color(0.32, 0.035, 0.03, 0.04), Color(0.09, 0.09, 0.1, 0.04), Color(0.3, 0.25, 0.16, 0.04), Color(0.45, 0.15, 0.02, 0.04), Color(0.38, 0.38, 0.37, 0.04)]
	var suit: Color = suits[rng.randi_range(0, suits.size() - 1)]
	var stripe: Color = [Color(0.6, 0.6, 0.58, 0.04), Color(0.02, 0.02, 0.02, 0.04), Color(0.55, 0.4, 0.04, 0.04)][rng.randi_range(0, 2)]
	if truck:
		suit = Color(0.3, 0.07, 0.05, 0.04)
	var trousers := Color(0.06, 0.08, 0.14, 0.04) if truck else suit
	var gloves := Color(0.03, 0.03, 0.03, 0.04)
	_part = Part.BODY
	# Trunk of the body, pelvis to collar: [height, depth offset, half width, half depth].
	var trunk := [[-0.05, 0.02, 0.15, 0.11], [0.04, 0.02, 0.175, 0.13], [0.16, 0.04, 0.16, 0.12], [0.3, 0.06, 0.168, 0.12],
		[0.42, 0.075, 0.198, 0.128], [0.5, 0.085, 0.202, 0.114], [0.55, 0.09, 0.15, 0.092], [0.585, 0.09, 0.085, 0.072], [0.61, 0.09, 0.066, 0.066]]
	var rings := []
	for t in trunk:
		rings.append([hip + Vector3(0.0, t[0], t[1]), Vector3(t[2], 0, 0), Vector3(0, 0, t[3])])
	_loft(rings, suit, 2.4, 18)
	# Six-point belts.
	if not truck:
		var belt := Color(0.45, 0.03, 0.03, 0.04) if stripe.r > 0.3 else Color(0.03, 0.06, 0.3, 0.04)
		for side in [-1.0, 1.0]:
			var strap := []
			for q in [Vector3(0.085, 0.57, 0.17), Vector3(0.088, 0.592, 0.08), Vector3(0.088, 0.53, -0.02), Vector3(0.078, 0.4, -0.05), Vector3(0.06, 0.25, -0.062), Vector3(0.025, 0.1, -0.098)]:
				strap.append([hip + Vector3(side * q.x, q.y, q.z), Vector3(0.024, 0, 0), Vector3(0, 0.004, 0.009)])
			_loft(strap, belt, 4.0, 8)
			_loft([[hip + Vector3(side * 0.2, 0.0, 0.06), Vector3(0, 0.024, 0), Vector3(0.008, 0, 0.003)], [hip + Vector3(side * 0.12, 0.07, -0.085), Vector3(0, 0.024, 0), Vector3(0.005, 0, 0.01)],
				[hip + Vector3(0.0, 0.09, -0.108), Vector3(0, 0.024, 0), Vector3(0.0, 0, 0.01)]], belt, 4.0, 8)
		_box(Vector3(0.055, 0.055, 0.02), hip + Vector3(0.0, 0.095, -0.115), Color(0.5, 0.5, 0.5, 0.8))
	_part = Part.FIXED
	# Legs down to the pedals.
	for side in [-1.0, 1.0]:
		var ankle := Vector3(side * 0.11, ground + 0.1, -0.74)
		var knee := Vector3(side * 0.15, maxf(0.14, ground + 0.44), -0.42)
		_limb([hip + Vector3(side * 0.09, 0.0, 0.02), hip + Vector3(side * 0.12, knee.y * 0.6, -0.2), hip + knee, hip + knee.lerp(ankle, 0.45) + Vector3(0, 0, 0.02), hip + ankle],
			[0.09, 0.08, 0.06, 0.058, 0.042], trousers)
		_ball(hip + ankle + Vector3(0, -0.04, -0.06), Vector3(0.042, 0.04, 0.12), Color(0.03, 0.028, 0.026, 0.2))
	# Arms: elbows out and down, gloves on the rim.
	var wheel := _wheel_centre()
	_part = Part.ARM
	for side in [-1.0, 1.0]:
		var shoulder := hip + Vector3(side * 0.18, 0.5, 0.08)
		var hand := wheel + Vector3(side * 0.172, 0.02, 0.02)
		_ball(shoulder + Vector3(-side * 0.01, -0.005, 0.0), Vector3(0.075, 0.072, 0.075), suit)
		var elbow := shoulder.lerp(hand, 0.5) + Vector3(side * 0.075, -0.13, 0.03)
		_limb([shoulder, shoulder.lerp(elbow, 0.5) + Vector3(side * 0.01, 0.01, 0), elbow, elbow.lerp(hand, 0.55), hand + Vector3(0, -0.012, 0.045)],
			[0.066, 0.056, 0.048, 0.044, 0.034], suit, 12, true)
		if not truck:
			# A band round the sleeve, moving with it.
			var band := []
			var sleeve := elbow - shoulder
			for f in [0.5, 0.72]:
				var u := sleeve.cross(Vector3.UP).normalized()
				band.append([shoulder + sleeve * f + Vector3(side * 0.008, 0.006, 0), u * 0.0595, sleeve.normalized().cross(u) * 0.0595])
			_loft(band, stripe, 2.0, 12, true, [0.14, 0.2])
		_ball(hand, Vector3(0.034, 0.045, 0.045), gloves, 1.0)
		_ball(hand + Vector3(-side * 0.02, 0.03, 0.01), Vector3(0.013, 0.028, 0.013), gloves, 1.0)
	_part = Part.WHEEL
	var across := Vector3.RIGHT
	var up := COLUMN.cross(across).normalized()
	var rim := []
	for i in 25:
		var a := TAU * i / 24.0
		var out := across * cos(a) + up * sin(a)
		rim.append([wheel + out * 0.17, out * 0.014, COLUMN * 0.014])
	_loft(rim, Color(0.025, 0.025, 0.027, 0.2), 2.0, 7, false)
	for a in [0.1, PI - 0.1, -PI * 0.5]:
		var out: Vector3 = across * cos(a) + up * sin(a)
		_limb([wheel - COLUMN * 0.03, wheel + out * 0.165], [0.014, 0.011], Color(0.3, 0.3, 0.3, 0.5), 6)
	_ball(wheel - COLUMN * 0.025, Vector3(0.04, 0.04, 0.025), Color(0.5, 0.04, 0.03, 0.4))
	_part = Part.FIXED
	_limb([wheel - COLUMN * 0.03, wheel - COLUMN * 0.4], [0.02, 0.024], Color(0.06, 0.06, 0.06, 0.2), 8)
	_part = Part.HEAD
	if truck:
		_build_bare_head(hip, rng)
	else:
		_build_helmet(hip, rng, stripe)
	_part = Part.FIXED


func _build_helmet(hip: Vector3, rng: RandomNumberGenerator, stripe: Color) -> void:
	var shells := [Color(0.6, 0.6, 0.58, 0.04), Color(0.03, 0.03, 0.035, 0.04), Color(0.5, 0.035, 0.025, 0.04), Color(0.04, 0.1, 0.36, 0.04), Color(0.6, 0.36, 0.02, 0.04), Color(0.07, 0.25, 0.1, 0.04)]
	var shell: Color = shells[rng.randi_range(0, shells.size() - 1)]
	var centre := hip + HELMET
	# A padded neck roll, so the helmet sits on the shoulders.
	_loft([[hip + Vector3(0, 0.578, 0.08), Vector3(0.09, 0, 0), Vector3(0, 0, 0.085)], [hip + Vector3(0, 0.6, 0.075), Vector3(0.112, 0, 0), Vector3(0, 0, 0.108)],
		[hip + Vector3(0, 0.625, 0.07), Vector3(0.108, 0, 0), Vector3(0, 0, 0.104)], [hip + Vector3(0, 0.642, 0.068), Vector3(0.08, 0, 0), Vector3(0, 0, 0.076)]], Color(0.05, 0.05, 0.055, 0.04), 2.0, 14)
	_limb([hip + Vector3(0, 0.58, 0.09), centre + Vector3(0, -0.1, 0.01)], [0.062, 0.058], Color(0.04, 0.04, 0.04, 0.04))
	var striped := rng.randf() < 0.6
	# Half of them race with the visor up, and you can see who it is.
	var open := rng.randf() < 0.5
	var skin: Color = SKINS[rng.randi_range(0, SKINS.size() - 1)]
	var in_port := func(d: Vector3) -> bool: return d.z < -0.42 and d.y > -0.08 and d.y < 0.36
	if open:
		for side in [-1.0, 1.0]:
			_ball(centre + Vector3(side * 0.033, 0.018, -0.128), Vector3(0.014, 0.009, 0.01), Color(0.55, 0.54, 0.5, 0.5))
			_ball(centre + Vector3(side * 0.033, 0.018, -0.136), Vector3(0.0065, 0.0065, 0.005), Color(0.02, 0.015, 0.01, 0.8))
			_box(Vector3(0.036, 0.007, 0.012), centre + Vector3(side * 0.034, 0.037, -0.13), Color(0.04, 0.025, 0.015, 0.04))
		_ball(centre + Vector3(0, -0.004, -0.134), Vector3(0.012, 0.02, 0.016), skin)
		# The visor, pushed up over the brow.
		_loft([[centre + Vector3(0, 0.068, -0.13), Vector3(0.1, 0, 0), Vector3(0, 0.004, 0.035)], [centre + Vector3(0, 0.115, -0.1), Vector3(0.088, 0, 0), Vector3(0, 0.006, 0.035)]], Color(0.012, 0.013, 0.018, 1.0), 2.4, 12)
	# Full face: longer at the chin, with the eye port cut out by colour.
	_grid_ball(centre, func(d: Vector3) -> Vector3:
		var chin := smoothstep(0.1, 0.9, -d.z) * smoothstep(0.1, -0.7, d.y)
		var sunk := 0.86 if open and in_port.call(d) else 1.0
		return Vector3(d.x * 0.126, d.y * (0.147 if d.y > 0.0 else 0.135), d.z * (0.158 + 0.022 * chin) * sunk),
		func(d: Vector3) -> Color:
			if in_port.call(d):
				if open:
					return Color(skin, 0.1)
				return Color(0.012, 0.013, 0.018, 1.0)
			if d.z < -0.34 and d.y > -0.16 and d.y < 0.44:
				return Color(0.02, 0.02, 0.02, 0.2)
			if d.z < -0.86 and d.y < -0.3 and d.y > -0.42:
				return Color(0.02, 0.02, 0.02, 0.0)  # chin vent
			if d.y < -0.86:
				return Color(0.02, 0.02, 0.02, 0.0)
			if striped and absf(d.x) < 0.2 and d.y > 0.2:
				return Color(stripe, 0.75)
			return Color(shell, 0.75))


## The truck driver: no helmet, just a feed cap, shades and a beard.
func _build_bare_head(hip: Vector3, rng: RandomNumberGenerator) -> void:
	var skin: Color = [Color(0.5, 0.33, 0.24, 0.04), Color(0.3, 0.18, 0.12, 0.04), Color(0.14, 0.08, 0.055, 0.04)][rng.randi_range(0, 2)]
	var hair := Color(0.07, 0.05, 0.035, 0.04)
	var centre := hip + Vector3(0.0, 0.77, 0.055)
	_limb([hip + Vector3(0, 0.57, 0.09), centre + Vector3(0, -0.07, 0.015)], [0.056, 0.054], skin)
	_grid_ball(centre, func(d: Vector3) -> Vector3:
		var jaw := 1.0 - 0.18 * smoothstep(-0.2, -1.0, d.y)
		return Vector3(d.x * 0.077 * jaw, d.y * 0.117, d.z * 0.098 * jaw),
		func(d: Vector3) -> Color:
			if d.z < -0.55 and absf(d.y - 0.1) < 0.13:
				return Color(0.01, 0.01, 0.012, 0.95)
			if d.z > 0.15 and d.y > -0.5 or (d.y < -0.42 and d.z < 0.5):
				return hair
			return Color(skin, 0.15))
	_ball(centre + Vector3(0, 0.0, -0.1), Vector3(0.014, 0.02, 0.018), skin)
	for side in [-1.0, 1.0]:
		_ball(centre + Vector3(side * 0.078, 0.0, 0.01), Vector3(0.01, 0.03, 0.02), skin)
	var cap := Color(0.05, 0.16, 0.07, 0.04)
	_grid_ball(centre + Vector3(0, 0.045, 0.005), func(d: Vector3) -> Vector3: return Vector3(d.x * 0.086, maxf(d.y, 0.0) * 0.092, d.z * 0.106),
		func(d: Vector3) -> Color: return Color(0.5, 0.5, 0.47, 0.04) if d.z < -0.5 and d.y > 0.1 else cap)
	_loft([[centre + Vector3(0, 0.05, -0.07), Vector3(0.075, 0, 0), Vector3(0, 0.006, 0)], [centre + Vector3(0, 0.043, -0.14), Vector3(0.068, 0, 0), Vector3(0, 0.005, 0)],
		[centre + Vector3(0, 0.034, -0.175), Vector3(0.04, 0, 0), Vector3(0, 0.004, 0)]], cap, 3.0)


# --- Shapes ------------------------------------------------------------------------

## The hips are belted in; the chest gives a little and the head the most.
func _sway_at(v: Vector3) -> float:
	var up: float = v.y - layout.hip.y
	match _part:
		Part.BODY, Part.ARM:
			return 0.45 * smoothstep(0.05, 0.55, up)
		Part.HEAD:
			return lerpf(0.45, 1.0, smoothstep(0.55, 0.8, up))
	return 0.0


func _vertex(at: Vector3, normal: Vector3, color: Color, along := 0.0) -> void:
	# Hands stay on the wheel, whatever the shoulders do.
	var sway := _sway_at(at) * (1.0 - along)
	_st.set_color(color)
	_st.set_normal(normal)
	_st.set_uv(Vector2(float(_part), along))
	_st.set_uv2(Vector2(sway, 0.0))
	_st.add_vertex(at)


func _triangle(points: Array, normals: Array, color: Color, along: Array) -> void:
	var order := [0, 1, 2]
	# Clockwise from outside.
	if (points[1] - points[0]).cross(points[2] - points[0]).dot(normals[0] + normals[1] + normals[2]) > 0.0:
		order = [0, 2, 1]
	for i in order:
		_vertex(points[i], normals[i], color, along[i])


## Skin over a row of rounded sections, each [centre, half axis u, half axis
## v]. `square` 2 is an ellipse, higher is boxier.
func _loft(rings: Array, color: Color, square := 2.0, segments := 14, caps := true, alongs := []) -> void:
	var points := []
	var normals := []
	for ring in rings:
		var row: Array[Vector3] = []
		var row_normals: Array[Vector3] = []
		var u: Vector3 = ring[1]
		var v: Vector3 = ring[2]
		for k in segments:
			var a := TAU * k / segments
			var c := signf(cos(a)) * pow(absf(cos(a)), 2.0 / square)
			var s := signf(sin(a)) * pow(absf(sin(a)), 2.0 / square)
			row.append(ring[0] + u * c + v * s)
			var n := u / u.length_squared() * signf(c) * pow(absf(c), square - 1.0) + v / v.length_squared() * signf(s) * pow(absf(s), square - 1.0)
			row_normals.append(n.normalized())
		points.append(row)
		normals.append(row_normals)
	for i in rings.size() - 1:
		var w0: float = alongs[i] if not alongs.is_empty() else 0.0
		var w1: float = alongs[i + 1] if not alongs.is_empty() else 0.0
		for k in segments:
			var m := (k + 1) % segments
			_triangle([points[i][k], points[i + 1][k], points[i][m]], [normals[i][k], normals[i + 1][k], normals[i][m]], color, [w0, w1, w0])
			_triangle([points[i + 1][k], points[i + 1][m], points[i][m]], [normals[i + 1][k], normals[i + 1][m], normals[i][m]], color, [w1, w1, w0])
	if not caps:
		return
	for end in [0, rings.size() - 1]:
		var inward: Vector3 = rings[1][0] - rings[0][0] if end == 0 else rings[end - 1][0] - rings[end][0]
		var out := -inward.normalized()
		var w: float = alongs[end] if not alongs.is_empty() else 0.0
		for k in segments:
			_triangle([rings[end][0], points[end][k], points[end][(k + 1) % segments]], [out, out, out], color, [w, w, w])


## A round limb through `path` with a radius at each point.
func _limb(path: Array, radii: Array, color: Color, segments := 12, arm := false) -> void:
	var rings := []
	var alongs := []
	for i in path.size():
		var along: Vector3 = ((path[mini(i + 1, path.size() - 1)] as Vector3) - (path[maxi(i - 1, 0)] as Vector3)).normalized()
		var u := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
		rings.append([path[i], u * radii[i], along.cross(u) * radii[i]])
		alongs.append(float(i) / (path.size() - 1) if arm else 0.0)
	_loft(rings, color, 2.0, segments, true, alongs)


func _ball(centre: Vector3, radii: Vector3, color: Color, along := 0.0) -> void:
	_grid_ball(centre, func(d: Vector3) -> Vector3: return d * radii, func(_d: Vector3) -> Color: return color, 10, 7, along)


## A ball reshaped by `shape` (unit direction to offset), one colour per
## facet from `paint`, so markings have crisp edges.
func _grid_ball(centre: Vector3, shape: Callable, paint: Callable, columns := 32, rows := 22, along := 0.0) -> void:
	var direction := func(row: int, column: int) -> Vector3:
		var polar := PI * row / rows
		var around := TAU * column / columns
		return Vector3(sin(polar) * cos(around), cos(polar), sin(polar) * sin(around))
	for row in rows:
		for column in columns:
			var d := [direction.call(row, column), direction.call(row + 1, column), direction.call(row, column + 1), direction.call(row + 1, column + 1)]
			var color: Color = paint.call(((d[0] + d[1] + d[2] + d[3]) as Vector3).normalized())
			var at := []
			for i in 4:
				at.append(centre + shape.call(d[i]))
			if row > 0:
				_triangle([at[0], at[1], at[2]], [d[0], d[1], d[2]], color, [along, along, along])
			if row < rows - 1:
				_triangle([at[1], at[3], at[2]], [d[1], d[3], d[2]], color, [along, along, along])


func _box(size: Vector3, centre: Vector3, color: Color) -> void:
	for axis in 3:
		for side in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = size[(axis + 1) % 3] * 0.5
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = size[(axis + 2) % 3] * 0.5
			var at := centre + n * size[axis] * 0.5
			_triangle([at - u - v, at + u - v, at - u + v], [n, n, n], color, [0.0, 0.0, 0.0])
			_triangle([at + u - v, at + u + v, at - u + v], [n, n, n], color, [0.0, 0.0, 0.0])


## A dial facing the driver.
func _disc(centre: Vector3, radius: float, color: Color) -> void:
	for k in 16:
		var a := TAU * k / 16.0
		var b := TAU * (k + 1) / 16.0
		_triangle([centre, centre + Vector3(cos(a), sin(a), 0) * radius, centre + Vector3(cos(b), sin(b), 0) * radius], [Vector3.BACK, Vector3.BACK, Vector3.BACK], color, [0.0, 0.0, 0.0])
