# SPDX-License-Identifier: GPL-3.0-or-later
# What a monster truck looks like: the pickup's body as a shell on a chassis of
# tubes, a blown V8 in the bed with its eight pipes out over the sides, and
# wheels with planetary hubs. The axles, links, shocks and drive shafts that
# move are MonsterGear. Everything is built here but the shell, which is the tow
# truck's (PhotorealCar.TRUCK with the photoreal trial, generated without), and
# the paintwork on its sides (assets/monster/*_left.png and *_right.png), which is projected on.
class_name MonsterLooks
extends RefCounted

const TIRE_SHADER := preload("res://shaders/monster_tire.gdshader")
const FRAME_SHADER := preload("res://shaders/monster_frame.gdshader")
const SIDE_ART := "res://assets/monster/%s_%s.png"  # truck, left or right
## The layer, besides its own, that a truck's shell is on for the paintwork.
const SHELL_LAYER := 1 << 12
## Where the paintwork goes, car space: middle, and length by height.
const SIDE_AT := Vector3(0.0, -0.08, 0.0)
const SIDE_SIZE := Vector2(5.7, 0.95)
## Frame and wheels of each of MonsterTruck.OURS, and of anyone else's.
const COLORS := {
	"iron_mule": [Color(0.55, 0.06, 0.03), Color(0.06, 0.06, 0.07)],
	"marsh_hornet": [Color(0.75, 0.48, 0.02), Color(0.10, 0.22, 0.05)],
	"grandpas_hammer": [Color(0.05, 0.13, 0.32), Color(0.62, 0.60, 0.54)],
	"": [Color(0.35, 0.35, 0.37), Color(0.07, 0.07, 0.08)],
}

static var _metal: ShaderMaterial
static var _tire: ShaderMaterial
static var _wheels := {}
static var _frames := {}


## Stands in for CarBodyBuilder.build().
static func build(car: Car, seed_value: int) -> void:
	# The bodies people bolt on are new: no rust, no odd panels.
	CarBodyBuilder.build_pickup(car, seed_value)
	var details := car.get_node(^"Details") as Node3D
	for skin: NodePath in [^"Body", ^"Cabin", ^"Details/PaintTrim"]:
		var mesh := car.get_node_or_null(skin) as MeshInstance3D
		if mesh != null:
			mesh.set_instance_shader_parameter("rust_amount", 0.0)
			mesh.set_instance_shader_parameter("history", Vector4(0.1, 1.0, 0.0, 0.5))
			mesh.layers |= SHELL_LAYER
	var id := CarCatalog.id_of(car.body_style)
	var colors: Array = COLORS.get(id, COLORS[""])
	var frame := MeshInstance3D.new()
	frame.name = "Frame"
	frame.mesh = frame_mesh(colors[0])
	frame.material_override = metal()
	details.add_child(frame)
	_seat_driver(details, seed_value)
	var gear := MonsterGear.new()
	gear.name = "Gear"
	gear.color = colors[0]
	details.add_child(gear)
	_paint_sides(details, id)
	dress_wheels(car, colors[1])


## Belted in, in a racing suit and helmet, in the middle of the cab.
static func _seat_driver(details: Node3D, seed_value: int) -> void:
	var truckers := details.get_node_or_null(^"Cab")
	if truckers != null:
		details.remove_child(truckers)
		truckers.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var p := CarBodyBuilder.COMMON.merged(CarBodyBuilder.PICKUP, true).duplicate(true)
	p.cabin.half_width = float(p.cabin.half_width) - 0.07
	p.cabin.length = float(p.cabin.length) - 0.10
	p["photoreal"] = PhotorealCar.wanted(PhotorealCar.TRUCK)
	p["number"] = seed_value & 63
	var cab := CabInterior.new()
	cab.name = "Cab"
	cab.layout = CabInterior.plan(p, Vector4.ZERO)
	cab.layout.hip.x = 0.0
	cab._build(false, rng)
	details.add_child(cab)
	var cage := CarParts.new()
	CarBodyBuilder._add_cage(cage, p, Vector4.ZERO, rng)
	var kit := Node3D.new()
	kit.name = "Cage"
	details.add_child(kit)
	cage.commit(kit)


## A name and a picture on both sides, as far as there is one.
static func _paint_sides(details: Node3D, id: String) -> void:
	if not ResourceLoader.exists(SIDE_ART % [id, "left"]):
		return
	for side: float in [-1.0, 1.0]:
		var art := Decal.new()
		art.name = "Side" + ("L" if side < 0.0 else "R")
		art.texture_albedo = load(SIDE_ART % [id, "left" if side < 0.0 else "right"])
		art.size = Vector3(SIDE_SIZE.x, 0.7, SIDE_SIZE.y)
		art.cull_mask = SHELL_LAYER
		art.upper_fade = 0.01
		art.lower_fade = 0.01
		art.normal_fade = 0.3
		art.distance_fade_enabled = true
		art.distance_fade_begin = 90.0
		art.distance_fade_length = 20.0
		# Looks along its -Y; its X is the picture's, left to right, -Z is up.
		art.transform = Transform3D(Basis(Vector3(0.0, 0.0, -side), Vector3(side, 0.0, 0.0), Vector3.DOWN), SIDE_AT + Vector3(side * 0.95, 0.0, 0.0))
		details.add_child(art)


static func dress_wheels(car: DHVehicle, color: Color) -> void:
	if _tire == null:
		_tire = ShaderMaterial.new()
		_tire.shader = TIRE_SHADER
		_tire.set_shader_parameter("mud_albedo", load("res://assets/textures/muddytracks/albedo.jpg"))
		_tire.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	var width := car.tread_width / 0.92
	for wheel: String in CarBodyBuilder.WHEEL_NAMES:
		var tire := car.get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire == null:
			continue
		tire.mesh = wheel_mesh(car.wheel_radius, width)
		tire.material_override = _tire
		# Built with the outside to the right.
		tire.transform = Transform3D(Basis(Vector3.UP, PI if wheel.ends_with("L") else 0.0), Vector3.ZERO)
		tire.set_instance_shader_parameter("rim_color", color)
		var hub := car.get_node_or_null("Wheels/%s/Spoke" % wheel) as Node3D
		if hub != null:
			hub.visible = false


# --- Materials -----------------------------------------------------------------

## For everything but shell and wheels: coated, or bare where the colour's alpha
## is 0.
static func metal() -> ShaderMaterial:
	if _metal == null:
		_metal = ShaderMaterial.new()
		_metal.shader = FRAME_SHADER
		_metal.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _metal


# --- Chassis and engine ----------------------------------------------------------

## The frame and the engine.
static func frame_mesh(color: Color) -> ArrayMesh:
	if _frames.has(color):
		return _frames[color]
	var parts := CarParts.new()
	var st := parts.dark
	for side: float in [-1.0, 1.0]:
		var low := func(z: float) -> Vector3: return Vector3(side * 0.42, -1.02, z)
		var high := func(z: float) -> Vector3: return Vector3(side * 0.56, -0.66, z)
		parts.pipe(st, [Vector3(side * 0.42, -0.78, -2.5), low.call(-1.5), low.call(1.5), Vector3(side * 0.42, -0.78, 2.5)], 0.038, color, 10)
		parts.pipe(st, [Vector3(side * 0.5, -0.64, -2.55), high.call(-1.8), high.call(1.8), Vector3(side * 0.5, -0.64, 2.55)], 0.038, color, 10)
		for i in 7:
			var z := -1.5 + i * 0.5
			parts.tube(st, low.call(z), high.call(z), 0.022, color)
			if i < 6:
				parts.tube(st, low.call(z) if i % 2 == 0 else high.call(z), high.call(z + 0.5) if i % 2 == 0 else low.call(z + 0.5), 0.022, color)
		for end: float in [-1.0, 1.0]:
			# Towers for the two shocks of each wheel.
			for fore: float in [-1.0, 1.0]:
				parts.tube(st, Vector3(side * 0.56, -0.66, end * 1.825 + fore * 0.3), MonsterGear.shock_top(side, end, fore), 0.034, color, 10)
			parts.tube(st, MonsterGear.shock_top(side, end, -1.0) + Vector3(0.0, 0.0, -0.06), MonsterGear.shock_top(side, end, 1.0) + Vector3(0.0, 0.0, 0.06), 0.034, color, 10)
			parts.tube(st, Vector3(side * 0.42, -0.78, end * 2.5), Vector3(side * 0.5, -0.64, end * 2.55), 0.03, color)
	for z: float in [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5]:
		var ends := absf(z) > 2.0
		parts.tube(st, Vector3(-0.42, -0.78 if ends else -1.02, z), Vector3(0.42, -0.78 if ends else -1.02, z), 0.034, color, 10)
		parts.tube(st, Vector3(-0.55, -0.65, z), Vector3(0.55, -0.65, z), 0.03, color, 10)
	for end: float in [-1.0, 1.0]:
		parts.tube(st, MonsterGear.shock_top(-1.0, end, 1.0), MonsterGear.shock_top(1.0, end, 1.0), 0.03, color, 10)
	# Transfer case, and the belly pan under it.
	var cast := Color(0.32, 0.33, 0.34)
	parts.box(st, Vector3(0.34, 0.34, 0.42), Vector3(0.0, -0.86, 0.1), cast)
	parts.cylinder_z(st, 0.1, 0.75, Vector3(0.0, -0.88, 0.1), cast * 0.8)
	_add_engine(parts, st)
	st.index()
	var mesh := st.commit()
	_frames[color] = mesh
	return mesh


## Big block amidships, blower on top, butterflies on that, and a pipe to every
## cylinder.
static func _add_engine(parts: CarParts, st: SurfaceTool) -> void:
	var at := Vector3(0.0, 0.42, 1.2)  # the bed is 0.86 m deep
	var iron := Color(0.06, 0.06, 0.065)
	var polished := Color(0.80, 0.81, 0.82, 0.0)
	parts.box(st, Vector3(0.5, 0.5, 0.78), at + Vector3(0.0, 0.0, 0.0), iron)
	for side: float in [-1.0, 1.0]:
		var lean := Basis(Vector3.BACK, -side * 0.75)
		parts.box(st, Vector3(0.24, 0.26, 0.76), at + Vector3(side * 0.27, 0.26, 0.0), iron, lean)
		parts.box(st, Vector3(0.17, 0.09, 0.72), at + Vector3(side * 0.40, 0.40, 0.0), polished, lean)
		for i in 4:
			var z: float = at.z - 0.28 + i * 0.187
			# Zoomies: out of the head, up, back and over the side of the bed.
			parts.pipe(st, [Vector3(side * 0.40, 0.62, z), Vector3(side * 0.58, 0.66, z + 0.02), Vector3(side * 0.76, 0.80, z + 0.07), Vector3(side * 0.98, 1.02, z + 0.14), Vector3(side * 1.14, 1.20, z + 0.19)], 0.034, polished * Color(0.9, 0.78, 0.62), 10)
	# Manifold, blower with its ribs, injector hat.
	parts.box(st, Vector3(0.34, 0.12, 0.66), at + Vector3(0.0, 0.42, 0.0), cast_alloy())
	parts.box(st, Vector3(0.38, 0.24, 0.56), at + Vector3(0.0, 0.60, 0.0), polished)
	for i in 9:
		parts.box(st, Vector3(0.42, 0.25, 0.014), at + Vector3(0.0, 0.60, -0.24 + i * 0.06), polished)
	parts.box(st, Vector3(0.30, 0.05, 0.50), at + Vector3(0.0, 0.745, 0.0), polished)
	parts.box(st, Vector3(0.44, 0.20, 0.34), at + Vector3(0.0, 0.87, -0.03), iron)
	for i in 3:
		parts.cylinder_z(st, 0.058, 0.03, at + Vector3(-0.135 + i * 0.135, 0.875, -0.205), Color(0.75, 0.08, 0.04))
	# Drive belt and its pulleys.
	parts.box(st, Vector3(0.09, 0.56, 0.055), at + Vector3(0.0, 0.32, -0.44), Color(0.015, 0.015, 0.015))
	parts.cylinder_z(st, 0.085, 0.07, at + Vector3(0.0, 0.60, -0.44), polished)
	parts.cylinder_z(st, 0.10, 0.07, at + Vector3(0.0, 0.05, -0.44), polished)


static func cast_alloy() -> Color:
	return Color(0.42, 0.43, 0.44)


# --- Wheels ----------------------------------------------------------------------

## A 66-inch tire cut for dirt, on a deep wheel with the planetary hub standing
## out of it. Axis X, outside at +X.
static func wheel_mesh(radius: float, width: float) -> ArrayMesh:
	var key := Vector2(radius, width)
	if _wheels.has(key):
		return _wheels[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := width * 0.5
	var rim := radius * 0.395
	var rubber := Color(0.0, 0.0, 0.0, 0.0)
	# Inside bead to outside bead: [x, radius].
	_lathe(st, [[-w * 0.72, rim], [-w * 0.86, rim * 1.12], [-w * 0.99, radius * 0.66], [-w * 1.0, radius * 0.78], [-w * 0.95, radius * 0.875], [-w * 0.8, radius * 0.918],
		[-w * 0.4, radius * 0.928], [w * 0.4, radius * 0.928], [w * 0.8, radius * 0.918], [w * 0.95, radius * 0.875], [w * 1.0, radius * 0.78], [w * 0.99, radius * 0.66], [w * 0.86, rim * 1.12], [w * 0.72, rim]], rubber, 56)
	const LUGS := 19
	for side: float in [-1.0, 1.0]:
		for i in LUGS:
			_add_lug(st, side, TAU * (i + (0.5 if side > 0.0 else 0.0)) / LUGS, radius, w)
	var painted := Color(0.0, 0.0, 0.0, 1.0)
	var polished := Color(0.0, 1.0, 0.0, 1.0)
	# Lip and barrel, then the centre with its ring of bolts.
	_lathe(st, [[w * 0.72, rim * 1.06], [w * 0.80, rim * 1.05], [w * 0.80, rim * 0.99], [w * 0.70, rim * 0.95], [w * 0.28, rim * 0.91], [w * 0.20, rim * 0.86]], polished, 48)
	_lathe(st, [[w * 0.20, rim * 0.86], [w * 0.24, rim * 0.78], [w * 0.34, rim * 0.60], [w * 0.34, rim * 0.52]], painted, 48)
	# Planetary hub.
	_lathe(st, [[w * 0.34, rim * 0.54], [w * 0.64, rim * 0.50], [w * 0.66, rim * 0.56], [w * 0.74, rim * 0.56], [w * 0.76, rim * 0.50], [w * 0.80, rim * 0.30], [w * 0.92, rim * 0.28], [w * 0.94, rim * 0.22], [w * 0.94, 0.0]], polished, 32)
	# Seen from the chassis: the back of it.
	_lathe(st, [[w * 0.10, 0.0], [w * 0.10, rim * 0.88], [-w * 0.66, rim * 0.94], [-w * 0.72, rim * 1.05]], painted, 32)
	var bolt := CylinderMesh.new()
	bolt.top_radius = 0.016
	bolt.bottom_radius = 0.016
	bolt.height = 0.035
	bolt.radial_segments = 6
	bolt.rings = 1
	for ring: Array in [[12, rim * 0.69, w * 0.30], [10, rim * 0.50, w * 0.75], [20, rim * 0.97, w * 0.80]]:
		for i in ring[0]:
			var turn: float = TAU * i / ring[0]
			_add(st, bolt, Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(ring[2], cos(turn) * ring[1], sin(turn) * ring[1])), polished)
	st.index()
	st.generate_tangents()
	st.optimize_indices_for_cache()
	_wheels[key] = st.commit()
	return _wheels[key]


## Turns a line of [x, radius] round the X axis. Every stretch has its own
## normals across, so edges stay crisp; round and round it's smooth.
static func _lathe(st: SurfaceTool, line: Array, color: Color, segments: int) -> void:
	for j in line.size() - 1:
		var p := Vector2(line[j][0], line[j][1])
		var q := Vector2(line[j + 1][0], line[j + 1][1])
		var slope := Vector2(-(q - p).y, (q - p).x).normalized()  # left of the way along: outward
		for i in segments:
			var a := TAU * i / segments
			var b := TAU * (i + 1) / segments
			for corner: Array in [[p, a], [q, a], [p, b], [q, a], [q, b], [p, b]]:
				var at: Vector2 = corner[0]
				var turn: float = corner[1]
				st.set_color(color)
				st.set_uv(Vector2(turn / TAU, at.x))
				st.set_normal(Vector3(slope.x, cos(turn) * slope.y, sin(turn) * slope.y))
				st.add_vertex(Vector3(at.x, cos(turn) * at.y, sin(turn) * at.y))


## One bar of the chevrons: from beside the middle, sweeping back to the
## shoulder and down it.
static func _add_lug(st: SurfaceTool, side: float, turn: float, radius: float, w: float) -> void:
	# [x, top, foot, how far round, half its width]
	const PATH := [[0.03, 1.0, 0.92, 0.0, 0.040], [0.35, 1.0, 0.92, 0.10, 0.043], [0.68, 0.995, 0.91, 0.19, 0.048], [0.90, 0.965, 0.86, 0.235, 0.050], [1.035, 0.88, 0.80, 0.25, 0.046], [1.04, 0.80, 0.77, 0.25, 0.036]]
	var point := func(x: float, r: float, angle: float) -> Vector3:
		return Vector3(side * x * w, cos(angle) * r * radius, sin(angle) * r * radius)
	var rows := []
	for stop: Array in PATH:
		var middle: float = turn + stop[3]
		var half: float = stop[4] / radius
		rows.append([point.call(stop[0] * 0.985, stop[2], middle - half * 1.35), point.call(stop[0], stop[1], middle - half), point.call(stop[0], stop[1], middle + half), point.call(stop[0] * 0.985, stop[2], middle + half * 1.35)])
	for i in rows.size() - 1:
		var inside: Vector3 = (rows[i][0] + rows[i][3] + rows[i + 1][0] + rows[i + 1][3]) * 0.25
		for face in 3:
			_quad(st, [rows[i][face], rows[i + 1][face], rows[i + 1][face + 1], rows[i][face + 1]], inside, radius)
	_quad(st, rows[0], (rows[1][0] + rows[1][3]) * 0.5, radius)


## A flat face that looks away from `inside`.
static func _quad(st: SurfaceTool, corners: Array, inside: Vector3, radius: float) -> void:
	var normal: Vector3 = (corners[2] - corners[0]).cross(corners[3] - corners[1]).normalized()
	var order := [0, 2, 1, 0, 3, 2]
	if normal.dot((corners[0] + corners[2]) * 0.5 - inside) < 0.0:
		normal = -normal
		order = [0, 1, 2, 0, 2, 3]
	for index: int in order:
		var at: Vector3 = corners[index]
		st.set_color(Color(smoothstep(0.90, 0.99, Vector2(at.y, at.z).length() / radius), 0.0, 0.0, 0.0))
		st.set_uv(Vector2(at.x, at.y))
		st.set_normal(normal)
		st.add_vertex(at)


static func _add(st: SurfaceTool, mesh: Mesh, at: Transform3D, color: Color) -> void:
	var arrays := mesh.surface_get_arrays(0)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		st.set_color(color)
		st.set_uv(Vector2.ZERO)
		st.set_normal(at.basis * arrays[Mesh.ARRAY_NORMAL][index])
		st.add_vertex(at * arrays[Mesh.ARRAY_VERTEX][index])
