# SPDX-License-Identifier: GPL-3.0-or-later
# Builds a junk car's visual body procedurally: one of several body styles
# shaped from a dense box (so DamageVisuals can still crush it), mismatched
# panels in primer and rust, bumpers, lights and a painted number.
#
# Styles are cosmetic only: every car keeps the same colliders and physics,
# so nobody gets an advantage from the look they pick.
class_name CarBodyBuilder
extends RefCounted

enum Style { SEDAN, COUPE, WAGON, HATCH, VAN, MUSCLE }

const STYLE_NAMES := ["Sedan", "Coupe", "Wagon", "Hatch", "Van", "Muscle"]

## Body box, matching the sedan's lower collider.
const BODY_SIZE := Vector3(2.0, 0.7, 5.4)
const SUBDIVIDE := Vector3i(8, 3, 18)

## Per style: hood drop and length, trunk drop and length (m), cabin
## [length, z offset, height, windshield rake, rear rake, roof inset].
const STYLES := {
	Style.SEDAN: {"hood": [0.14, 1.6], "trunk": [0.10, 1.1], "cabin": [2.5, 0.3, 0.62, 0.55, 0.45, 0.16]},
	Style.COUPE: {"hood": [0.18, 1.9], "trunk": [0.12, 1.0], "cabin": [2.1, 0.55, 0.52, 0.75, 0.8, 0.2]},
	Style.WAGON: {"hood": [0.14, 1.5], "trunk": [0.0, 0.0], "cabin": [3.5, 0.75, 0.64, 0.55, 0.08, 0.14]},
	Style.HATCH: {"hood": [0.16, 1.3], "trunk": [0.04, 0.4], "cabin": [3.0, 0.9, 0.66, 0.6, 0.55, 0.16]},
	Style.VAN: {"hood": [0.05, 0.9], "trunk": [0.0, 0.0], "cabin": [4.2, 0.45, 0.95, 0.9, 0.05, 0.1]},
	Style.MUSCLE: {"hood": [0.06, 2.0], "trunk": [0.08, 1.0], "cabin": [2.2, 0.6, 0.5, 0.7, 0.6, 0.2]},
}

## Vertex colours read by car_paint.gdshader: rgb tints the paint, alpha
## says what the surface is (1 paint, 0.66 primer, 0.33 rust, 0 opening).
const WINDOW_TINT := Color(0.06, 0.06, 0.07, 0.0)
## Panels: clean paint, primer, rusted through, sun-faded paint.
const PANEL_TINTS := [Color(1, 1, 1, 1), Color(0.55, 0.56, 0.58, 0.66), Color(1, 1, 1, 0.33), Color(1.2, 1.17, 1.1, 1)]
## The visible body reaches down to rocker height, below the collider box
## (which stays the same so every style handles alike).
const LOWER_EXTENSION := 0.23
## Gap between the tyre and its arch, metres.
const ARCH_CLEARANCE := 0.09
const PAINT_SHADER := preload("res://shaders/car_paint.gdshader")
const PAINT_SHADER_LITE := preload("res://shaders/car_paint_lite.gdshader")
const TIRE_SHADER := preload("res://shaders/car_tire.gdshader")
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]

static var _paint_material: ShaderMaterial
static var _tire_material: ShaderMaterial
static var _liner_material: StandardMaterial3D
static var _tire_meshes := {}


## Replaces the car's Body and Cabin meshes and adds details. Call before
## DamageVisuals is created so it picks up the dense meshes.
static func build(car: Node3D, style: int, number: int, seed_value: int) -> void:
	var params: Dictionary = STYLES.get(style, STYLES[Style.SEDAN])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	if body != null:
		body.mesh = _body_mesh(params, rng)
	if cabin != null:
		var c: Array = params.cabin
		cabin.mesh = _cabin_mesh(c[0], c[2], c[3], c[4], c[5])
		cabin.position = Vector3(0.0, BODY_SIZE.y * 0.5 + c[2] * 0.5 - 0.02, c[1])
		cabin.set_instance_shader_parameter("cabin_dims", Vector4(c[0], c[2], c[3], c[4]))
	var old := car.get_node_or_null("Details")
	if old != null:
		old.free()
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	_add_bumpers(details, rng)
	_add_lights(details)
	var arch := arch_for(car)
	for z in [arch.x, arch.y]:
		for side in [-1.0, 1.0]:
			_add_liner(details, Vector3(side, arch.z, z), arch.w)
	if body != null:
		body.set_instance_shader_parameter("arches", arch)
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.7))
		body.set_instance_shader_parameter("seed", rng.randf() * 10.0)
	if cabin != null:
		cabin.set_instance_shader_parameter("rust_amount", rng.randf_range(0.0, 0.5))
		cabin.set_instance_shader_parameter("seed", rng.randf() * 10.0)
	_add_numbers(details, number, params)
	if style == Style.MUSCLE:
		_add_box(details, Vector3(0.7, 0.12, 1.0), Vector3(0.0, BODY_SIZE.y * 0.5 + 0.02, -1.6), Color(0.08, 0.08, 0.08), 0.6)


## Dense box shaped into a body: rounded corners, sloped hood and trunk,
## random panels tinted via vertex colours.
static func _body_mesh(params: Dictionary, rng: RandomNumberGenerator, size := BODY_SIZE, bed_from := INF) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = size
	box.subdivide_width = SUBDIVIDE.x
	box.subdivide_height = SUBDIVIDE.y
	box.subdivide_depth = SUBDIVIDE.z
	var arrays := box.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var half := size * 0.5
	var hood: Array = params.hood
	var trunk: Array = params.trunk
	# Panel layout along the car (front is -Z): hood, front doors, rear doors,
	# trunk; each gets a tint, most of them clean.
	var panel_tints: Array = []
	for i in 5:
		panel_tints.append(PANEL_TINTS[0] if rng.randf() < 0.6 else PANEL_TINTS[rng.randi_range(1, PANEL_TINTS.size() - 1)])
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	for i in vertices.size():
		var v := vertices[i]
		var top := (v.y - (-half.y)) / size.y  # 0 at the sill, 1 on top
		v.y -= LOWER_EXTENSION * (1.0 - top)
		# Hood and trunk slope down toward the ends, on the top surface only.
		var from_front := v.z + half.z
		var from_rear := half.z - v.z
		if hood[1] > 0.0 and from_front < hood[1]:
			v.y -= hood[0] * (1.0 - from_front / hood[1]) * top
		if trunk[1] > 0.0 and from_rear < trunk[1]:
			v.y -= trunk[0] * (1.0 - from_rear / trunk[1]) * top
		# Round the four vertical corners and tuck the sills in a little.
		var end := maxf(0.0, (absf(v.z) - (half.z - 0.45)) / 0.45)
		v.x *= 1.0 - 0.12 * end * end - 0.07 * (1.0 - top) * (1.0 - top)
		vertices[i] = v
		var panel := clampi(int((v.z + half.z) / size.z * 5.0), 0, 4)
		colors[i] = panel_tints[panel]
		# Pickup bed floor: black liner, flat like primer.
		if v.z > bed_from and top > 0.99 and absf(v.x) < half.x - 0.05:
			colors[i] = Color(0.25, 0.25, 0.26, 0.66)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	return _with_normals(arrays)


## Greenhouse: a dense box narrowed at the roof and raked front and back.
static func _cabin_mesh(length: float, height: float, front_rake: float, rear_rake: float, roof_inset: float) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = Vector3(1.76, height, length)
	box.subdivide_width = 4
	box.subdivide_height = 4
	box.subdivide_depth = 8
	var arrays := box.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# Derby cars run without glass: painted pillars and roof, dark openings.
	var colors := PackedColorArray()
	colors.resize(vertices.size())
	for i in vertices.size():
		var v := vertices[i]
		var top := (v.y + height * 0.5) / height
		colors[i] = WINDOW_TINT if top > 0.1 and top < 0.9 else PANEL_TINTS[0]
		v.x *= 1.0 - roof_inset * top
		if v.z < 0.0:
			v.z += front_rake * top * (-v.z / (length * 0.5))
		else:
			v.z -= rear_rake * top * (v.z / (length * 0.5))
		vertices[i] = v
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	return _with_normals(arrays)


## Recomputes normals after the vertices were moved (the box's own normals
## would light a sloped hood as if it were flat).
static func _with_normals(arrays: Array) -> ArrayMesh:
	arrays[Mesh.ARRAY_NORMAL] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _add_bumpers(parent: Node3D, rng: RandomNumberGenerator) -> void:
	# Half the junkers still wear their chrome; the rest are painted black.
	var chrome := rng.randf() < 0.5
	var shade := rng.randf_range(0.04, 0.1)
	var color := Color(0.62, 0.62, 0.63) if chrome else Color(shade, shade, shade * 1.05)
	var y := -BODY_SIZE.y * 0.5 - LOWER_EXTENSION + 0.2
	for z in [-BODY_SIZE.z * 0.5 - 0.05, BODY_SIZE.z * 0.5 + 0.05]:
		var bumper := _add_box(parent, Vector3(BODY_SIZE.x * 0.94, 0.2, 0.14), Vector3(0.0, y, z), color, 0.22 if chrome else 0.6)
		if chrome:
			(bumper.material_override as StandardMaterial3D).metallic = 1.0


static func _add_lights(parent: Node3D) -> void:
	var y := 0.08
	for side in [-1.0, 1.0]:
		_add_box(parent, Vector3(0.34, 0.14, 0.04), Vector3(side * 0.68, y, -BODY_SIZE.z * 0.5 - 0.005),
			Color(1.0, 0.95, 0.8), 0.2, Color(1.0, 0.92, 0.75) * 1.5)
		_add_box(parent, Vector3(0.3, 0.12, 0.04), Vector3(side * 0.7, y, BODY_SIZE.z * 0.5 + 0.005),
			Color(0.6, 0.05, 0.04), 0.3, Color(0.9, 0.05, 0.03) * 0.8)


## Spray-painted number on both doors and the roof.
static func _add_numbers(parent: Node3D, number: int, params: Dictionary) -> void:
	var text := str(clampi(number, 0, 99))
	for side in [-1.0, 1.0]:
		var label := _number_label(text)
		label.position = Vector3(side * (BODY_SIZE.x * 0.5 + 0.012), 0.02, 0.15)
		label.rotation = Vector3(0.0, side * PI * 0.5, 0.0)
		parent.add_child(label)
	var cabin: Array = params.cabin
	var roof := _number_label(text)
	roof.position = Vector3(0.0, BODY_SIZE.y * 0.5 + cabin[2] + 0.0, cabin[1])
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


static func _add_box(parent: Node3D, size: Vector3, position: Vector3, color: Color, roughness: float, emission := Color.BLACK) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if emission != Color.BLACK:
		material.emission_enabled = true
		material.emission = emission
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	parent.add_child(instance)
	return instance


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


## Dark inner wheel well behind an arch, so the cut-out shows a well rather
## than the far side of the car.
static func _add_liner(parent: Node3D, at: Vector3, radius: float) -> void:
	if _liner_material == null:
		_liner_material = StandardMaterial3D.new()
		_liner_material.albedo_color = Color(0.015, 0.014, 0.013)
		_liner_material.roughness = 0.95
		_liner_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner := 0.42
	var outer := BODY_SIZE.x * 0.5 - 0.01
	var steps := 12
	for i in steps:
		var a0 := lerpf(-0.25, PI + 0.25, float(i) / steps)
		var a1 := lerpf(-0.25, PI + 0.25, float(i + 1) / steps)
		var p0 := Vector3(0.0, sin(a0) * radius, cos(a0) * radius)
		var p1 := Vector3(0.0, sin(a1) * radius, cos(a1) * radius)
		for v in [p0 + Vector3.RIGHT * inner, p1 + Vector3.RIGHT * inner, p0 + Vector3.RIGHT * outer,
				p1 + Vector3.RIGHT * inner, p1 + Vector3.RIGHT * outer, p0 + Vector3.RIGHT * outer]:
			st.add_vertex(Vector3(v.x * signf(at.x), v.y, v.z))
	st.generate_normals()
	var liner := MeshInstance3D.new()
	liner.mesh = st.commit()
	liner.material_override = _liner_material
	liner.position = Vector3(0.0, at.y, at.z)
	liner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(liner)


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


## The tow truck: hood, cab, an open bed with side walls and a tailgate.
## Matches pickup.tscn's colliders the way build() matches the sedan's.
static func build_pickup(car: Node3D, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var size := Vector3(2.05, 0.8, 5.9)
	var bed_from := 0.4
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	if body != null:
		var clean := {"hood": [0.1, 1.7], "trunk": [0.0, 0.0]}
		var old_rng := RandomNumberGenerator.new()
		old_rng.seed = 1  # mostly clean panels: the organisers' truck
		body.mesh = _body_mesh(clean, old_rng, size, bed_from)
	if cabin != null:
		cabin.mesh = _cabin_mesh(1.86, 0.83, 0.38, 0.03, 0.1)
		cabin.set_surface_override_material(0, null)
		cabin.set_instance_shader_parameter("cabin_dims", Vector4(1.86, 0.83, 0.38, 0.03))
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	var top := size.y * 0.5
	var bed_length := size.z * 0.5 - bed_from
	for side in [-1.0, 1.0]:
		_add_bed_panel(details, Vector3(0.07, 0.45, bed_length), Vector3(side * (size.x * 0.5 - 0.05), top + 0.22, bed_from + bed_length * 0.5))
	_add_bed_panel(details, Vector3(size.x - 0.05, 0.45, 0.07), Vector3(0.0, top + 0.22, size.z * 0.5 - 0.04))
	_add_bed_panel(details, Vector3(size.x - 0.05, 0.3, 0.06), Vector3(0.0, top + 0.15, bed_from + 0.03))
	var chrome := Color(0.62, 0.62, 0.63)
	for z in [-size.z * 0.5 - 0.05, size.z * 0.5 + 0.05]:
		var bumper := _add_box(details, Vector3(size.x * 0.96, 0.22, 0.15), Vector3(0.0, -size.y * 0.5 - LOWER_EXTENSION + 0.22, z), chrome, 0.2)
		(bumper.material_override as StandardMaterial3D).metallic = 1.0
	for side in [-1.0, 1.0]:
		_add_box(details, Vector3(0.36, 0.16, 0.04), Vector3(side * 0.7, 0.12, -size.z * 0.5 - 0.005),
			Color(1.0, 0.95, 0.8), 0.2, Color(1.0, 0.92, 0.75) * 1.5)
		_add_box(details, Vector3(0.14, 0.32, 0.04), Vector3(side * 0.94, 0.25, size.z * 0.5 + 0.005),
			Color(0.6, 0.05, 0.04), 0.3, Color(0.9, 0.05, 0.03) * 0.8)
		# Amber roof marker lights: it's a working truck.
		_add_box(details, Vector3(0.12, 0.05, 0.06), Vector3(side * 0.3, top + 0.83 + 0.03, -1.45),
			Color(1.0, 0.6, 0.1), 0.3, Color(1.0, 0.55, 0.1) * 2.0)
	var arch := arch_for(car)
	for z in [arch.x, arch.y]:
		for side in [-1.0, 1.0]:
			_add_liner(details, Vector3(side, arch.z, z), arch.w)
	if body != null:
		body.set_instance_shader_parameter("arches", arch)
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.3))


static func _add_bed_panel(parent: Node3D, size: Vector3, position: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var panel := MeshInstance3D.new()
	panel.name = "BedPanel"
	panel.mesh = mesh
	panel.material_override = paint_material()
	panel.position = position
	parent.add_child(panel)
