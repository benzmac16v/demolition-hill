# SPDX-License-Identifier: GPL-3.0-or-later
# The cab behind the open windows: a gutted shell in the car's own colour, the
# dash, wheel and seat of its decade, derby gear (fuel cell, battery box,
# switches, belts), and a belted-in driver who steers and gets thrown about.
# Everything is one mesh; car_interior.gdshader moves the parts, so a car's
# whole interior is a single draw call.
class_name CabInterior
extends MeshInstance3D

const SHADER := preload("res://shaders/car_interior.gdshader")
enum Part { FIXED, WHEEL, ARM, HEAD, BODY }
## What a surface is made of (UV2.y; see car_interior.gdshader).
enum Stuff { PLAIN, PAINTED, VINYL, CLOTH, PLASTIC, PAN, WOOD }
## Trim colours by decade.
const TRIMS := {
	1970: [Color(0.24, 0.15, 0.08), Color(0.05, 0.048, 0.045), Color(0.15, 0.03, 0.032), Color(0.07, 0.095, 0.055), Color(0.055, 0.085, 0.15)],
	1980: [Color(0.16, 0.04, 0.05), Color(0.15, 0.15, 0.155), Color(0.06, 0.08, 0.14), Color(0.25, 0.18, 0.115)],
	1990: [Color(0.15, 0.15, 0.16), Color(0.28, 0.235, 0.175), Color(0.065, 0.065, 0.07)],
	2000: [Color(0.05, 0.05, 0.053), Color(0.27, 0.225, 0.165), Color(0.12, 0.12, 0.125)],
}
const COLUMN := Vector3(0.0, 0.42, 0.9075)  # as in the shader
## Steering wheel turns per front wheel turn.
const STEERING_RATIO := 4.0
## Metres the head moves per g.
const SWAY := 0.075
## Middle of the helmet above the hips.
const HELMET := Vector3(0.0, 0.768, 0.05)
## Inside this many metres of the driver nothing gives, by the outer one all
## of it does: the seat and belts hold while the dash and doors come in.
const CELL := Vector2(0.26, 0.6)
const SKINS := [Color(0.5, 0.33, 0.24, 0.04), Color(0.3, 0.18, 0.12, 0.04), Color(0.14, 0.08, 0.055, 0.04)]

static var _material: ShaderMaterial

var layout := {}
var _st := SurfaceTool.new()
var _part := Part.FIXED
var _stuff := Stuff.PLAIN
var _trim := Color.BLACK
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


## Only a driver, belted into a racing seat with a wheel to hold, for a model
## that has room for nothing else. `hip` is where the driver sits.
static func seat_driver(details: Node3D, hip: Vector3, p: Dictionary, rng: RandomNumberGenerator) -> CabInterior:
	var cab := CabInterior.new()
	cab.name = "Cab"
	cab.layout = {"era": p.get("era", 1970), "hip": hip, "floor": hip.y - 0.2, "deck": hip.y + 0.3, "hoop": hip.z + 0.36, "harness": hip.y + 0.4}
	cab._start(rng)
	cab._build_seat()
	cab._build_driver(false, rng)
	cab._finish()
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
	if has_load_floor(p):
		rear = minf(rear, back - 0.5)
	var roof: float = deck + c.height - 0.06
	var hip := Vector3(-float(c.get("half_width", 0.88)) * 0.43,
		clampf(roof - 0.98, floor_y + 0.13, maxf(0.12, floor_y + 0.13)),
		minf(maxf(cowl + (1.08 if p.get("cab_over", false) else 1.0), front + 0.88), rear - 0.3))
	return {"era": p.get("era", 1970), "cabin": c, "profile": p, "load": load_height(p, arch) if has_load_floor(p) else INF,
		"hoop": minf(hip.z + 0.4, back - c.rear_rake - 0.05), "harness": minf(hip.y + 0.5, roof - 0.25),
		"cowl": cowl, "back": back, "front": front, "rear": rear, "deck": deck, "floor": floor_y,
		"dash": maxf(deck, CarShape._curve(p.top, cowl + 0.14)) + 0.02,
		"half": float(c.get("half_width", 0.88)) - 0.13, "hip": hip, "roof": roof}


## Wagons, hatches, minivans and the like: open from the seats to the tailgate.
static func has_load_floor(p: Dictionary) -> bool:
	return not p.get("trunk", false) and not p.get("bed", false) and not p.get("cab_over", false)


## Just clear of the rear wheels.
static func load_height(p: Dictionary, arch: Vector4) -> float:
	var deck := CarShape._curve(p.top, p.cabin.z)
	return minf(arch.z + arch.w + 0.05, deck - 0.12) if arch.w > 0.0 else deck - 0.22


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
		if up > 0.6 and absf(centre.x) < at.half + 0.03 and from < (at.back - 0.2 if at.load < INF else at.rear) and to > at.front and centre.z > at.cowl + 0.2:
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


## How far each vertex goes along when the body round it is crushed (0-1):
## none of what the shader moves, and little that's close to the driver.
func give() -> PackedFloat32Array:
	var arrays := (mesh as ArrayMesh).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var parts: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var weights := PackedFloat32Array()
	weights.resize(vertices.size())
	var hip: Vector3 = layout.hip
	for i in vertices.size():
		if roundi(parts[i].x) != Part.FIXED:
			continue
		# From the nearest point of a line up the driver's back to the helmet.
		var nearest := Vector3(hip.x, clampf(vertices[i].y, hip.y, hip.y + HELMET.y), hip.z)
		weights[i] = smoothstep(CELL.x, CELL.y, vertices[i].distance_to(nearest))
	return weights


# --- Building ----------------------------------------------------------------------

func _build(truck: bool, rng: RandomNumberGenerator) -> void:
	_start(rng)
	# Half keep the seat it was built with; the rest bolt in a racing bucket.
	var stock := truck or rng.randf() < 0.5
	var bench: bool = stock and layout.era <= 1980
	_build_shell(rng)
	_build_dash(truck, rng)
	_build_controls()
	if not truck:
		_build_gear(bench, rng)
	if stock:
		_build_stock_seat(bench)
	else:
		_build_seat()
	_build_driver(truck, rng)
	_finish()


func _start(rng: RandomNumberGenerator) -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trims: Array = TRIMS[layout.era]
	_trim = trims[rng.randi_range(0, trims.size() - 1)]


func _finish() -> void:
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


func _build_shell(rng: RandomNumberGenerator) -> void:
	var half: float = layout.half
	var front: float = layout.front
	var rear: float = layout.rear
	var deck: float = layout.deck
	var ground: float = layout.floor
	var length := rear - front
	var mid := (front + rear) * 0.5
	var wall := deck - ground
	# Floor pan with a tunnel down the middle, and bulkheads.
	_stuff = Stuff.PAN
	_box(Vector3(half * 2.0, 0.03, length), Vector3(0.0, ground, mid), Color.WHITE)
	_loft([[Vector3(0.0, ground, front), Vector3(0.15, 0, 0), Vector3(0, 0.19, 0)], [Vector3(0.0, ground, rear), Vector3(0.12, 0, 0), Vector3(0, 0.13, 0)]], Color.WHITE)
	_stuff = Stuff.PAINTED
	_box(Vector3(half * 2.0, wall, 0.03), Vector3(0.0, ground + wall * 0.5, front), Color(0.8, 0.8, 0.8, 0.1))
	var step: float = minf(layout.load, deck)
	_box(Vector3(half * 2.0, step - ground, 0.03), Vector3(0.0, (ground + step) * 0.5, rear), Color(1, 1, 1, 0.1))
	# The driver's door has often kept its card; the rest are bare metal.
	var carded := rng.randf() < 0.55
	for side in [-1.0, 1.0]:
		var x: float = side * half
		var hip: Vector3 = layout.hip
		_stuff = Stuff.PAINTED
		_box(Vector3(0.03, wall, length), Vector3(x, ground + wall * 0.5, mid), Color(1, 1, 1, 0.1))
		var inner: float = x - side * 0.0165
		if side < 0.0 and carded:
			_door_card(inner, side, maxf(front + 0.05, hip.z - 0.75), hip.z + 0.25, ground + wall * 0.18, deck - 0.03)
		else:
			# Holes pressed through the inner skin, where the card used to be.
			var span := length - 0.24
			for hole in [[0.17, 0.5, 0.12, 0.3], [0.45, 0.42, 0.1, 0.22], [0.74, 0.52, 0.13, 0.28]]:
				_stuff = Stuff.PLAIN
				_plate(Vector3(inner, ground + wall * hole[1], front + 0.12 + span * hole[0]), Vector3(0, 0, span * hole[2]), Vector3(0, wall * hole[3], 0), Vector3(-side, 0, 0), Color(0.012, 0.012, 0.012, 0.0))
				_stuff = Stuff.PAINTED
				_box(Vector3(0.012, 0.012, span * hole[2] * 2.0 + 0.03), Vector3(inner - side * 0.004, ground + wall * (hole[1] + hole[3]), front + 0.12 + span * hole[0]), Color(1.15, 1.15, 1.15, 0.1))
		# A padded sill. It stops short of the windscreen pillar, which leans
		# back over it.
		_stuff = Stuff.VINYL
		_box(Vector3(0.12, 0.035, length - 0.15), Vector3(x + side * 0.03, deck + 0.012, mid + 0.125), Color(_trim, 0.1))
	if layout.load < INF:
		_build_load_floor()
	else:
		_build_shelf()
	_stuff = Stuff.PLAIN


## A flat patch, `u` and `v` its half sides, facing `n`.
func _plate(at: Vector3, u: Vector3, v: Vector3, n: Vector3, color: Color) -> void:
	_triangle([at - u - v, at + u - v, at - u + v], [n, n, n], color, [0.0, 0.0, 0.0])
	_triangle([at + u - v, at + u + v, at - u + v], [n, n, n], color, [0.0, 0.0, 0.0])


## A patch facing the back of the car: dials, vents, switches.
func _tile(at: Vector3, width: float, height: float, color: Color) -> void:
	_plate(at, Vector3(width * 0.5, 0, 0), Vector3(0, height * 0.5, 0), Vector3.BACK, color)


## Door trim: a vinyl card with a cloth panel, an armrest and a winder.
func _door_card(x: float, side: float, from: float, to: float, low: float, high: float) -> void:
	var z := (from + to) * 0.5
	var height := high - low
	_stuff = Stuff.VINYL
	_box(Vector3(0.02, height, to - from), Vector3(x - side * 0.01, (low + high) * 0.5, z), Color(_trim, 0.12))
	_stuff = Stuff.CLOTH
	_box(Vector3(0.008, height * 0.34, (to - from) * 0.86), Vector3(x - side * 0.022, high - height * 0.24, z), Color(_trim * 1.35, 0.0))
	_stuff = Stuff.PLASTIC
	_box(Vector3(0.06, 0.05, 0.34), Vector3(x - side * 0.045, high - height * 0.52, z + 0.08), Color(_trim * 0.8, 0.2))
	_stuff = Stuff.PLAIN
	var hub := Vector3(x - side * 0.03, high - height * 0.62, z - 0.24)
	_limb([hub, hub + Vector3(-side * 0.012, 0.05, 0.06)], [0.009, 0.008], Color(0.4, 0.4, 0.41, 0.7), 6)
	_ball(hub + Vector3(-side * 0.025, 0.052, 0.062), Vector3.ONE * 0.014, Color(0.03, 0.03, 0.03, 0.5))


## The parcel shelf, curved to the rear window, with its speaker holes.
func _build_shelf() -> void:
	var c: Dictionary = layout.cabin
	var p: Dictionary = layout.profile
	var from: float = layout.rear - 0.02
	# Just above the body's own skin, which climbs and crowns under it.
	var height := func(x: float, z: float) -> float:
		var across := x / float(p.half_width)
		return maxf(layout.deck + 0.035, CarShape._curve(p.top, z) + float(p.get("crown", 0.03)) * (1.0 - across * across) + 0.012)
	if layout.back - 0.16 - from < 0.05:
		return
	var rows := []
	for i in 13:
		var x: float = lerpf(-1.0, 1.0, i / 12.0) * (layout.half + 0.02)
		# Up to the glass, which is further forward the higher the shelf sits.
		var meets: float = c.z + CarShape.cabin_end(c, 1.0, x, 0.09)
		for k in 3:
			meets = c.z + CarShape.cabin_end(c, 1.0, x, (height.call(x, meets) - layout.deck + 0.02) / c.height)
		var to := maxf(meets - 0.02, from + 0.03)
		var y: float = height.call(x, from)
		var row := [Vector3(x, y - 0.06, from)]
		for k in 5:
			var z := lerpf(from + 0.012, to, k / 4.0)
			row.append(Vector3(x, height.call(x, z), z))
		row.append(row[-1] + Vector3(0, -0.03, 0.004))
		rows.append(row)
	_stuff = Stuff.VINYL
	# From the front edge up, over and back.
	var top := Color(_trim, 0.05)
	var edge := Color(_trim * 0.7, 0.05)
	_sweep(rows, [edge, top, top, top, top, edge], false)
	_stuff = Stuff.PLAIN
	var z := lerpf(from, c.z + CarShape.cabin_end(c, 1.0, 0.45, 0.09) - 0.05, 0.5)
	for side in [-1.0, 1.0]:
		var at := Vector3(side * 0.42, maxf(height.call(0.32, z - 0.06), height.call(0.32, z + 0.06)) + 0.003, z)
		_fan(at, Vector3(0.115, 0, 0), Vector3(0, 0, 0.075), Vector3.UP, Color(0.1, 0.1, 0.1, 0.1))
		_fan(at + Vector3(0, 0.002, 0), Vector3(0.1, 0, 0), Vector3(0, 0, 0.062), Vector3.UP, Color(0.006, 0.006, 0.006, 0.0))


## The floor behind the seats of a wagon or van, bare between painted walls.
func _build_load_floor() -> void:
	var half: float = layout.half
	var y: float = layout.load
	var from: float = layout.rear
	var to: float = layout.back - 0.13
	var deck: float = layout.deck
	var mid := (from + to) * 0.5
	_stuff = Stuff.PAN
	_box(Vector3(half * 2.0, 0.025, to - from), Vector3(0.0, y, mid), Color.WHITE)
	_stuff = Stuff.PAINTED
	for side in [-1.0, 1.0]:
		_box(Vector3(0.03, deck - y, to - from), Vector3(side * half, (deck + y) * 0.5, mid), Color(1, 1, 1, 0.1))
		for f in [0.3, 0.7]:
			_box(Vector3(0.02, deck - y - 0.03, 0.05), Vector3(side * (half - 0.02), (deck + y) * 0.5, lerpf(from, to, f)), Color(1.1, 1.1, 1.1, 0.1))
	_box(Vector3(half * 2.0, deck - y - 0.01, 0.03), Vector3(0.0, (deck + y) * 0.5, to), Color(1, 1, 1, 0.1))
	_stuff = Stuff.VINYL
	for side in [-1.0, 1.0]:
		_box(Vector3(0.12, 0.03, to - from), Vector3(side * (half + 0.03), deck + 0.012, mid), Color(_trim, 0.1))


## Skin between matching rows of points, a colour per band. Seen from the side
## the first band shows when each row runs up or back.
func _sweep(rows: Array, colors: Array, smooth: bool) -> void:
	var bands: int = rows[0].size() - 1
	var flats := []
	for i in rows.size() - 1:
		var flat := []
		for j in bands:
			var down: Vector3 = rows[i][j + 1] - rows[i][j] + rows[i + 1][j + 1] - rows[i + 1][j]
			var across: Vector3 = rows[i + 1][j] - rows[i][j] + rows[i + 1][j + 1] - rows[i][j + 1]
			flat.append(down.cross(across).normalized())
		flats.append(flat)
	var normal := func(i: int, j: int, band: int) -> Vector3:
		var sum := Vector3.ZERO
		for ii in [i - 1, i]:
			for jj in ([j - 1, j] if smooth else [band]):
				if ii >= 0 and ii < flats.size() and jj >= 0 and jj < bands:
					sum += flats[ii][jj]
		return sum.normalized()
	for i in rows.size() - 1:
		for j in bands:
			for corner in [[[i, j], [i + 1, j], [i, j + 1]], [[i + 1, j], [i + 1, j + 1], [i, j + 1]]]:
				_triangle(corner.map(func(at: Array) -> Vector3: return rows[at[0]][at[1]]), corner.map(func(at: Array) -> Vector3: return normal.call(at[0], at[1], j)), colors[j], [0.0, 0.0, 0.0])


func _fan(at: Vector3, u: Vector3, v: Vector3, n: Vector3, color: Color, steps := 14) -> void:
	for k in steps:
		var a := TAU * k / steps
		var b := TAU * (k + 1) / steps
		_triangle([at, at + u * cos(a) + v * sin(a), at + u * cos(b) + v * sin(b)], [n, n, n], color, [0.0, 0.0, 0.0])


# --- Dash --------------------------------------------------------------------------

## The dash of the car's decade, its front edge following the windscreen, with
## instruments, vents, and a hole or a radio.
func _build_dash(truck: bool, rng: RandomNumberGenerator) -> void:
	var c: Dictionary = layout.cabin
	var era: int = layout.era
	var hip: Vector3 = layout.hip
	var top: float = layout.dash + 0.015
	var face: float = hip.z - 0.63
	# Section from the glass back over the top and down the face: [behind the
	# face, above the top].
	var section: Array = {
		1970: [[-0.07, 0.018], [-0.012, 0.012], [0.0, -0.022], [-0.05, -0.045], [-0.05, -0.17], [-0.11, -0.205]],
		1980: [[-0.03, 0.012], [-0.004, 0.008], [0.0, -0.055], [-0.03, -0.06], [-0.03, -0.19], [-0.08, -0.215]],
		1990: [[-0.16, 0.022], [-0.06, 0.014], [-0.012, -0.022], [0.0, -0.075], [-0.022, -0.15], [-0.09, -0.21]],
		2000: [[-0.14, 0.008], [-0.05, -0.004], [-0.008, -0.04], [-0.008, -0.095], [-0.045, -0.17], [-0.11, -0.23]],
	}[era]
	var rows := []
	for i in 15:
		var across := lerpf(-1.0, 1.0, i / 14.0)
		var x: float = across * (layout.half - 0.02)
		var glass: float = c.z + CarShape.cabin_end(c, -1.0, x, (top - layout.deck + 0.02) / c.height) + 0.045
		# Later ones curve round toward the doors.
		var curl := 0.05 * across * across if era >= 1990 else 0.0
		var row := [Vector3(x, top - 0.012, minf(glass, face - 0.18))]
		for at in section:
			row.append(Vector3(x, top + at[1], face + at[0] + curl))
		rows.append(row)
	var pad := Color(_trim, 0.14)
	var lower := Color(_trim * (0.85 if era < 2000 else 1.0), 0.12)
	if era == 2000 and _trim.r > 0.15:
		pad = Color(0.045, 0.045, 0.048, 0.14)  # black over beige
	_stuff = Stuff.VINYL if era < 1990 else Stuff.PLASTIC
	_sweep(rows, [pad, pad, pad, pad if era < 2000 else lower, lower, lower], era >= 1990)
	var panel: float = face - (0.05 if era == 1970 else 0.03 if era == 1980 else 0.0) + 0.004
	_instruments(era, hip.x, top, face, panel)
	_centre_stack(era, top, face, panel, rng)
	if not truck:
		_switches(top, face)
	# The passenger's side: a glovebox, with or without its lid.
	if era < 1990:
		var glove := Vector3(layout.half * 0.58, top - 0.115, panel)
		_stuff = Stuff.PLAIN
		_tile(glove, 0.36, 0.1, Color(0.01, 0.01, 0.01, 0.05))
		if rng.randf() < 0.6:
			_stuff = Stuff.PLASTIC
			_box(Vector3(0.348, 0.09, 0.012), glove, lower)
			_stuff = Stuff.PLAIN
			_ball(glove + Vector3(0, 0.026, 0.008), Vector3(0.012, 0.012, 0.006), Color(0.4, 0.4, 0.4, 0.7))
	if era == 1970:
		# A strip of printed wood, edged in chrome.
		_stuff = Stuff.WOOD
		_tile(Vector3(layout.half * 0.58, top - 0.058, panel + 0.001), 0.4, 0.024, Color(0.2, 0.095, 0.04, 0.35))
	_stuff = Stuff.PLAIN
	_visors()


## A dial: rim, ticks and a needle.
func _gauge(at: Vector3, radius: float, face: Color, ink: Color, needle: float, rim := Color(0.45, 0.45, 0.44, 0.7)) -> void:
	_fan(at, Vector3(radius, 0, 0), Vector3(0, radius, 0), Vector3.BACK, rim, 18)
	_fan(at + Vector3(0, 0, 0.0015), Vector3(radius * 0.88, 0, 0), Vector3(0, radius * 0.88, 0), Vector3.BACK, face, 18)
	for k in 9:
		var way := Vector3(cos(lerpf(-0.7, PI + 0.7, k / 8.0)), sin(lerpf(-0.7, PI + 0.7, k / 8.0)), 0)
		_plate(at + way * radius * 0.72 + Vector3(0, 0, 0.0025), way * radius * 0.09, Vector3(-way.y, way.x, 0) * radius * 0.022, Vector3.BACK, ink)
	var point := Vector3(cos(needle), sin(needle), 0)
	_plate(at + point * radius * 0.3 + Vector3(0, 0, 0.0035), point * radius * 0.42, Vector3(-point.y, point.x, 0) * radius * 0.035, Vector3.BACK, Color(0.75, 0.12, 0.03, 0.2))


func _instruments(era: int, x: float, top: float, face: float, panel: float) -> void:
	var black := Color(0.015, 0.015, 0.016, 0.2)
	var white := Color(0.6, 0.6, 0.56, 0.1)
	_stuff = Stuff.PLAIN
	match era:
		1970:
			# Two big round ones in a bright-edged panel.
			var y := top - 0.105
			_tile(Vector3(x, y, panel + 0.001), 0.46, 0.112, Color(0.42, 0.42, 0.42, 0.75))
			_tile(Vector3(x, y, panel + 0.003), 0.446, 0.1, black)
			for dx in [-0.075, 0.075]:
				_gauge(Vector3(x + dx, y, panel + 0.006), 0.045, black, white, 2.6 + dx * 4.0)
			for dx in [-0.18, 0.18]:
				_gauge(Vector3(x + dx, y, panel + 0.006), 0.028, black, white, 1.6)
		1980:
			# A square hood over square dials.
			var y := top + 0.012
			_stuff = Stuff.VINYL
			_box(Vector3(0.44, 0.022, 0.16), Vector3(x, y + 0.045, face - 0.05), Color(_trim, 0.12))
			for side in [-1.0, 1.0]:
				_box(Vector3(0.02, 0.085, 0.13), Vector3(x + side * 0.21, y + 0.003, face - 0.05), Color(_trim, 0.12))
			_stuff = Stuff.PLAIN
			_box(Vector3(0.4, 0.085, 0.03), Vector3(x, y - 0.004, face - 0.035), black)
			var z := face - 0.017
			_tile(Vector3(x - 0.06, y, z), 0.2, 0.06, Color(0.03, 0.03, 0.032, 0.2))
			for k in 11:
				_tile(Vector3(x - 0.145 + k * 0.017, y + 0.014, z + 0.001), 0.003, 0.014 if k % 2 == 0 else 0.008, white)
			_tile(Vector3(x - 0.1, y + 0.004, z + 0.002), 0.004, 0.04, Color(0.8, 0.2, 0.03, 0.2))
			for row in 2:
				for k in 5:
					_tile(Vector3(x + 0.085 + k * 0.02, y + 0.016 - row * 0.03, z + 0.001), 0.014, 0.016, [Color(0.35, 0.04, 0.02, 0.2), Color(0.3, 0.2, 0.02, 0.2), Color(0.04, 0.2, 0.05, 0.2)][(k + row) % 3])
		_:
			# An arched hood over a row of round dials.
			var y := top + 0.02
			var hood := []
			for i in 13:
				var a := PI * i / 12.0
				var rim := Vector3(x - cos(a) * 0.2, y - 0.03 + sin(a) * 0.082, face - 0.01)
				hood.append([rim + Vector3(0, 0, -0.15) + Vector3(0, -sin(a) * 0.03, 0), rim, rim + Vector3(cos(a) * 0.012, -sin(a) * 0.012, 0)])
			_stuff = Stuff.PLASTIC
			_sweep(hood, [Color(_trim if era < 2000 else _trim * 0.5, 0.14), Color(0.03, 0.03, 0.03, 0.2)], true)
			_stuff = Stuff.PLAIN
			_fan(Vector3(x, y - 0.03, face - 0.03), Vector3(0.188, 0, 0), Vector3(0, 0.07, 0), Vector3.BACK, black, 24)
			var dial := Color(0.02, 0.02, 0.02, 0.3) if era < 2000 else Color(0.5, 0.5, 0.48, 0.2)
			var ink := white if era < 2000 else Color(0.03, 0.03, 0.03, 0.1)
			for at in [[-0.055, 0.036, 2.9], [0.045, 0.036, 2.2], [-0.125, 0.02, 1.4], [0.115, 0.02, 1.9]]:
				_gauge(Vector3(x + at[0], y - 0.014, face - 0.026), at[1], dial, ink, at[2])


## Vents, heater controls and the radio, or the wires it left behind.
func _centre_stack(era: int, top: float, face: float, panel: float, rng: RandomNumberGenerator) -> void:
	var black := Color(0.014, 0.014, 0.015, 0.15)
	var x := 0.03
	var z := panel + 0.002
	if era >= 1980:
		# The dash runs down to the tunnel in the middle.
		var trim := Color(_trim * 0.9, 0.14) if era < 2000 else Color(0.27, 0.27, 0.28, 0.45)
		var low: float = maxf(layout.floor + 0.16, top - 0.36)
		_stuff = Stuff.PLASTIC
		if era == 1980:
			_box(Vector3(0.24, top - 0.06 - low, 0.09), Vector3(x, (top - 0.06 + low) * 0.5, face - 0.045), trim)
			z = face + 0.002
		else:
			_loft([[Vector3(x, low, face - 0.1), Vector3(0.1, 0, 0), Vector3(0, 0, 0.07)], [Vector3(x, top - 0.16, face - 0.06), Vector3(0.12, 0, 0), Vector3(0, 0, 0.075)], [Vector3(x, top - 0.03, face - 0.065), Vector3(0.125, 0, 0), Vector3(0, 0, 0.075)]], trim, 5.0, 16)
			z = face + 0.018
	_stuff = Stuff.PLAIN
	# Vents, in the middle and at the ends.
	var y := top - (0.075 if era == 1970 else 0.09)
	for at in [Vector3(x - 0.055, y, z), Vector3(x + 0.055, y, z), Vector3(layout.half * 0.9, top - 0.09, panel + 0.06), Vector3(-layout.half * 0.95, top - 0.09, panel + 0.06)]:
		if era == 2000:
			_fan(at, Vector3(0.042, 0, 0), Vector3(0, 0.036, 0), Vector3.BACK, Color(0.33, 0.33, 0.34, 0.5))
			_fan(at + Vector3(0, 0, 0.002), Vector3(0.035, 0, 0), Vector3(0, 0.03, 0), Vector3.BACK, black)
		else:
			_tile(at, 0.095, 0.05, black)
		for k in 3:
			_tile(at + Vector3(0, (k - 1) * 0.015, 0.004), 0.06 if era == 2000 else 0.085, 0.004, Color(0.07, 0.07, 0.072, 0.2))
	# Heater levers, then the radio.
	y -= 0.05
	_tile(Vector3(x, y, z), 0.17, 0.03, black)
	for k in 3:
		_tile(Vector3(x - 0.05 + k * 0.05, y + 0.004 * (k - 1), z + 0.003), 0.008, 0.02, Color(0.4, 0.4, 0.38, 0.3))
	y -= 0.05
	_tile(Vector3(x, y, z), 0.18, 0.05, Color(0.005, 0.005, 0.005, 0.0))
	if rng.randf() < 0.4:
		_box(Vector3(0.172, 0.044, 0.02), Vector3(x, y, z), Color(0.04, 0.04, 0.042, 0.3))
		_tile(Vector3(x, y + 0.006, z + 0.011), 0.09, 0.018, Color(0.05, 0.09, 0.07, 0.8))
		for side in [-1.0, 1.0]:
			_ball(Vector3(x + side * 0.068, y, z + 0.014), Vector3(0.013, 0.013, 0.008), Color(0.35, 0.35, 0.35, 0.6))
	else:
		var inks := [Color(0.5, 0.05, 0.03, 0.3), Color(0.5, 0.42, 0.05, 0.3), Color(0.05, 0.12, 0.4, 0.3), Color(0.03, 0.03, 0.03, 0.3)]
		for k in 4:
			var from := Vector3(x - 0.05 + k * 0.03, y, z - 0.005)
			_limb([from, from + Vector3(0.01, -0.01, 0.035), from + Vector3(rng.randf_range(-0.03, 0.04), -rng.randf_range(0.08, 0.17), 0.03)], [0.003, 0.003, 0.003], inks[k], 4)


## What every derby car grows: toggles, a starter button and a kill switch.
func _switches(top: float, face: float) -> void:
	var plate := Vector3(layout.hip.x + 0.34, top - 0.02, face + 0.03)
	_box(Vector3(0.15, 0.085, 0.006), plate, Color(0.42, 0.42, 0.43, 0.45))
	for k in 3:
		var at := plate + Vector3(-0.052 + k * 0.032, 0.014, 0.004)
		_ball(at, Vector3(0.008, 0.008, 0.005), Color(0.2, 0.2, 0.2, 0.6))
		_limb([at, at + Vector3(0, 0.014 if k != 1 else -0.014, 0.018)], [0.0035, 0.0045], Color(0.55, 0.55, 0.55, 0.8), 5)
	_ball(plate + Vector3(-0.045, -0.024, 0.005), Vector3(0.012, 0.012, 0.008), Color(0.03, 0.03, 0.03, 0.5))
	_box(Vector3(0.034, 0.05, 0.02), plate + Vector3(0.05, 0.0, 0.01), Color(0.55, 0.03, 0.02, 0.4))
	_limb([plate + Vector3(0, -0.04, -0.004), plate + Vector3(0.01, -0.13, 0.0), plate + Vector3(-0.03, -0.26, -0.06)], [0.007, 0.007, 0.007], Color(0.02, 0.02, 0.02, 0.2), 5)


## Sun visors folded up over the windscreen; one has usually gone.
func _visors() -> void:
	var c: Dictionary = layout.cabin
	_stuff = Stuff.VINYL
	for x in [layout.hip.x]:
		var z: float = c.z + CarShape.cabin_end(c, -1.0, x, 0.88)
		_box(Vector3(0.36, 0.014, 0.13), Vector3(x, layout.deck - 0.02 + c.height * 0.86, z + 0.13), Color(_trim * 1.1, 0.05))
	_stuff = Stuff.PLAIN


# --- Controls and derby gear -------------------------------------------------------

## Pedals and the lever on the tunnel or the column.
func _build_controls() -> void:
	var hip: Vector3 = layout.hip
	var ground: float = layout.floor
	var steel := Color(0.16, 0.155, 0.15, 0.3)
	_stuff = Stuff.PLAIN
	for pedal in [[-0.1, 0.07, 0.05], [0.02, 0.1, 0.055], [0.14, 0.05, 0.11]]:
		var at := hip + Vector3(pedal[0], ground - hip.y + 0.17, -0.84)
		_box(Vector3(pedal[1], pedal[2], 0.014), at, Color(0.03, 0.03, 0.03, 0.15))
		_limb([at, at + Vector3(0, clampf(layout.dash - 0.08 - at.y, 0.03, 0.2), -0.04)], [0.008, 0.008], steel, 5)
	if layout.era == 1970:
		# On the column.
		var root := _wheel_centre() - COLUMN * 0.1
		_limb([root, root + Vector3(0.12, 0.03, 0.03), root + Vector3(0.2, 0.05, 0.05)], [0.007, 0.007, 0.006], Color(0.4, 0.4, 0.4, 0.75), 6)
		_ball(root + Vector3(0.21, 0.052, 0.052), Vector3.ONE * 0.016, Color(0.04, 0.04, 0.04, 0.6))
	else:
		# Up through a torn boot.
		var foot := hip + Vector3(0.36, ground - hip.y + 0.15, -0.3)
		_loft([[foot, Vector3(0.06, 0, 0), Vector3(0, 0, 0.075)], [foot + Vector3(-0.01, 0.07, 0.02), Vector3(0.016, 0, 0), Vector3(0, 0, 0.018)]], Color(0.025, 0.025, 0.025, 0.1), 2.6, 10)
		_limb([foot, hip + Vector3(0.33, 0.12, -0.24)], [0.011, 0.009], steel, 8)
		_ball(hip + Vector3(0.33, 0.14, -0.24), Vector3.ONE * 0.027, Color(0.05, 0.05, 0.05, 0.7))


## Battery box, extinguisher, and a fuel cell strapped down behind the seats,
## with the lines and cables that join them to the engine.
func _build_gear(bench: bool, rng: RandomNumberGenerator) -> void:
	var half: float = layout.half
	var ground: float = layout.floor
	var hip: Vector3 = layout.hip
	var rear: float = layout.rear
	var black := Color(0.025, 0.025, 0.026, 0.12)
	var webbing: Color = [Color(0.55, 0.3, 0.02, 0.05), Color(0.5, 0.07, 0.03, 0.05), Color(0.45, 0.42, 0.06, 0.05)][rng.randi_range(0, 2)]
	_stuff = Stuff.PLAIN
	# The battery sits where the passenger's feet were.
	var beside := Vector3(half * 0.58, ground, hip.z - (0.42 if bench else 0.22))
	_box(Vector3(0.34, 0.012, 0.25), beside + Vector3(0, 0.02, 0), Color(0.2, 0.13, 0.07, 0.05))
	_stuff = Stuff.PLASTIC
	_box(Vector3(0.28, 0.17, 0.18), beside + Vector3(0.0, 0.11, 0.0), black)
	_box(Vector3(0.292, 0.03, 0.192), beside + Vector3(0.0, 0.2, 0.0), Color(0.04, 0.04, 0.042, 0.25))
	_stuff = Stuff.CLOTH
	_strap([beside + Vector3(0.05, 0.02, 0.1), beside + Vector3(0.05, 0.218, 0.1), beside + Vector3(0.05, 0.218, -0.1), beside + Vector3(0.05, 0.02, -0.1)], webbing)
	_stuff = Stuff.PLAIN
	for k in 2:
		# Fat cables: across the floor, then forward over the tunnel.
		var post := beside + Vector3(-0.09 + k * 0.05, 0.215, -0.06)
		_ball(post, Vector3(0.014, 0.018, 0.014), Color(0.35, 0.34, 0.3, 0.5))
		_limb([post, post + Vector3(-0.09, 0.02, -0.03), beside + Vector3(-0.19, 0.08, -0.1 - k * 0.03), Vector3(0.17 + k * 0.02, ground + 0.16, layout.front + 0.03)], [0.009, 0.009, 0.009, 0.009], Color(0.42, 0.03, 0.02, 0.25) if k == 0 else black, 6)
	# Extinguisher, clamped to the tunnel.
	if not bench:
		var tube := Vector3(half * 0.58 - 0.24, ground + 0.12, hip.z + 0.02)
		_limb([tube, tube + Vector3(0, 0, 0.03), tube + Vector3(0, 0, 0.32), tube + Vector3(0, 0, 0.36)], [0.035, 0.056, 0.056, 0.02], Color(0.5, 0.03, 0.02, 0.6), 12)
		_limb([tube + Vector3(0, 0, -0.05), tube], [0.016, 0.022], black, 8)
		_box(Vector3(0.12, 0.02, 0.025), tube + Vector3(0, 0.05, 0.12), Color(0.35, 0.35, 0.35, 0.6))
		_tile(tube + Vector3(0, 0, 0.0), 0.01, 0.01, black)
	# Fuel cell: a red plastic tank or a steel one, on a plate.
	var up := ground
	var z := minf(rear - 0.2, hip.z + 0.66)
	if layout.load < INF:
		up = layout.load
		z = rear + 0.27
	var steel_tank := rng.randf() < 0.4
	var size := Vector3(0.56, 0.24, 0.32)
	var tank := Vector3(0.06, up + 0.045 + size.y * 0.5, z)
	_stuff = Stuff.PAN
	_box(Vector3(size.x + 0.12, 0.012, size.z + 0.08), Vector3(tank.x, up + 0.025, z), Color.WHITE)
	_stuff = Stuff.PLASTIC
	_loft([[tank - Vector3(0, size.y * 0.5, 0), Vector3(size.x * 0.46, 0, 0), Vector3(0, 0, size.z * 0.46)], [tank - Vector3(0, size.y * 0.42, 0), Vector3(size.x * 0.5, 0, 0), Vector3(0, 0, size.z * 0.5)],
		[tank + Vector3(0, size.y * 0.4, 0), Vector3(size.x * 0.5, 0, 0), Vector3(0, 0, size.z * 0.5)], [tank + Vector3(0, size.y * 0.5, 0), Vector3(size.x * 0.46, 0, 0), Vector3(0, 0, size.z * 0.46)]],
		Color(0.3, 0.3, 0.31, 0.45) if steel_tank else Color(0.42, 0.035, 0.025, 0.2), 9.0, 20)
	_stuff = Stuff.PLAIN
	var cap := tank + Vector3(0.12, size.y * 0.5, 0.0)
	_limb([cap, cap + Vector3(0, 0.03, 0)], [0.042, 0.04], black, 12)
	_stuff = Stuff.CLOTH
	for x in [-0.17, 0.2]:
		var s := size * 0.5 + Vector3(0, 0.006, 0.006)
		var at := tank + Vector3(x, 0, 0)
		_strap([at + Vector3(0, -s.y - 0.02, s.z), at + Vector3(0, s.y, s.z), at + Vector3(0, s.y, -s.z), at + Vector3(0, -s.y - 0.02, -s.z)], webbing)
		_stuff = Stuff.PLAIN
		_box(Vector3(0.045, 0.02, 0.07), at + Vector3(0, s.y + 0.012, 0.03), Color(0.36, 0.36, 0.36, 0.55))
		_stuff = Stuff.CLOTH
	_stuff = Stuff.PLAIN
	var out := tank + Vector3(-0.2, size.y * 0.5, -0.1)
	_limb([out, out + Vector3(-0.02, 0.05, -0.05), Vector3(-0.17, ground + 0.2, minf(z - 0.3, hip.z + 0.45)), Vector3(-0.15, ground + 0.17, layout.front + 0.03)], [0.009, 0.009, 0.009, 0.009], Color(0.02, 0.02, 0.022, 0.3), 6)


## Webbing pulled tight over something, 25 mm wide across the car.
func _strap(path: Array, color: Color) -> void:
	for i in path.size() - 1:
		var from: Vector3 = path[i]
		var to: Vector3 = path[i + 1]
		var along := (to - from).normalized()
		var n := along.cross(Vector3.RIGHT)
		if n.dot((from + to) * 0.5 - (path[0] + path[-1]) * 0.5) < 0.0:
			n = -n
		_plate((from + to) * 0.5 + n * 0.004, Vector3(0.0125, 0, 0), (to - from) * 0.5 + along * 0.004, n, color)


# --- Seat and driver ---------------------------------------------------------------

## The seat it left the factory with: a bench across the car, or a bucket with
## a headrest on posts. Pleated in the middle.
func _build_stock_seat(bench: bool) -> void:
	var hip: Vector3 = layout.hip
	var wide: float = layout.half - 0.07 if bench else 0.26
	var x: float = 0.0 if bench else hip.x
	var at := Vector3(x, hip.y, hip.z)
	var edge := Color(_trim, 0.14)
	var pleat := Color(_trim * 1.3, 0.0)
	_stuff = Stuff.VINYL
	_loft([[at + Vector3(0, -0.16, 0.2), Vector3(wide, 0, 0), Vector3(0, 0.06, 0)], [at + Vector3(0, -0.13, -0.26), Vector3(wide, 0, 0), Vector3(0, 0.07, 0)], [at + Vector3(0, -0.14, -0.33), Vector3(wide * 0.98, 0, 0), Vector3(0, 0.045, 0)]], edge, 6.0, 20)
	_loft([[at + Vector3(0, -0.14, 0.2), Vector3(wide, 0, 0), Vector3(0, 0, 0.075)], [at + Vector3(0, 0.2, 0.235), Vector3(wide, 0, 0), Vector3(0, 0, 0.07)],
		[at + Vector3(0, 0.5, 0.262), Vector3(wide * 0.97, 0, 0), Vector3(0, 0, 0.055)], [at + Vector3(0, 0.56, 0.268), Vector3(wide * 0.93, 0, 0), Vector3(0, 0, 0.03)]], edge, 6.0, 20)
	# Pleats up the face of the back, and stitching across the rear of it.
	_stuff = Stuff.CLOTH
	for place in ([hip.x, -hip.x] if bench else [hip.x]):
		for k in 7:
			_loft([[Vector3(place + (k - 3) * 0.052, hip.y - 0.05, hip.z + 0.13), Vector3(0.025, 0, 0), Vector3(0, 0, 0.012)], [Vector3(place + (k - 3) * 0.052, hip.y + 0.4, hip.z + 0.202), Vector3(0.025, 0, 0), Vector3(0, 0, 0.012)]], pleat, 2.0, 6)
	# Headrest.
	_stuff = Stuff.PLAIN
	for side in [-1.0, 1.0]:
		_limb([hip + Vector3(side * 0.06, 0.48, 0.28), hip + Vector3(side * 0.06, 0.64, 0.262)], [0.006, 0.006], Color(0.5, 0.5, 0.5, 0.8), 6)
	_stuff = Stuff.VINYL
	_loft([[hip + Vector3(0, 0.6, 0.262), Vector3(0.12, 0, 0), Vector3(0, 0, 0.04)], [hip + Vector3(0, 0.63, 0.262), Vector3(0.135, 0, 0), Vector3(0, 0, 0.05)], [hip + Vector3(0, 0.76, 0.262), Vector3(0.125, 0, 0), Vector3(0, 0, 0.045)], [hip + Vector3(0, 0.78, 0.262), Vector3(0.105, 0, 0), Vector3(0, 0, 0.03)]], edge, 3.5, 16)
	# Silver tape over the splits.
	_stuff = Stuff.PLAIN
	_plate(hip + Vector3(0.1, 0.3, 0.325), Vector3(0.07, 0.03, 0), Vector3(-0.01, 0.024, 0.002), Vector3.BACK, Color(0.36, 0.36, 0.37, 0.4))


func _build_seat() -> void:
	var hip: Vector3 = layout.hip
	var pad := Color(0.045, 0.045, 0.048, 0.06)
	var shell := Color(0.09, 0.09, 0.095, 0.25)
	_stuff = Stuff.CLOTH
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
	_stuff = Stuff.PLAIN
	# Slots for the belts, seen from behind, and the bracket that holds it.
	for side in [-1.0, 1.0]:
		_plate(hip + Vector3(side * 0.075, 0.54, 0.3), Vector3(0.035, 0, 0), Vector3(0, 0.014, 0.002), Vector3.BACK, Color(0.004, 0.004, 0.004, 0.0))
	_box(Vector3(0.3, 0.03, 0.05), hip + Vector3(0, 0.12, 0.27), Color(0.3, 0.3, 0.3, 0.5))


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
			# Over the shoulder and back to the bar behind the seat.
			var anchor := Vector3(hip.x + side * 0.1, layout.harness + 0.02, layout.hoop - 0.005)
			_loft([[hip + Vector3(side * 0.085, 0.575, 0.165), Vector3(0.024, 0, 0), Vector3(0, 0.004, 0)], [hip + Vector3(side * 0.08, 0.555, 0.31), Vector3(0.024, 0, 0), Vector3(0, 0.004, 0)], [anchor, Vector3(0.024, 0, 0), Vector3(0, 0.004, 0)]], belt, 4.0, 8)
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
	var era: int = layout.era
	var rim := []
	var thick := 0.0115 if era < 1990 else 0.0155
	for i in 25:
		var a := TAU * i / 24.0
		var out := across * cos(a) + up * sin(a)
		rim.append([wheel + out * 0.175, out * thick, COLUMN * thick])
	var skin := Color(0.025, 0.025, 0.027, 0.25) if era != 1970 else Color(_trim * 0.6, 0.35)
	_loft(rim, skin, 2.0, 7, false)
	var on_wheel := func(x: float, y: float, out: float) -> Vector3: return wheel + across * x + up * y + COLUMN * out
	match era:
		1970:
			# Thin spokes with a bright horn bar.
			for side in [-1.0, 1.0]:
				_limb([on_wheel.call(0, -0.01, -0.03), on_wheel.call(side * 0.168, 0.012, 0.0)], [0.02, 0.011], skin, 8)
				_limb([on_wheel.call(side * 0.03, -0.018, -0.008), on_wheel.call(side * 0.13, 0.0, 0.006)], [0.005, 0.005], Color(0.5, 0.5, 0.5, 0.8), 6)
			_ball(on_wheel.call(0, -0.008, -0.022), Vector3(0.05, 0.034, 0.03), skin)
		1980:
			# Two broad spokes and a square pad.
			for side in [-1.0, 1.0]:
				_loft([[on_wheel.call(side * 0.04, -0.012, -0.022), up * 0.034, COLUMN * 0.01], [on_wheel.call(side * 0.168, -0.004, 0.0), up * 0.02, COLUMN * 0.008]], skin, 4.0, 10)
			_loft([[on_wheel.call(0, -0.012, -0.035), across * 0.07, up * 0.042], [on_wheel.call(0, -0.012, -0.004), across * 0.062, up * 0.036]], Color(_trim * 0.7, 0.2), 6.0, 16)
			_limb([on_wheel.call(0, -0.012, -0.004), on_wheel.call(0, -0.012, 0.0)], [0.014, 0.013], Color(0.4, 0.4, 0.4, 0.7), 10)
		_:
			# An airbag, on four spokes or three.
			var spokes: Array = [0.25, PI - 0.25, -0.75, PI + 0.75] if era < 2000 else [0.1, PI - 0.1, -PI * 0.5]
			for a in spokes:
				_limb([on_wheel.call(cos(a) * 0.04, sin(a) * 0.04, -0.022), on_wheel.call(cos(a) * 0.17, sin(a) * 0.17, 0.0)], [0.021, 0.013], skin if era < 2000 else Color(0.33, 0.33, 0.34, 0.45), 8)
			_loft([[on_wheel.call(0, -0.012, -0.04), across * 0.08, up * 0.066], [on_wheel.call(0, -0.012, -0.012), across * 0.074, up * 0.06], [on_wheel.call(0, -0.012, 0.004), across * 0.046, up * 0.036]], Color(_trim * 0.75, 0.16), 3.2, 18)
	_part = Part.FIXED
	# The column in its shroud, with a stalk.
	_limb([wheel - COLUMN * 0.03, wheel - COLUMN * 0.1, wheel - COLUMN * 0.3], [0.03, 0.036, 0.042], Color(_trim * 0.7, 0.15), 10)
	_limb([wheel - COLUMN * 0.07, wheel - COLUMN * 0.06 + Vector3(-0.14, 0.02, 0)], [0.005, 0.006], Color(0.03, 0.03, 0.03, 0.4), 6)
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
	# Light comes in at the windows, so it gets darker toward the floor.
	if _part == Part.FIXED:
		var lit := lerpf(0.42, 1.0, smoothstep(layout.floor - 0.02, layout.deck + 0.06, at.y))
		color = Color(color.r * lit, color.g * lit, color.b * lit, color.a)
	_st.set_color(color)
	_st.set_normal(normal)
	_st.set_uv(Vector2(float(_part), along))
	_st.set_uv2(Vector2(sway, float(_stuff)))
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
