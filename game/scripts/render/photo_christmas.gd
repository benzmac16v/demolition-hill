# SPDX-License-Identifier: GPL-3.0-or-later
# ChristmasDressing in the photoreal trial: a scanned fir with lights that hang
# on its branches, and snow that lies in uneven caps, not in slabs.
class_name PhotoChristmas
extends RefCounted

## Mostly the warm white of old bulbs, with some coloured.
const LIGHTS: Array[Color] = [Color(1.0, 0.72, 0.36), Color(1.0, 0.76, 0.42), Color(1.0, 0.1, 0.05), Color(1.0, 0.72, 0.36), Color(0.12, 0.8, 0.2)]
const TURNS := 11.0  # of the lights round the tree
const BULBS := 640
const BAUBLES := 90
const BAUBLE_COLORS: Array[Color] = [Color(0.55, 0.02, 0.02), Color(0.75, 0.5, 0.14), Color(0.6, 0.62, 0.66)]


## The fir, `tall` metres, with its pictures for far off and its baubles.
static func grow(parent: Node3D, tall: float, shadows: bool) -> void:
	PhotoTrees.set_winter(true)
	var needles := PhotoTrees.near_material(PhotoTrees.near().find("fir_a")).duplicate() as ShaderMaterial
	needles.set_shader_parameter("alone", true)
	# Shaken off when they hung up the lights.
	needles.set_shader_parameter("snow", 0.55)
	var tree := [[Transform3D(Basis.from_scale(Vector3.ONE * tall), Vector3.ZERO), Color(1.25, 1.3, 1.15, 0.0)]]
	var fir := Countryside.bed("Fir", _fir(), tree)
	fir.material_override = needles
	if shadows:
		fir.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(fir)
	var ball := SphereMesh.new()
	ball.radius = 0.085
	ball.height = 0.17
	ball.radial_segments = 12
	ball.rings = 6
	var baubles := MultiMesh.new()
	baubles.transform_format = MultiMesh.TRANSFORM_3D
	baubles.use_colors = true
	baubles.mesh = ball
	baubles.instance_count = BAUBLES
	for i in BAUBLES:
		var up := lerpf(0.1, 0.9, pow((i + 0.5) / BAUBLES, 1.25))
		baubles.set_instance_transform(i, Transform3D(Basis.IDENTITY, (_on(up, i * 2.39996) - Vector3.UP * 0.012) * tall))
		baubles.set_instance_color(i, BAUBLE_COLORS[i % BAUBLE_COLORS.size()])
	var glass := StandardMaterial3D.new()
	glass.vertex_color_use_as_albedo = true
	glass.metallic = 0.85
	glass.roughness = 0.16
	var hung := MultiMeshInstance3D.new()
	hung.name = "Baubles"
	hung.multimesh = baubles
	hung.material_override = glass
	hung.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hung.set_meta(RayScene.APART, true)
	parent.add_child(hung)


## Where the bulbs are on a tree `tall` metres high: one string wound round it
## from the bottom up, lying on the ends of its branches.
static func strand(tall: float) -> PackedVector3Array:
	var places := PackedVector3Array()
	for i in BULBS:
		# The turns get shorter toward the top, the bulbs stay as far apart.
		var along := 1.0 - sqrt(1.0 - (i + 0.5) / BULBS)
		places.append(_on(lerpf(0.07, 0.95, along), along * TURNS * TAU) * tall)
	return places


## How far the boughs reach, in heights of the tree, `up` of the way to its top.
static func _reach(up: float) -> float:
	return 0.27 * pow(1.0 - up, 0.82) + 0.012


## On the ends of the boughs.
static func _on(up: float, turn: float) -> Vector3:
	var out := _reach(up) * (1.0 + 0.05 * sin(turn * 5.0 + up * 40.0))
	return Vector3(cos(turn) * out, up, sin(turn) * out)


## A full, even fir one metre tall, grown for the purpose: rings of drooping
## boughs, with the clumps of needles of PhotoTrees' "fir_a" along them. Some
## lie on a bough and catch the snow, the others hang from it.
static func _fir() -> ArrayMesh:
	const RINGS := 30
	# The fuller clumps in that tree's picture, by column and row.
	const CLUMPS: Array[Vector2] = [Vector2(1, 0), Vector2(3, 0), Vector2(0, 1), Vector2(3, 1), Vector2(3, 1), Vector2(1, 1)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 24
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in RINGS:
		var level := lerpf(0.085, 0.965, pow(float(ring) / (RINGS - 1), 0.9))
		var boughs := maxi(4, roundi(26.0 * pow(1.0 - level, 0.6)))
		for bough in boughs:
			# Never quite level with the next, or the tree is a stack of plates.
			var up := level + rng.randf_range(-0.02, 0.02) * minf(1.0, (1.0 - level) * 4.0)
			var reach := _reach(up)
			var turn := TAU * (bough + ring * 0.38 + rng.randf_range(-0.3, 0.3)) / boughs
			var out := Vector3(cos(turn), 0.0, sin(turn))
			var side := Vector3(-out.z, 0.0, out.x)
			var long := reach * rng.randf_range(0.86, 1.08)
			var droop := lerpf(0.55, -0.45, up) * rng.randf_range(0.6, 1.3)
			var steps := 3 if reach > 0.12 else 2
			for step in steps:
				var along := lerpf(0.42, 0.9, float(step) / (steps - 1))
				var size := lerpf(0.05, 0.13, clampf(reach / 0.27, 0.0, 1.0)) * rng.randf_range(0.85, 1.2)
				var middle := out * long * along + Vector3.UP * (up - long * along * along * droop + rng.randf_range(-0.006, 0.006))
				var cell := CLUMPS[rng.randi() % CLUMPS.size()]
				var way := (out - Vector3.UP * droop * along * 1.6).normalized()
				# Lying: the stem end of the picture, its top, is toward the trunk.
				_clump(st, cell, middle, side.rotated(way, rng.randf_range(-0.55, 0.55)) * size * 0.5, -way * size * 0.5, (Vector3.UP * 1.5 + out).normalized(), along)
				var askew := side.rotated(Vector3.UP, rng.randf_range(-0.7, 0.7))
				_clump(st, cell, middle - Vector3.UP * size * 0.3, askew * size * 0.45, (Vector3.UP - out * 0.35).normalized() * size * 0.45, (out + Vector3.UP * 0.15).normalized(), along * 0.8)
	# The shoot at the top.
	for k in 3:
		var askew := Vector3.RIGHT.rotated(Vector3.UP, k * PI / 3.0)
		_clump(st, CLUMPS[0], Vector3.UP * 0.975, askew * 0.022, Vector3.UP * 0.03, askew.cross(Vector3.UP), 1.0)
	for k in 8:
		var a := Vector3(cos(TAU * k / 8.0), 0.0, sin(TAU * k / 8.0))
		var b := Vector3(cos(TAU * (k + 1) / 8.0), 0.0, sin(TAU * (k + 1) / 8.0))
		for corner: Array in [[a, 0.0], [a, 1.0], [b, 0.0], [b, 0.0], [a, 1.0], [b, 1.0]]:
			st.set_normal(corner[0])
			st.set_uv(Vector2(0.25 if corner[0] == a else 0.375, corner[1] * 4.0))
			st.set_uv2(Vector2(1.0, 0.3))
			st.add_vertex(corner[0] * lerpf(0.017, 0.002, corner[1]) + Vector3.UP * 0.97 * corner[1])
	return st.commit()


## A card with one clump on it. `open`: how much light gets there.
static func _clump(st: SurfaceTool, cell: Vector2, middle: Vector3, across: Vector3, up: Vector3, normal: Vector3, open: float) -> void:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1)]:
		st.set_normal(normal)
		st.set_uv((cell + Vector2(corner.x * 0.49 + 0.5, 0.5 - corner.y * 0.49)) * Vector2(0.25, 0.5))
		st.set_uv2(Vector2(0.0, open))
		st.add_vertex(middle + across * corner.x + up * corner.y)


# --- Snow -------------------------------------------------------------------------

## A piece of cap for a wall, a metre long and running on into the next.
static func wall_cap(thickness: float) -> ArrayMesh:
	const ROUND := 9
	const ALONG := 4
	var half := thickness * 0.5 + 0.035
	return _sheet(ROUND, ALONG, func(across: float, along: float) -> Array:
		var turn := PI * across
		var high := pow(sin(turn), 0.7)
		return [Vector3(cos(turn) * half * (1.0 + 0.12 * sin(turn * 2.0) * sin(turn * 2.0)), high * 0.15 - 0.04, 0.5 - along), high])


## Snow on a flat roof, `size` across, thinning out toward its edges.
static func slab(size: Vector3) -> ArrayMesh:
	var cells := Vector2i(clampi(int(size.x / 0.35), 8, 48), clampi(int(size.z / 0.35), 8, 160))
	return _sheet(cells.x, cells.y, func(across: float, along: float) -> Array:
		var at := Vector2((0.5 - across) * size.x, (0.5 - along) * size.z)
		var edge := minf(size.x * 0.5 - absf(at.x), size.z * 0.5 - absf(at.y))
		var high := sqrt(clampf(edge / 0.4, 0.0, 1.0))
		return [Vector3(at.x, (high * 1.15 - 0.5) * size.y, at.y), high])


## `cells` by `rows`, each corner where `place` puts it: [position, how much the
## shader may move it].
static func _sheet(cells: int, rows: int, place: Callable) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for row in rows + 1:
		for cell in cells + 1:
			var corner: Array = place.call(float(cell) / cells, float(row) / rows)
			st.set_uv(Vector2(0.0, corner[1]))
			st.add_vertex(corner[0])
	for row in rows:
		for cell in cells:
			var a := row * (cells + 1) + cell
			for index in [a, a + 1, a + cells + 1, a + 1, a + cells + 2, a + cells + 1]:
				st.add_index(index)
	st.generate_normals()
	return st.commit()


## The balls of a snowman, rolled by hand, as a second surface of `dressed`,
## which has the rest.
static func snowman(dressed: ArrayMesh) -> ArrayMesh:
	var lumps := FastNoiseLite.new()
	lumps.seed = 3
	lumps.frequency = 1.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ball: Array in ChristmasDressing.BALLS:
		var sphere := SphereMesh.new()
		sphere.radius = ball[0]
		sphere.height = ball[0] * 1.86
		sphere.radial_segments = 24
		sphere.rings = 12
		var arrays := sphere.get_mesh_arrays()
		var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		for i in corners.size():
			corners[i] *= 1.0 + lumps.get_noise_3dv(corners[i] + Vector3.UP * ball[1]) * 0.16
			uvs[i] = Vector2.ZERO
		arrays[Mesh.ARRAY_VERTEX] = corners
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		var rolled := ArrayMesh.new()
		rolled.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		st.append_from(rolled, 0, Transform3D(Basis.IDENTITY, Vector3.UP * (ball[1] as float)))
	st.generate_normals()
	return st.commit(dressed)
