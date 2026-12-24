# SPDX-License-Identifier: GPL-3.0-or-later
# Makes the example mod's models, the bathtub car and the rubber duck, so that
# they need no modelling program and carry no one else's licence. Run with
#   godot --headless --path game --script ../scripts/build-example-models.gd
extends SceneTree

const OUT := "res://assets/mods/example/"
const HALF := 2.1       # length of the tub
const WIDE := 0.74
const LOW := -0.36
const HIGH := 0.34


func _initialize() -> void:
	_save(_tub(), OUT + "cars/bathtub.glb")
	_save(_duck(), OUT + "accessories/rubber_duck.glb")
	quit()


func _save(scene: Node3D, path: String) -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	assert(document.append_from_scene(scene, state) == OK)
	assert(document.write_to_filesystem(state, ProjectSettings.globalize_path(path)) == OK)
	print("%s: %d bytes" % [path, FileAccess.get_file_as_bytes(path).size()])
	scene.free()


# --- The tub ------------------------------------------------------------------------

func _tub() -> Node3D:
	var root := Node3D.new()
	root.name = "Bathtub"
	var enamel := _material("Enamel", Color.WHITE, 0.0, 0.3)
	enamel.albedo_texture = ImageTexture.create_from_image(_waves())
	_add(root, "Body", _shell(), enamel)
	var chrome := _material("Chrome", Color(0.75, 0.75, 0.78), 1.0, 0.18)
	var iron := _material("Iron", Color(0.045, 0.043, 0.04), 0.4, 0.6)
	var brass := _material("Brass", Color(0.72, 0.5, 0.18), 1.0, 0.28)
	# Axles, springs and the feet it stood on.
	for z in [-1.45, 1.45]:
		_add(root, "Axle", _tube([Vector3(-0.84, -0.37, z), Vector3(0.84, -0.37, z)], 0.045), iron)
		for x in [-0.42, 0.42]:
			_add(root, "Spring", _tube([Vector3(x, -0.37, z), Vector3(x, -0.12, z * 0.93)], 0.05), iron)
	for z in [-0.75, 0.75]:
		for side in [-1.0, 1.0]:
			_add(root, "Foot", _tube([Vector3(side * 0.5, -0.22, z), Vector3(side * 0.7, -0.33, z), Vector3(side * 0.66, -0.47, z), Vector3(side * 0.78, -0.55, z)], 0.045), brass)
			_add(root, "Foot", _ball(Vector3(side * 0.78, -0.55, z), Vector3(0.08, 0.06, 0.08)), brass)
	# Taps at the front, and a shower over the driver.
	for side in [-1.0, 1.0]:
		_add(root, "Tap", _tube([Vector3(side * 0.24, 0.3, -1.98), Vector3(side * 0.24, 0.5, -1.98)], 0.028), chrome)
		_add(root, "Tap", _tube([Vector3(side * 0.24 - 0.08, 0.5, -1.98), Vector3(side * 0.24 + 0.08, 0.5, -1.98)], 0.018), chrome)
		_add(root, "Tap", _tube([Vector3(side * 0.24, 0.5, -2.06), Vector3(side * 0.24, 0.5, -1.9)], 0.018), chrome)
	_add(root, "Spout", _tube([Vector3(0, 0.3, -1.98), Vector3(0, 0.56, -1.98), Vector3(0, 0.63, -1.9), Vector3(0, 0.62, -1.76), Vector3(0, 0.52, -1.7)], 0.036), chrome)
	_add(root, "Shower", _tube([Vector3(0, 0.45, 1.9), Vector3(0, 1.45, 1.75), Vector3(0, 1.6, 1.6), Vector3(0, 1.62, 1.1), Vector3(0, 1.55, 1.0)], 0.024), chrome)
	_add(root, "Rose", _cone(Vector3(0, 1.49, 0.98), 0.03, 0.14, 0.09), chrome)
	_add(root, "FrontBumper", _rail(-1.0), chrome)
	_add(root, "RearBumper", _rail(1.0), chrome)
	for side in [-1.0, 1.0]:
		_add(root, "LampStalk", _tube([Vector3(side * 0.5, 0.1, -1.85), Vector3(side * 0.58, 0.16, -2.1)], 0.02), chrome)
		_add(root, "LampBowl", _ball(Vector3(side * 0.58, 0.16, -2.14), Vector3(0.115, 0.115, 0.09)), chrome)
		_add(root, "Headlamp", _ball(Vector3(side * 0.58, 0.16, -2.19), Vector3(0.095, 0.095, 0.055)), null)
		_add(root, "Taillamp", _ball(Vector3(side * 0.42, 0.12, 2.12), Vector3(0.06, 0.06, 0.03)), null)
	# Suds, piled up round the driver and slopping about in both ends.
	var suds := _material("Suds", Color(0.93, 0.96, 1.0), 0.0, 0.35)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in 70:
		var z := rng.randf_range(-1.7, 1.75)
		if absf(z - 0.35) < 0.45:
			continue
		var x := rng.randf_range(-0.55, 0.55) * sqrt(maxf(1.0 - pow(absf(z) / 2.0, 3.0), 0.1))
		var size := rng.randf_range(0.09, 0.2)
		_add(root, "Suds", _ball(Vector3(x, 0.17 + rng.randf_range(-0.05, 0.08) * (1.0 - absf(x)), z), Vector3(size, size * 0.8, size), 8, 5), suds)
	_mark(root, "Driver", Vector3(0.0, -0.02, 0.35))
	_mark(root, "Number", Vector3(0.0, 0.04, 0.1))
	_mark(root, "MountRoof", Vector3(0.0, 0.3, 1.3))
	_mark(root, "MountHood", Vector3(0.0, 0.37, -1.55))
	return root


## How far the tub reaches at this height (0 the bottom, 1 the rim).
func _reach(up: float) -> Vector2:
	var out := sqrt(maxf(1.0 - pow(1.0 - up, 2.6), 0.0))
	return Vector2(lerpf(0.3, WIDE, out), lerpf(1.45, HALF, out))


func _rim_height(z: float) -> float:
	# Highest where you'd lean back.
	return HIGH + 0.2 * pow(maxf(z / HALF, 0.0), 3.0) + 0.06 * pow(maxf(-z / HALF, 0.0), 3.0)


## Up the outside, over the rolled rim and down the inside.
func _shell() -> ArrayMesh:
	const AROUND := 72
	var rows := []  # [reach, height share, y offset, v of the picture]
	rows.append([Vector2(0.02, 0.6), 0.0, 0.0, 0.99])
	for i in 11:
		var up := i / 10.0
		rows.append([_reach(up), up, 0.0, lerpf(0.98, 0.3, up)])
	for i in range(1, 8):
		var a := PI * i / 8.0
		rows.append([_reach(1.0) + Vector2.ONE * (0.055 * sin(a) - 0.02 * (1.0 - cos(a)) * 0.5), 1.0, 0.045 * (1.0 - cos(a)) - 0.0, 0.01])
	for i in 9:
		var up := 1.0 - i / 8.0
		rows.append([_reach(up) - Vector2.ONE * 0.045, up, 0.03, 0.01])
	rows.append([Vector2(0.02, 0.6), 0.0, 0.03, 0.01])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row: Array in rows:
		for i in AROUND + 1:
			var a := TAU * i / AROUND
			# Straight sides and round ends.
			var x: float = signf(cos(a)) * pow(absf(cos(a)), 0.72) * row[0].x
			var z: float = signf(sin(a)) * pow(absf(sin(a)), 0.86) * row[0].y
			st.set_smooth_group(0)
			st.set_uv(Vector2(8.0 * i / AROUND, row[3]))
			st.add_vertex(Vector3(x, lerpf(LOW, _rim_height(z), row[1]) + row[2], z))
	for r in rows.size() - 1:
		for i in AROUND:
			var a := r * (AROUND + 1) + i
			var b := a + AROUND + 1
			for index in [a, a + 1, b, a + 1, b + 1, b]:
				st.add_index(index)
	st.generate_normals()
	return st.commit()


## Waves along the bottom of a see-through picture; the paint shows above.
func _waves() -> Image:
	var image := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var v := y / 255.0
			var front := 0.68 + 0.05 * sin(TAU * x / 256.0) + 0.02 * sin(TAU * 3.0 * x / 256.0 + 1.0)
			var back := 0.6 + 0.045 * sin(TAU * x / 256.0 + 2.4)
			var color := Color(0.05, 0.3, 0.55, 0.0)
			if v > front:
				color = Color(0.03, 0.2, 0.45)
			elif v > front - 0.022:
				color = Color(0.9, 0.95, 1.0)
			elif v > back:
				color = Color(0.1, 0.45, 0.68)
			image.set_pixel(x, y, color)
	image.generate_mipmaps()
	return image


## A towel rail for a bumper.
func _rail(end: float) -> ArrayMesh:
	var z := end * 2.27
	return _joined([_tube([Vector3(-0.72, -0.05, end * 1.95), Vector3(-0.7, -0.05, z - end * 0.08), Vector3(-0.6, -0.05, z), Vector3(0.6, -0.05, z), Vector3(0.7, -0.05, z - end * 0.08), Vector3(0.72, -0.05, end * 1.95)], 0.045),
		_tube([Vector3(-0.3, -0.05, z), Vector3(-0.3, -0.05, end * 1.85)], 0.03), _tube([Vector3(0.3, -0.05, z), Vector3(0.3, -0.05, end * 1.85)], 0.03)])


# --- The duck -----------------------------------------------------------------------

func _duck() -> Node3D:
	var root := Node3D.new()
	root.name = "RubberDuck"
	var yellow := _material("Rubber", Color(1.0, 0.74, 0.04), 0.0, 0.25)
	var orange := _material("Beak", Color(0.95, 0.3, 0.03), 0.0, 0.3)
	var black := _material("Eye", Color(0.01, 0.01, 0.01), 0.0, 0.08)
	var body := func(v: Vector3) -> Vector3:
		# Flat underneath, with the tail turned up.
		var out := Vector3(v.x * 0.36, v.y * (0.27 if v.y > 0.0 else 0.2), v.z * 0.5)
		var tail := maxf(v.z, 0.0)
		out.y += 0.24 * tail * tail * tail
		out.x *= 1.0 - 0.45 * tail * tail
		return out + Vector3(0.0, 0.2, 0.0)
	_add(root, "Duck", _shape(body, 32, 18), yellow)
	_add(root, "Duck", _ball(Vector3(0.0, 0.6, -0.26), Vector3(0.24, 0.23, 0.24), 28, 16), yellow)
	for side in [-1.0, 1.0]:
		var wing := func(v: Vector3) -> Vector3:
			return Vector3(side * (0.33 - 0.05 * v.z) + v.x * 0.06, 0.24 + v.y * 0.13 + 0.1 * maxf(v.z, 0.0), 0.06 + v.z * 0.25)
		_add(root, "Wing", _shape(wing, 20, 10), yellow)
		_add(root, "Eye", _ball(Vector3(side * 0.125, 0.66, -0.435), Vector3(0.036, 0.045, 0.03), 12, 8), black)
	var beak := func(v: Vector3) -> Vector3:
		return Vector3(v.x * 0.12, 0.565 + v.y * 0.045 - 0.03 * maxf(-v.z, 0.0) + 0.05 * v.z * v.z * maxf(-v.z, 0.0), -0.49 + v.z * 0.12)
	_add(root, "Beak", _shape(beak, 20, 10), orange)
	return root


# --- Bits ---------------------------------------------------------------------------

func _add(root: Node3D, title: String, mesh: ArrayMesh, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.name = title
	mesh.surface_set_material(0, material)
	instance.mesh = mesh
	root.add_child(instance, true)
	instance.owner = root


func _mark(root: Node3D, title: String, at: Vector3) -> void:
	var node := Node3D.new()
	node.name = title
	node.position = at
	root.add_child(node)
	node.owner = root


func _material(title: String, color: Color, metal: float, rough: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = title
	material.albedo_color = color
	material.metallic = metal
	material.roughness = rough
	return material


func _ball(at: Vector3, size: Vector3, around := 16, rings := 10) -> ArrayMesh:
	return _shape(func(v: Vector3) -> Vector3: return at + v * size, around, rings)


## A ball, bent into something else by `bend`.
func _shape(bend: Callable, around: int, rings: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings + 1:
		var up := PI * r / rings
		for i in around:
			var a := TAU * i / around
			st.set_smooth_group(0)
			st.add_vertex(bend.call(Vector3(sin(up) * cos(a), cos(up), sin(up) * sin(a))))
	for r in rings:
		for i in around:
			var a := r * around + i
			var b := r * around + (i + 1) % around
			for index in [a, a + around, b, b, a + around, b + around]:
				st.add_index(index)
	st.generate_normals()
	return st.commit()


func _tube(points: Array, radius: float) -> ArrayMesh:
	var pieces := []
	for i in points.size() - 1:
		var along: Vector3 = points[i + 1] - points[i]
		var up := along.normalized()
		var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP).normalized()
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = along.length()
		mesh.radial_segments = 12
		mesh.rings = 0
		pieces.append([mesh, Transform3D(Basis(side, up, side.cross(up)), (points[i] + points[i + 1]) * 0.5)])
		if i > 0:
			pieces.append([_ball(points[i], Vector3.ONE * radius, 12, 6), Transform3D.IDENTITY])
	return _joined(pieces)


func _cone(at: Vector3, top: float, bottom: float, height: float) -> ArrayMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 20
	mesh.rings = 0
	return _joined([[mesh, Transform3D(Basis.IDENTITY, at)]])


func _joined(pieces: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	for piece in pieces:
		if piece is Array:
			st.append_from(piece[0], 0, piece[1])
		else:
			st.append_from(piece, 0, Transform3D.IDENTITY)
	return st.commit()
