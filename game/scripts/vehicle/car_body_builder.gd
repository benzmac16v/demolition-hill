# SPDX-License-Identifier: GPL-3.0-or-later
# Builds a junk car's visual body: one of several body styles lofted from
# profile curves by CarShape (dense, so DamageVisuals can still crush it),
# mismatched panels in primer and rust, wrap-around bumpers, grille, lamps,
# mirrors and handles merged by CarParts, and a painted number. A hand-made
# model in res://assets/cars or user://cars replaces a style's generated
# body (see CarModels and docs/CAR_MODELS.md).
#
# Styles are cosmetic only: every car keeps the same colliders and physics,
# so nobody gets an advantage from the look they pick.
class_name CarBodyBuilder
extends RefCounted

enum Style { SEDAN, COUPE, WAGON, HATCH, VAN, MUSCLE }

const STYLE_NAMES := ["Sedan", "Coupe", "Wagon", "Hatch", "Van", "Muscle"]

## The sedan's lower collider; the generated bodies are built around it.
const BODY_SIZE := Vector3(2.0, 0.7, 5.4)
const BOTTOM := [[-2.72, -0.3], [-2.45, -0.45], [-1.9, -0.54], [1.9, -0.54], [2.45, -0.45], [2.72, -0.32]]

## Per style: centreline `top` curve of hood, deck and trunk ([z, y], front
## is -Z), the cabin, door seams as fractions of the cabin's base length
## [front door front, B seam (<0 none), last door rear], whether it has a
## trunk lid, lamp and grille types. Shared shape values are in COMMON.
const COMMON := {
	"length": 5.44, "half_width": 0.99, "bottom": BOTTOM, "plan_radius": 0.18,
	"shoulder": 0.07, "crown": 0.03, "tumble": 0.045, "tuck": 0.07, "flare": 0.022,
}
const STYLES := {
	Style.SEDAN: {
		"top": [[-2.72, 0.2], [-2.55, 0.24], [-1.9, 0.27], [-1.05, 0.31], [-0.95, 0.35], [1.55, 0.35], [1.65, 0.33], [2.5, 0.31], [2.72, 0.26]],
		"cabin": {"length": 2.5, "z": 0.3, "height": 0.62, "front_rake": 0.55, "rear_rake": 0.45, "roof_inset": 0.16},
		"doors": [0.02, 0.5, 0.93], "trunk": true, "lights": "round2", "grille": "bars",
	},
	Style.COUPE: {
		"top": [[-2.72, 0.19], [-2.5, 0.23], [-1.5, 0.27], [-0.75, 0.31], [-0.65, 0.35], [1.65, 0.35], [1.75, 0.32], [2.55, 0.3], [2.72, 0.25]],
		"cabin": {"length": 2.3, "z": 0.5, "height": 0.56, "front_rake": 0.7, "rear_rake": 0.75, "roof_inset": 0.2},
		"doors": [0.02, -1.0, 0.72], "trunk": true, "lights": "round1", "grille": "mesh",
	},
	Style.WAGON: {
		"top": [[-2.72, 0.2], [-2.55, 0.24], [-1.9, 0.27], [-1.1, 0.31], [-1.0, 0.35], [2.55, 0.35], [2.72, 0.32]],
		"cabin": {"length": 3.5, "z": 0.75, "height": 0.64, "front_rake": 0.55, "rear_rake": 0.08, "roof_inset": 0.14},
		"doors": [0.02, 0.36, 0.66], "trunk": false, "lights": "rect", "grille": "bars",
	},
	Style.HATCH: {
		"top": [[-2.72, 0.2], [-2.5, 0.24], [-1.4, 0.28], [-0.7, 0.31], [-0.6, 0.35], [2.4, 0.35], [2.72, 0.31]],
		"cabin": {"length": 3.0, "z": 0.9, "height": 0.66, "front_rake": 0.6, "rear_rake": 0.55, "roof_inset": 0.16},
		"doors": [0.02, -1.0, 0.55], "trunk": false, "lights": "rect", "grille": "slots",
	},
	Style.VAN: {
		"top": [[-2.72, 0.22], [-2.5, 0.27], [-1.75, 0.32], [-1.65, 0.35], [2.72, 0.35]],
		"cabin": {"length": 4.2, "z": 0.45, "height": 0.95, "front_rake": 0.9, "rear_rake": 0.05, "roof_inset": 0.1},
		"doors": [0.02, -1.0, 0.28], "trunk": false, "lights": "round1", "grille": "bars",
	},
	Style.MUSCLE: {
		"top": [[-2.72, 0.18], [-2.5, 0.23], [-1.3, 0.28], [-0.6, 0.31], [-0.5, 0.35], [1.7, 0.35], [1.8, 0.33], [2.6, 0.33], [2.72, 0.3]],
		"cabin": {"length": 2.2, "z": 0.6, "height": 0.5, "front_rake": 0.7, "rear_rake": 0.6, "roof_inset": 0.2},
		"doors": [0.02, -1.0, 0.75], "trunk": true, "lights": "round1", "grille": "mesh", "flare": 0.04, "scoop": true,
	},
}
## The tow truck: tall flat hood, cab, and a long flat deck under the bed.
const PICKUP := {
	"length": 5.9, "half_width": 1.02, "plan_radius": 0.16, "shoulder": 0.06, "crown": 0.02,
	"tumble": 0.03, "tuck": 0.06, "flare": 0.03,
	"top": [[-2.95, 0.28], [-2.8, 0.33], [-1.7, 0.38], [-1.55, 0.4], [2.95, 0.4]],
	"bottom": [[-2.95, -0.33], [-2.6, -0.5], [-2.1, -0.6], [2.1, -0.6], [2.6, -0.5], [2.95, -0.35]],
	"cabin": {"length": 1.86, "z": -0.6, "height": 0.83, "front_rake": 0.38, "rear_rake": 0.03, "roof_inset": 0.1, "half_width": 0.95},
	"doors": [0.03, -1.0, 0.92], "trunk": false, "lights": "rect", "grille": "bars",
}

## Vertex colours read by car_paint.gdshader: rgb tints the paint, alpha
## says what the surface is (1 paint, 0.66 primer, 0.33 rust, 0 opening).
const WINDOW_TINT := Color(0.06, 0.06, 0.07, 0.0)
## Panels: clean paint, primer, rusted through, sun-faded paint.
const PANEL_TINTS := [Color(1, 1, 1, 1), Color(0.55, 0.56, 0.58, 0.66), Color(1, 1, 1, 0.33), Color(1.2, 1.17, 1.1, 1)]
## Gap between the tyre and its arch, metres.
const ARCH_CLEARANCE := 0.09
const PAINT_SHADER := preload("res://shaders/car_paint.gdshader")
const PAINT_SHADER_LITE := preload("res://shaders/car_paint_lite.gdshader")
const TIRE_SHADER := preload("res://shaders/car_tire.gdshader")
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]
const CHROME := Color(0.78, 0.78, 0.8)

static var _paint_material: ShaderMaterial
static var _tire_material: ShaderMaterial
static var _tire_meshes := {}


## A style's full profile: COMMON overlaid with the style's own values.
static func profile(style: int) -> Dictionary:
	var p := COMMON.duplicate()
	p.merge(STYLES.get(style, STYLES[Style.SEDAN]), true)
	# The greenhouse starts just inside the body's shoulders.
	var cabin: Dictionary = p.cabin.duplicate()
	cabin.half_width = cabin.get("half_width", p.half_width - 0.07)
	p.cabin = cabin
	return p


## Generated body mesh for a style; `rng` picks the mismatched panels
## (pass null for clean paint all over).
static func body_mesh(p: Dictionary, rng: RandomNumberGenerator, arch := Vector4.ZERO, bed_from := INF) -> ArrayMesh:
	var tints: Array = []
	for i in 5:
		var clean := rng == null or rng.randf() < 0.6
		tints.append(PANEL_TINTS[0] if clean else PANEL_TINTS[rng.randi_range(1, PANEL_TINTS.size() - 1)])
	return CarShape.body(p, arch, tints, bed_from)


## Where the cabin sits on a body of this profile (car local).
static func cabin_position(p: Dictionary) -> Vector3:
	var c: Dictionary = p.cabin
	var deck := CarShape._curve(p.top, c.z)
	return Vector3(0.0, deck + c.height * 0.5 - 0.02, c.z)


## Replaces the car's Body and Cabin meshes and adds details. Call before
## DamageVisuals is created so it picks up the dense meshes.
static func build(car: Node3D, style: int, number: int, seed_value: int) -> void:
	var p := profile(style)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	var old := car.get_node_or_null("Details")
	if old != null:
		old.free()
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	var arch := arch_for(car)
	var model := CarModels.find(STYLE_NAMES[clampi(style, 0, STYLE_NAMES.size() - 1)].to_lower())
	if not model.is_empty():
		_apply_model(model, body, cabin, details)
	else:
		if body != null:
			body.mesh = body_mesh(p, rng, arch)
			body.set_instance_shader_parameter("arches", arch)
			_set_seams(body, p)
		if cabin != null:
			_shape_cabin(cabin, p)
		var parts := CarParts.new()
		var pieces := _add_parts(parts, p, rng, arch)
		if p.get("scoop", false):
			parts.box(parts.dark, Vector3(0.7, 0.1, 1.0), Vector3(0.0, CarShape._curve(p.top, -1.6) + 0.04, -1.6), Color(0.05, 0.05, 0.05))
		parts.commit(details)
		_commit_pieces(details, pieces)
		_add_numbers(details, number, p)
	if body != null:
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.7))
		body.set_instance_shader_parameter("seed", rng.randf() * 10.0)
	if cabin != null:
		cabin.set_instance_shader_parameter("rust_amount", rng.randf_range(0.0, 0.5))
		cabin.set_instance_shader_parameter("seed", rng.randf() * 10.0)


## The tow truck: long hood, cab, an open bed with side walls and a
## tailgate. Matches pickup.tscn's colliders the way build() matches the
## sedan's.
static func build_pickup(car: Node3D, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var p := PICKUP
	var bed_from := 0.4
	var arch := arch_for(car)
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	if body != null:
		# The organisers' truck: clean paint all over.
		body.mesh = body_mesh(p, null, arch, bed_from)
		body.set_instance_shader_parameter("arches", arch)
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.3))
		_set_seams(body, p)
	if cabin != null:
		_shape_cabin(cabin, p)
		cabin.set_surface_override_material(0, null)
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	var top := 0.4
	var half_length: float = p.length * 0.5
	var bed_length := half_length - bed_from
	var wall_x: float = p.half_width - 0.06
	for side in [-1.0, 1.0]:
		_add_bed_panel(details, Vector3(0.07, 0.45, bed_length - 0.1), Vector3(side * wall_x, top + 0.22, bed_from + bed_length * 0.5 - 0.05))
	_add_bed_panel(details, Vector3(wall_x * 2.0 + 0.07, 0.45, 0.07), Vector3(0.0, top + 0.22, half_length - 0.12))
	_add_bed_panel(details, Vector3(wall_x * 2.0 + 0.07, 0.3, 0.06), Vector3(0.0, top + 0.15, bed_from + 0.03))
	var parts := CarParts.new()
	var pieces := _add_parts(parts, p, rng, arch, true)
	var c: Dictionary = p.cabin
	var roof_y: float = cabin_position(p).y + c.height * 0.5 + 0.03
	for x in [-0.45, -0.15, 0.15, 0.45]:
		# Amber roof marker lights: it's a working truck.
		parts.box(parts.lamps, Vector3(0.1, 0.045, 0.06), Vector3(x, roof_y, c.z - c.length * 0.5 + c.front_rake + 0.05), Color(1.0, 0.55, 0.1, 0.7))
	parts.commit(details)
	_commit_pieces(details, pieces)


## Cabin mesh and the shader's window layout for a profile.
static func _shape_cabin(cabin: MeshInstance3D, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	cabin.mesh = CarShape.cabin(c)
	cabin.position = cabin_position(p)
	cabin.set_instance_shader_parameter("cabin_dims", Vector4(c.length, c.height, c.front_rake, c.rear_rake))
	cabin.set_instance_shader_parameter("cabin_shape", Vector2(c.get("half_width", 0.88), c.roof_inset))


## Door, hood and trunk seams and side trim for car_paint.gdshader.
static func _set_seams(body: MeshInstance3D, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var doors: Array = p.doors
	var front_door: float = cowl + doors[0] * c.length
	var b_seam: float = cowl + doors[1] * c.length if doors[1] >= 0.0 else 99.0
	var rear_door: float = cowl + doors[2] * c.length
	var trunk: float = c.z + c.length * 0.5 + 0.08 if p.get("trunk", false) else 99.0
	body.set_instance_shader_parameter("seams", Vector4(front_door, b_seam, rear_door, cowl - 0.03))
	var trim_type := float(hash(body.get_parent().name) % 3)
	body.set_instance_shader_parameter("seams2", Vector4(trunk, -0.1, trim_type, p.half_width - 0.17))


## Bumpers, grille, lamps, mirrors, handles, exhaust and wheel-well liners.
## Returns the pieces that can work loose (see _piece and LooseParts).
static func _add_parts(parts: CarParts, p: Dictionary, rng: RandomNumberGenerator, arch: Vector4, truck := false) -> Dictionary:
	var pieces := {}
	var half_length: float = p.length * 0.5
	var half_width: float = p.half_width
	var radius: float = p.plan_radius
	var nose := -half_length
	var tail := half_length
	var front_top := CarShape._curve(p.top, nose) - radius * CarShape.TOP_ROUND
	var front_bottom := CarShape._curve(p.bottom, nose) + radius * CarShape.BOTTOM_ROUND
	var rear_top := CarShape._curve(p.top, tail) - radius * CarShape.TOP_ROUND
	var rear_bottom := CarShape._curve(p.bottom, tail) + radius * CarShape.BOTTOM_ROUND
	var face := half_width - radius
	# Half the junkers still wear their chrome; the rest are painted black.
	var chrome := truck or rng.randf() < 0.5
	var shade := rng.randf_range(0.04, 0.1)
	var bumper_color := CHROME if chrome else Color(shade, shade, shade * 1.05)
	var bumper_height := 0.19 if truck else 0.16
	# Bumpers hang off one end and then drop; which end is up to LooseParts.
	var bumper_span := half_width - 0.12
	var front_y := front_bottom - 0.03
	var front := _piece(pieces, "FrontBumper", Car.Zone.FRONT, Vector3(bumper_span, front_y, nose + 0.06), Vector3(-2.0 * bumper_span, 0.0, 0.0), Vector3.BACK, 50.0, 12.0, 1.0)
	var front_parts: CarParts = front.parts
	front_parts.bumper(front_parts.chrome if chrome else front_parts.dark, half_width - 0.02, nose - 0.04, 1.0, front_y, bumper_height, 0.12, 0.25, bumper_color)
	var rear_y := rear_bottom - 0.03
	var rear := _piece(pieces, "RearBumper", Car.Zone.REAR, Vector3(bumper_span, rear_y, tail - 0.06), Vector3(-2.0 * bumper_span, 0.0, 0.0), Vector3.BACK, 50.0, 12.0, 1.0)
	var rear_parts: CarParts = rear.parts
	rear_parts.bumper(rear_parts.chrome if chrome else rear_parts.dark, half_width - 0.02, tail + 0.04, -1.0, rear_y, bumper_height, 0.12, 0.25, bumper_color)
	# Front: headlamps either side of the grille.
	var lamp_y := (front_top + front_bottom) * 0.5 + 0.03
	var lights: String = p.lights
	var grille_half := face - 0.32
	var lens := Color(1.0, 0.95, 0.85, 0.55)
	for side in [-1.0, 1.0]:
		match lights:
			"round2":
				for x in [face - 0.11, face - 0.3]:
					_round_lamp(parts, Vector3(side * x, lamp_y, nose), 0.075, lens)
				grille_half = face - 0.42
			"round1":
				_round_lamp(parts, Vector3(side * (face - 0.16), lamp_y, nose), 0.1, lens)
			_:
				var at := Vector3(side * (face - 0.19), lamp_y, nose)
				parts.box(parts.lamps, Vector3(0.28, 0.12, 0.025), at + Vector3(0.0, 0.0, -0.015), lens)
				parts.box(parts.chrome, Vector3(0.31, 0.15, 0.015), at + Vector3(0.0, 0.0, -0.006), CHROME)
		# Amber turn lamps in the front bumper ends.
		front_parts.box(front_parts.lamps, Vector3(0.12, 0.05, 0.02), Vector3(side * (face - 0.1), front_bottom - 0.03, nose - 0.105), Color(1.0, 0.5, 0.08, 0.15))
	_grille(parts, p.grille, grille_half, lamp_y, minf(0.2, (front_top - front_bottom) * 0.55), nose)
	# Rear: tail lamps, reversing lamps, a blank plate.
	var tail_y := (rear_top + rear_bottom) * 0.5 + 0.03
	for side in [-1.0, 1.0]:
		if truck:
			parts.box(parts.lamps, Vector3(0.12, 0.3, 0.025), Vector3(side * (face + 0.05), CarShape._curve(p.top, tail) + 0.2, tail + 0.012), Color(0.8, 0.04, 0.03, 0.35))
		else:
			parts.box(parts.lamps, Vector3(0.34, 0.12, 0.025), Vector3(side * (face - 0.2), tail_y, tail + 0.012), Color(0.8, 0.04, 0.03, 0.35))
			parts.box(parts.lamps, Vector3(0.08, 0.12, 0.025), Vector3(side * (face - 0.42), tail_y, tail + 0.012), Color(0.95, 0.95, 0.9, 0.03))
	parts.box(parts.dark, Vector3(0.32, 0.16, 0.012), Vector3(0.0, rear_bottom + 0.1, tail + 0.008), Color(0.75, 0.74, 0.68))
	# Mirrors (driver's side; both on the truck) and door handles.
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var mirror_y := CarShape._curve(p.top, cowl) + 0.1
	for side in ([-1.0, 1.0] if truck else [-1.0]):
		# Mirrors swing down on their cable, then snap off.
		var zone := Car.Zone.LEFT if side < 0.0 else Car.Zone.RIGHT
		var mirror := _piece(pieces, "MirrorL" if side < 0.0 else "MirrorR", zone, Vector3(side * (half_width - 0.01), mirror_y, cowl + 0.25), Vector3(side * 0.12, 0.0, 0.0), Vector3.BACK, 70.0, 35.0, 1.75)
		var mirror_parts: CarParts = mirror.parts
		# One material per loose piece where it can be: each is a draw call.
		mirror_parts.box(mirror_parts.dark, Vector3(0.1, 0.025, 0.025), Vector3(side * (half_width + 0.03), mirror_y, cowl + 0.25), Color(0.32, 0.32, 0.33))
		mirror_parts.box(mirror_parts.dark, Vector3(0.05, 0.1, 0.14), Vector3(side * (half_width + 0.09), mirror_y + 0.02, cowl + 0.25), Color(0.04, 0.04, 0.04))
	var doors: Array = p.doors
	var handle_z: Array = [cowl + doors[2] * c.length - 0.15]
	if doors[1] >= 0.0:
		handle_z.append(cowl + doors[1] * c.length - 0.15)
	for z in handle_z:
		var y := CarShape._curve(p.top, z) - 0.13
		for side in [-1.0, 1.0]:
			parts.box(parts.chrome, Vector3(0.025, 0.028, 0.14), Vector3(side * (half_width * 0.993 + 0.008), y, z), CHROME)
	# Exhaust out the back: the tailpipe sags and drags, then falls off.
	var pipe_y := rear_bottom - 0.08
	var exhaust := _piece(pieces, "Exhaust", Car.Zone.REAR, Vector3(0.55, pipe_y, tail - 0.23), Vector3(0.0, 0.0, 0.3), Vector3.RIGHT, 62.0, 25.0, 1.0)
	var exhaust_parts: CarParts = exhaust.parts
	exhaust_parts.cylinder_z(exhaust_parts.dark, 0.035, 0.3, Vector3(0.55, pipe_y, tail - 0.08), Color(0.22, 0.16, 0.12), 10)
	# Dark wheel wells behind the arch cut-outs.
	if arch.w > 0.0:
		for z in [arch.x, arch.y]:
			for side in [-1.0, 1.0]:
				_liner(parts, side, arch.z, z, arch.w, half_width)
	return pieces


## A part that can work loose. `hinge` is where it stays attached when it
## first lets go and `reach` the offset from there to its free end (car
## space); it swings about `axis`. It dangles once its damage zone drops
## below `dangle_at` health and falls off below `drop_at`, swinging at most
## `max_angle` radians (less if the free end reaches the ground).
static func _piece(pieces: Dictionary, name: String, zone: int, hinge: Vector3, reach: Vector3, axis: Vector3, dangle_at: float, drop_at: float, max_angle: float) -> Dictionary:
	var piece := {
		"parts": CarParts.new(),
		"meta": {
			"zone": zone, "hinge": hinge, "reach": reach, "axis": axis,
			"dangle_at": dangle_at, "drop_at": drop_at, "max_angle": max_angle,
		},
	}
	pieces[name] = piece
	return piece


## Each loose piece becomes a Node3D under Details holding its own merged
## meshes, tagged with its hinge for LooseParts.
static func _commit_pieces(details: Node3D, pieces: Dictionary) -> void:
	for name in pieces:
		var piece: Dictionary = pieces[name]
		var node := Node3D.new()
		node.name = name
		details.add_child(node)
		(piece.parts as CarParts).commit(node)
		var meta: Dictionary = piece.meta
		for key in meta:
			node.set_meta("loose_" + key, meta[key])


static func _round_lamp(parts: CarParts, at: Vector3, radius: float, lens: Color) -> void:
	parts.cylinder_z(parts.dark, radius + 0.02, 0.012, at + Vector3(0.0, 0.0, -0.004), Color(0.03, 0.03, 0.03))
	parts.cylinder_z(parts.lamps, radius, 0.025, at + Vector3(0.0, 0.0, -0.014), lens)
	parts.ring_z(parts.chrome, radius, radius + 0.018, at + Vector3(0.0, 0.0, -0.02), CHROME)


static func _grille(parts: CarParts, kind: String, half_width: float, y: float, height: float, nose: float) -> void:
	var z := nose - 0.012
	match kind:
		"slots":
			for dy in [-0.045, 0.045]:
				parts.box(parts.dark, Vector3(half_width * 2.0, 0.05, 0.025), Vector3(0.0, y + dy, z), Color(0.02, 0.02, 0.02))
		_:
			parts.box(parts.dark, Vector3(half_width * 2.0, height, 0.025), Vector3(0.0, y, z), Color(0.02, 0.02, 0.02))
			# Chrome surround.
			for dy in [-height * 0.5, height * 0.5]:
				parts.box(parts.chrome, Vector3(half_width * 2.0 + 0.03, 0.018, 0.02), Vector3(0.0, y + dy, z - 0.012), CHROME)
			for dx in [-half_width, half_width]:
				parts.box(parts.chrome, Vector3(0.018, height, 0.02), Vector3(dx, y, z - 0.012), CHROME)
			if kind == "bars":
				for k in range(1, 4):
					parts.box(parts.chrome, Vector3(half_width * 2.0, 0.012, 0.015), Vector3(0.0, y - height * 0.5 + height * k / 4.0, z - 0.01), CHROME)
			else:
				for k in range(1, 10):
					parts.box(parts.dark, Vector3(0.01, height, 0.02), Vector3(-half_width + half_width * 2.0 * k / 10.0, y, z - 0.01), Color(0.06, 0.06, 0.06))


## Dark inner wheel well: a half tube facing the wheel, closed on the
## inboard side, so the arch cut-out shows a well instead of the far side.
static func _liner(parts: CarParts, side: float, y: float, z: float, radius: float, half_width: float) -> void:
	var inner := 0.42
	var outer := half_width - 0.01
	var steps := 12
	var color := Color(0.015, 0.014, 0.013)
	for i in steps:
		var a0 := lerpf(-0.25, PI + 0.25, float(i) / steps)
		var a1 := lerpf(-0.25, PI + 0.25, float(i + 1) / steps)
		var p0 := Vector3(0.0, y + sin(a0) * radius, z + cos(a0) * radius)
		var p1 := Vector3(0.0, y + sin(a1) * radius, z + cos(a1) * radius)
		var n0 := Vector3(0.0, -sin(a0), -cos(a0))
		var n1 := Vector3(0.0, -sin(a1), -cos(a1))
		var xi := Vector3(side * inner, 0.0, 0.0)
		var xo := Vector3(side * outer, 0.0, 0.0)
		parts._tri(parts.dark, [p0 + xi, p1 + xi, p0 + xo], [n0, n1, n0], color)
		parts._tri(parts.dark, [p1 + xi, p1 + xo, p0 + xo], [n1, n1, n0], color)
		# Inboard wall facing outward.
		var centre := Vector3(side * inner, y, z)
		var wall := Vector3(side, 0.0, 0.0)
		parts._tri(parts.dark, [centre, p0 + xi, p1 + xi], [wall, wall, wall], color)


## Spray-painted number on both doors and the roof.
static func _add_numbers(parent: Node3D, number: int, p: Dictionary) -> void:
	var text := str(clampi(number, 0, 99))
	var c: Dictionary = p.cabin
	var door_z: float = c.z - c.length * 0.5 + p.doors[2] * c.length * 0.5
	for side in [-1.0, 1.0]:
		var label := _number_label(text)
		label.position = Vector3(side * (p.half_width * 1.012 + 0.012), 0.02, door_z)
		label.rotation = Vector3(0.0, side * PI * 0.5, 0.0)
		parent.add_child(label)
	var roof := _number_label(text)
	roof.position = cabin_position(p) + Vector3(0.0, c.height * 0.5 + c.get("crown", 0.035) + 0.006, (c.rear_rake - c.front_rake) * 0.5)
	roof.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	roof.pixel_size = 0.006
	parent.add_child(roof)


static func _number_label(text: String) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 128
	label.outline_size = 24
	label.pixel_size = 0.0035
	label.modulate = Color(0.97, 0.95, 0.88)
	label.outline_modulate = Color(0.05, 0.05, 0.05)
	label.double_sided = false
	label.shaded = true
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return label


## Uses a hand-made model's meshes (already baked into car space).
static func _apply_model(model: Dictionary, body: MeshInstance3D, cabin: MeshInstance3D, details: Node3D) -> void:
	if body != null:
		body.mesh = model.body
		body.transform = Transform3D.IDENTITY
		body.set_instance_shader_parameter("arches", model.get("arches", Vector4.ZERO))
		body.set_instance_shader_parameter("seams", Vector4(99.0, 99.0, 99.0, 99.0))
		body.set_instance_shader_parameter("seams2", Vector4(99.0, -9.0, 0.0, 0.0))
	if cabin != null:
		if model.get("cabin") != null:
			cabin.mesh = model.cabin
			cabin.transform = Transform3D.IDENTITY
			cabin.set_surface_override_material(0, null)
		else:
			cabin.visible = false
		cabin.set_instance_shader_parameter("cabin_dims", Vector4.ZERO)
	for part in model.get("details", []):
		details.add_child((part as Node).duplicate())


## Wheel arches for car_paint.gdshader: front axle z, rear axle z, arch
## centre height and radius, from where the wheels hang on this vehicle.
static func arch_for(car: Node3D) -> Vector4:
	var vehicle := car as DHVehicle
	if vehicle == null:
		return Vector4.ZERO
	var front := vehicle.get_wheel_transform(0).origin
	var rear := vehicle.get_wheel_transform(2).origin
	# The transform is at full droop before the first tick; the car settles
	# about 8 cm onto its springs.
	return Vector4(front.z, rear.z, front.y + 0.08, vehicle.wheel_radius + ARCH_CLEARANCE)


## The paint material every car shares; looks differ by instance uniform.
## Settings turns this on for the Deck and Low presets (no clearcoat).
static var lite_paint := false


static func paint_material() -> ShaderMaterial:
	var shader := PAINT_SHADER_LITE if lite_paint else PAINT_SHADER
	if _paint_material != null and _paint_material.shader != shader:
		_paint_material = null
	if _paint_material == null:
		_paint_material = ShaderMaterial.new()
		_paint_material.shader = shader
		var textures := "res://assets/textures/"
		_paint_material.set_shader_parameter("rust_albedo", load(textures + "rust009/albedo.jpg"))
		_paint_material.set_shader_parameter("rust_normal", load(textures + "rust009/normal.jpg"))
		_paint_material.set_shader_parameter("rust_orh", load(textures + "rust009/orh.jpg"))
		_paint_material.set_shader_parameter("mud_albedo", load(textures + "ground103/albedo.jpg"))
		_paint_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _paint_material


## Swaps the scene's plain cylinders for tyres with sidewalls and tread on
## steel wheels (any vehicle with Wheels/<name>/Tire nodes).
static func dress_wheels(car: Node3D, rim_color: Color) -> void:
	if _tire_material == null:
		_tire_material = ShaderMaterial.new()
		_tire_material.shader = TIRE_SHADER
		_tire_material.set_shader_parameter("mud_albedo", load("res://assets/textures/ground103/albedo.jpg"))
	for wheel in WHEEL_NAMES:
		var tire := car.get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire == null:
			continue
		var radius := 0.36
		var width := 0.26
		if tire.mesh is CylinderMesh:
			radius = (tire.mesh as CylinderMesh).top_radius
			width = (tire.mesh as CylinderMesh).height
		tire.mesh = tire_mesh(radius, width)
		tire.transform = Transform3D.IDENTITY
		tire.material_override = _tire_material
		tire.set_instance_shader_parameter("rim_color", rim_color)
		var hub := car.get_node_or_null("Wheels/%s/Spoke" % wheel) as Node3D
		if hub != null:
			hub.visible = false


## A tyre turned on a lathe around X: rounded shoulders and bulging
## sidewalls (COLOR.r = 1 on the tread), with dished steel wheels on both
## faces (COLOR.a = 1). Cached by size.
static func tire_mesh(radius: float, width: float) -> ArrayMesh:
	var key := Vector2(radius, width)
	if _tire_meshes.has(key):
		return _tire_meshes[key]
	var w := width * 0.5
	var rim := radius * 0.62
	# Profile from the inner bead to the outer bead: [radius, x, tread].
	var profile := [
		[rim, -w * 0.86, 0.0], [radius * 0.8, -w * 1.02, 0.0], [radius * 0.94, -w * 0.97, 0.0],
		[radius * 0.995, -w * 0.78, 1.0], [radius, -w * 0.4, 1.0], [radius, w * 0.4, 1.0],
		[radius * 0.995, w * 0.78, 1.0], [radius * 0.94, w * 0.97, 0.0], [radius * 0.8, w * 1.02, 0.0],
		[rim, w * 0.86, 0.0],
	]
	var segments := 36
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		for j in profile.size() - 1:
			var p: Array = profile[j]
			var q: Array = profile[j + 1]
			var corners := [[p, a0, j], [q, a0, j + 1], [p, a1, j], [q, a0, j + 1], [q, a1, j + 1], [p, a1, j]]
			for c in corners:
				var prof: Array = c[0]
				var angle: float = c[1]
				st.set_color(Color(prof[2], 0.0, 0.0, 0.0))
				st.set_uv(Vector2(angle / TAU, float(c[2]) / (profile.size() - 1)))
				st.add_vertex(Vector3(prof[1], cos(angle) * prof[0], sin(angle) * prof[0]))
	# Steel wheels: a dish from the bead seat to the hub, on each side.
	var dish := [[rim, 0.86], [rim * 0.78, 0.72], [rim * 0.35, 0.78], [0.0, 0.8]]
	for side in [-1.0, 1.0]:
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			for j in dish.size() - 1:
				var p: Array = dish[j]
				var q: Array = dish[j + 1]
				# Clockwise seen from outside on both faces (Godot's front).
				var corners := [[p, a0], [q, a0], [p, a1], [q, a0], [q, a1], [p, a1]]
				if side < 0.0:
					corners = [[p, a0], [p, a1], [q, a0], [q, a0], [p, a1], [q, a1]]
				for c in corners:
					var d: Array = c[0]
					var angle: float = c[1]
					var y: float = cos(angle) * d[0]
					var z: float = sin(angle) * d[0]
					st.set_color(Color(0.0, 0.0, 0.0, 1.0))
					st.set_uv(Vector2(0.5 + y / (2.0 * rim), 0.5 + z / (2.0 * rim)))
					st.add_vertex(Vector3(side * w * d[1], y, z))
	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_tire_meshes[key] = mesh
	return mesh


static func _add_bed_panel(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var panel := MeshInstance3D.new()
	panel.name = "BedPanel%d" % parent.get_child_count()
	panel.mesh = mesh
	panel.material_override = paint_material()
	panel.position = position
	parent.add_child(panel)
