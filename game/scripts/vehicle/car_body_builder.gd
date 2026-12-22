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

## Window openings: dark interior seen through the missing glass.
const WINDOW_TINT := Color(0.06, 0.06, 0.07)
## Panel tints multiplied onto the paint: clean, primer, rust, faded.
const PANEL_TINTS := [Color(1, 1, 1), Color(0.55, 0.56, 0.58), Color(0.85, 0.5, 0.32), Color(1.25, 1.2, 1.1)]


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
	var old := car.get_node_or_null("Details")
	if old != null:
		old.free()
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	_add_bumpers(details, rng)
	_paint_hubs(car, rng)
	_add_lights(details)
	_add_numbers(details, number, params)
	if style == Style.MUSCLE:
		_add_box(details, Vector3(0.7, 0.12, 1.0), Vector3(0.0, BODY_SIZE.y * 0.5 + 0.02, -1.6), Color(0.08, 0.08, 0.08), 0.6)


## Dense box shaped into a body: rounded corners, sloped hood and trunk,
## random panels tinted via vertex colours.
static func _body_mesh(params: Dictionary, rng: RandomNumberGenerator) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = BODY_SIZE
	box.subdivide_width = SUBDIVIDE.x
	box.subdivide_height = SUBDIVIDE.y
	box.subdivide_depth = SUBDIVIDE.z
	var arrays := box.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var half := BODY_SIZE * 0.5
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
		var top := (v.y - (-half.y)) / BODY_SIZE.y  # 0 at the sill, 1 on top
		# Hood and trunk slope down toward the ends, on the top surface only.
		var from_front := v.z + half.z
		var from_rear := half.z - v.z
		if hood[1] > 0.0 and from_front < hood[1]:
			v.y -= hood[0] * (1.0 - from_front / hood[1]) * top
		if trunk[1] > 0.0 and from_rear < trunk[1]:
			v.y -= trunk[0] * (1.0 - from_rear / trunk[1]) * top
		# Round the four vertical corners and tuck the sills in a little.
		var end := maxf(0.0, (absf(v.z) - (half.z - 0.45)) / 0.45)
		v.x *= 1.0 - 0.12 * end * end - 0.04 * (1.0 - top)
		vertices[i] = v
		var panel := clampi(int((v.z + half.z) / BODY_SIZE.z * 5.0), 0, 4)
		colors[i] = panel_tints[panel]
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
	var shade := rng.randf_range(0.06, 0.2)
	var color := Color(shade, shade, shade * 1.05)
	var y := -BODY_SIZE.y * 0.5 + 0.18
	_add_box(parent, Vector3(BODY_SIZE.x * 0.94, 0.22, 0.16), Vector3(0.0, y, -BODY_SIZE.z * 0.5 - 0.05), color, 0.5)
	_add_box(parent, Vector3(BODY_SIZE.x * 0.94, 0.22, 0.16), Vector3(0.0, y, BODY_SIZE.z * 0.5 + 0.05), color, 0.5)


## Steel wheels in primer, black or rust instead of untextured white.
static func _paint_hubs(car: Node3D, rng: RandomNumberGenerator) -> void:
	var tones := [Color(0.18, 0.18, 0.19), Color(0.42, 0.42, 0.44), Color(0.35, 0.2, 0.12)]
	var material := StandardMaterial3D.new()
	material.albedo_color = tones[rng.randi_range(0, tones.size() - 1)]
	material.metallic = 0.5
	material.roughness = 0.6
	for wheel in ["FL", "FR", "RL", "RR"]:
		var hub := car.get_node_or_null("Wheels/%s/Spoke" % wheel) as MeshInstance3D
		if hub != null:
			hub.material_override = material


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
