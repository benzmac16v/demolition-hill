# SPDX-License-Identifier: GPL-3.0-or-later
# Collects a car's small parts into four merged meshes, so detail costs
# four draw calls per car however much there is: body-coloured trim (arch
# lips, drip rails, lamp surrounds), chrome (bumpers, bezels,
# handles), dark trim (grilles, black bumpers, mirrors, liners) and lamps
# (lenses that glow by vertex alpha). Parts don't crush; only the body and
# cabin do.
class_name CarParts
extends RefCounted

## UV for lamps that aren't a lens().
const PLAIN_LENS := Vector2(9.0, 9.0)
const LAMP_SHADER := preload("res://shaders/car_lamp.gdshader")

const CHROME_SHADER := preload("res://shaders/car_chrome.gdshader")
const TRIM_SHADER := preload("res://shaders/car_trim.gdshader")

static var _chrome_material: ShaderMaterial
static var _dark_material: ShaderMaterial
static var _lamp_material: ShaderMaterial

var chrome := SurfaceTool.new()
var dark := SurfaceTool.new()
var lamps := SurfaceTool.new()
var paint := SurfaceTool.new()
var _counts := {}


func _init() -> void:
	for st in [chrome, dark, lamps, paint]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_counts[st] = 0


## Adds a primitive mesh's first surface, transformed, in one colour.
func add_mesh(st: SurfaceTool, mesh: Mesh, xform: Transform3D, color: Color) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normal_basis := xform.basis.inverse().transposed()
	if xform.basis.determinant() < 0.0:
		# Mirrored: wound the other way, or it would show its inside.
		indices.reverse()
	for idx in indices:
		st.set_color(color)
		st.set_normal((normal_basis * normals[idx]).normalized())
		if st == lamps:
			st.set_uv(PLAIN_LENS)
		st.add_vertex(xform * vertices[idx])
	_counts[st] += indices.size()


## A headlamp's domed glass facing the nose: an ellipse at `square` 2,
## squarer above. UV runs -1..1 across it, for car_lamp.gdshader.
func lens(at: Vector3, half: Vector2, square: float, color: Color) -> void:
	const RINGS := [0.0, 0.45, 0.8, 1.0]
	const SEGMENTS := 20
	var point := func(f: float, segment: int) -> Array:
		var way := Vector2.from_angle(TAU * segment / SEGMENTS)
		var uv := way * f / pow(pow(absf(way.x), square) + pow(absf(way.y), square), 1.0 / square)
		var out := minf(half.x, half.y) * 0.28 * (1.0 - f * f)
		var normal := Vector3(uv.x * 0.5, uv.y * 0.5, -1.0).normalized()
		return [at + Vector3(uv.x * half.x, uv.y * half.y, -out), normal, uv]
	for ring in RINGS.size() - 1:
		for segment in SEGMENTS:
			var a: Array = point.call(RINGS[ring], segment)
			var b: Array = point.call(RINGS[ring + 1], segment)
			var c: Array = point.call(RINGS[ring + 1], segment + 1)
			var d: Array = point.call(RINGS[ring], segment + 1)
			# Clockwise seen from ahead of the car.
			for corner in ([a, b, c] if ring == 0 else [a, b, c, a, c, d]):
				lamps.set_color(color)
				lamps.set_normal(corner[1])
				lamps.set_uv(corner[2])
				lamps.add_vertex(corner[0])
				_counts[lamps] += 1


func box(st: SurfaceTool, size: Vector3, position: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	add_mesh(st, mesh, Transform3D(basis, position), color)


## A cylinder whose axis runs along Z (lenses, exhausts).
func cylinder_z(st: SurfaceTool, radius: float, length: float, position: Vector3, color: Color, segments := 18) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = segments
	mesh.rings = 1
	add_mesh(st, mesh, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), position), color)


## A pipe from one point to another (roll cage, arms).
func tube(st: SurfaceTool, from: Vector3, to: Vector3, radius: float, color: Color, segments := 8) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = from.distance_to(to)
	mesh.radial_segments = segments
	mesh.rings = 1
	add_mesh(st, mesh, Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5), color)


## A flat bar from one point to another: `height` tall, `depth` along Z.
func bar(st: SurfaceTool, from: Vector3, to: Vector3, height: float, depth: float, color: Color) -> void:
	var along := (to - from).normalized()
	var up := Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT
	var out := along.cross(up).normalized()
	box(st, Vector3(from.distance_to(to) + 0.004, height, depth), (from + to) * 0.5, color, Basis(along, out.cross(along), out))


## A pipe through several points.
func pipe(st: SurfaceTool, points: Array, radius: float, color: Color, segments := 6) -> void:
	for i in points.size() - 1:
		tube(st, points[i], points[i + 1], radius, color, segments)


## A ring facing along Z (headlight bezels).
func ring_z(st: SurfaceTool, inner: float, outer: float, position: Vector3, color: Color) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 18
	mesh.ring_segments = 6
	add_mesh(st, mesh, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), position), color)


## Wrap-around bumper: a rounded bar across the face at `face_z` that
## curves back along both sides. `inward` is +1 for the front bumper (the
## car lies toward +Z) and -1 for the rear.
func bumper(st: SurfaceTool, half_width: float, face_z: float, inward: float, y: float, height: float, depth: float, wrap: float, color: Color, folded := false) -> void:
	var corner := 0.22
	var zc := face_z + inward * corner
	var path: Array = []  # [centre, outward normal]
	for i in 4:
		path.append([Vector3(-half_width, y, zc + inward * wrap * (1.0 - i / 3.0)), Vector3.LEFT])
	for i in range(1, 8):
		var a := i / 8.0 * PI * 0.5
		var n := Vector3(-cos(a), 0.0, -inward * sin(a))
		path.append([Vector3(-half_width + corner, y, zc) + n * corner, n])
	for i in 7:
		var x := lerpf(-half_width + corner, half_width - corner, i / 6.0)
		path.append([Vector3(x, y, face_z), Vector3(0.0, 0.0, -inward)])
	for i in range(1, 8):
		var a := i / 8.0 * PI * 0.5
		var n := Vector3(sin(a), 0.0, -inward * cos(a))
		path.append([Vector3(half_width - corner, y, zc) + n * corner, n])
	for i in 4:
		path.append([Vector3(half_width, y, zc + inward * wrap * (i / 3.0)), Vector3.RIGHT])
	# The section in the (outward, up) plane, a facet at a time:
	# [offset out, offset up, normal out, normal up] at both of its ends.
	var facets: Array = []
	var a_half := depth * 0.5
	var b_half := height * 0.5
	if folded:
		# Pressed steel: a top shelf, a face with a ridge, and a rolled bottom.
		var fold := [[-1.0, 1.0], [0.3, 1.0], [0.72, 0.74], [1.0, 0.2], [0.88, -0.5], [0.45, -1.0], [-1.0, -1.0]]
		for k in fold.size() - 1:
			var from := Vector2(fold[k][0] * a_half, fold[k][1] * b_half)
			var to := Vector2(fold[k + 1][0] * a_half, fold[k + 1][1] * b_half)
			var n := Vector2(from.y - to.y, to.x - from.x).normalized()
			facets.append([[from.x, from.y, n.x, n.y], [to.x, to.y, n.x, n.y]])
	else:
		# A superellipse with exact normals.
		var steps := 16
		var exponent := 6.0
		var section: Array = []
		for k in steps:
			var t := TAU * k / steps
			var ox := a_half * signf(cos(t)) * pow(absf(cos(t)), 2.0 / exponent)
			var oy := b_half * signf(sin(t)) * pow(absf(sin(t)), 2.0 / exponent)
			var g := Vector2(signf(ox) * pow(absf(ox / a_half), exponent - 1.0) / a_half, signf(oy) * pow(absf(oy / b_half), exponent - 1.0) / b_half).normalized()
			section.append([ox, oy, g.x, g.y])
		for k in steps:
			facets.append([section[k], section[(k + 1) % steps]])
	for k in path.size() - 1:
		for facet in facets:
			var corners := [[k, 0], [k + 1, 0], [k, 1], [k + 1, 0], [k + 1, 1], [k, 1]]
			var points: Array[Vector3] = []
			var normals: Array[Vector3] = []
			for c in corners:
				var at: Array = path[c[0]]
				var sec: Array = facet[c[1]]
				var out: Vector3 = at[1]
				points.append(at[0] + out * sec[0] + Vector3.UP * sec[1])
				normals.append((out * sec[2] + Vector3.UP * sec[3]).normalized())
			for tri in 2:
				_tri(st, points.slice(tri * 3, tri * 3 + 3), normals.slice(tri * 3, tri * 3 + 3), color)


## Adds the merged parts as MeshInstance3D children of `parent`.
func commit(parent: Node3D) -> void:
	_ensure_materials()
	var sets := [[chrome, "Chrome", _chrome_material], [dark, "Trim", _dark_material], [lamps, "Lamps", _lamp_material], [paint, "PaintTrim", CarBodyBuilder.paint_material()]]
	for entry in sets:
		var st: SurfaceTool = entry[0]
		if _counts[st] == 0:
			continue
		var instance := MeshInstance3D.new()
		instance.name = entry[1]
		instance.mesh = st.commit()
		instance.material_override = entry[2]
		# Lenses, grilles and wheel wells are too small or too far inside to
		# cast a shadow worth its cost; bumpers keep theirs.
		if st != chrome:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(instance)


func _tri(st: SurfaceTool, points: Array, normals: Array, color: Color, uvs := []) -> void:
	var outward: Vector3 = normals[0] + normals[1] + normals[2]
	var order := [0, 1, 2]
	# Clockwise from outside: the right-hand normal points inward.
	var ab: Vector3 = points[1] - points[0]
	var ac: Vector3 = points[2] - points[0]
	if ab.cross(ac).dot(outward) > 0.0:
		order = [0, 2, 1]
	for i in order:
		st.set_color(color)
		st.set_normal(normals[i])
		if not uvs.is_empty():
			st.set_uv(uvs[i])
		st.add_vertex(points[i])
	_counts[st] += 3


static func lamp_material() -> ShaderMaterial:
	_ensure_materials()
	return _lamp_material


static func _ensure_materials() -> void:
	if _chrome_material != null:
		return
	_chrome_material = ShaderMaterial.new()
	_chrome_material.shader = CHROME_SHADER
	_chrome_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	_dark_material = ShaderMaterial.new()
	_dark_material.shader = TRIM_SHADER
	_dark_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	_lamp_material = ShaderMaterial.new()
	_lamp_material.shader = LAMP_SHADER
