# SPDX-License-Identifier: GPL-3.0-or-later
# The catch fence of the photoreal trial: woven wire that years of flying clods
# and bumpers have pushed out between posts no longer quite upright, torn off its
# rail here and there, with steel cables across it, banners laced to it and
# rubbish caught in it. FairDressing says where the bays are.
class_name PhotorealFence
extends RefCounted

const COLUMNS := 8
const ROWS := 7
## Metres from a post's foot to where its top may lean. The lights on the rail
## hang where the posts should be, so not far.
const LEAN := 0.05
## Heights above the wall of the cables that stop a wheel.
const CABLES := [0.62, 1.34, 2.06]
const WEAVE := 0.32  # metres a tile of the texture
## One bay in so many has been hit hard, or hangs off its rail.
const DENTED := 5
const TORN := 13
const BANNERED := 9


## `bays`: [from, to, metres along, side of the track], on the wall's top when
## `bottom` is added. What's made goes into `fair`.
static func build(fair: Node3D, bays: Array, bottom: float, height: float) -> void:
	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cables := SurfaceTool.new()
	cables.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts: Array[Transform3D] = []
	var rails: Array[Transform3D] = []
	var banners: Array[Transform3D] = []
	var rubbish: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 61
	for i in bays.size():
		var bay: Array = bays[i]
		var from := post(bay[0], bay[1], bay[3], bottom, height)
		var to := post(bay[1], bay[1] * 2.0 - bay[0], bay[3], bottom, height)
		posts.append(from)
		rails.append(TrackDetails._bar(from.origin + from.basis.y * height, to.origin + to.basis.y * height, 0.05))
		var out := ((bay[1] - bay[0]) as Vector3).cross(Vector3.UP).normalized() * float(bay[3])
		_weave(wire, from, to, out, bay[2], height, dent(i, rng), i % TORN == TORN - 4, rng)
		for high: float in CABLES:
			_cable(cables, from * Vector3(0.0, high, 0.0) - out * 0.05, to * Vector3(0.0, high, 0.0) - out * 0.05, rng.randf_range(0.01, 0.07))
		if i % BANNERED == 4:
			# Facing the track, laced to the cables.
			var middle := (from * Vector3(0.0, 1.5, 0.0) + to * Vector3(0.0, 1.5, 0.0)) * 0.5 - out * 0.075
			banners.append(Transform3D(Basis.looking_at(out, Vector3.UP).rotated(out, rng.randf_range(-0.025, 0.025)).scaled_local(Vector3(0.43, 0.9, 1.0)), middle))
		for k in int(rng.randf() < 0.3):
			var at := from.origin.lerp(to.origin, rng.randf()) + Vector3.UP * (0.05 + 0.25 * pow(rng.randf(), 3.0)) - out * 0.03
			rubbish.append(Transform3D(Basis.looking_at(out, Vector3.UP).rotated(out, rng.randf() * TAU).scaled_local(Vector3.ONE * rng.randf_range(0.3, 0.6)), at))
	wire.index()
	wire.generate_normals()
	wire.generate_tangents()
	_add(fair, "CatchFence", wire.commit(), PhotorealFairground.chain_link())
	cables.generate_normals()
	var ropes := _add(fair, "FenceCables", cables.commit(), PhotorealFair.surface("galv"))
	ropes.visibility_range_end = 0.0
	for lot: Array in [["FencePosts", PhotorealFair.model("fence_post"), posts], ["FenceRail", PhotorealFair.model("rail"), rails], ["FenceRubbish", _scrap(), rubbish]]:
		if lot[2].is_empty():
			continue
		var many := PhotorealFairground.many(lot[0], lot[1], lot[2])
		many.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fair.add_child(many)
	if not banners.is_empty():
		var hung := PhotorealFairground.many("FenceBanners", _banner(), banners, true)
		for i in banners.size():
			hung.multimesh.set_instance_custom_data(i, Color(1 + (i * 5) % (TrackDetails.SIGN_ROWS - 1), 0.0, 0.5))
		hung.material_override = PhotorealFair.signs(bottom)
		hung.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fair.add_child(hung)


## The post at `at`, whose next one is at `next`: the same from either bay.
static func post(at: Vector3, next: Vector3, side: float, bottom: float, height: float) -> Transform3D:
	var chance := Vector2(fposmod(sin(at.x * 12.9898 + at.z * 78.233) * 43758.5453, 1.0), fposmod(sin(at.x * 39.346 + at.z * 11.135) * 24634.6345, 1.0))
	var along := Basis.looking_at(next - at, Vector3.UP)
	# Mostly pushed outward, never in over the cars.
	var lean := Vector3(side * LEAN * chance.x, height, LEAN * (chance.y - 0.5)).normalized()
	return Transform3D(Basis(Quaternion(Vector3.UP, along * lean)) * along, at + Vector3.UP * (bottom - 0.015))


## How a bay has been pushed out: [metres, where along it 0-1, how high up 0-1].
static func dent(i: int, rng: RandomNumberGenerator) -> Vector3:
	var hard := i % DENTED == 2
	return Vector3(rng.randf_range(0.12, 0.28) if hard else rng.randf_range(0.02, 0.07), rng.randf_range(0.25, 0.75), rng.randf_range(0.15, 0.5))


static func _weave(st: SurfaceTool, from: Transform3D, to: Transform3D, out: Vector3, along: float, height: float, pushed: Vector3, torn: bool, rng: RandomNumberGenerator) -> void:
	var ends := rng.randf() < 0.5
	var slack := rng.randf_range(0.01, 0.045)
	var lifted := rng.randf_range(0.02, 0.14) * float(rng.randf() < 0.35)
	var wide := from.origin.distance_to(to.origin)
	var grid: Array[Vector3] = []
	var folded := PackedFloat32Array()
	for row in ROWS + 1:
		for column in COLUMNS + 1:
			var u := float(column) / COLUMNS
			var v := float(row) / ROWS
			var at := (from * Vector3(0.0, v * height, 0.0)).lerp(to * Vector3(0.0, v * height, 0.0), u)
			var held := sin(u * PI)
			# Tied to the posts and the rail, loose along the wall.
			at += out * held * sqrt(held) * pushed.x * exp(-pow((u - pushed.y) / 0.32, 2.0) - pow((v - pushed.z) / 0.36, 2.0)) * 1.3
			at += out * held * 0.03 * sin(u * 9.0 + along) * (1.0 - v)
			at -= Vector3.UP * held * slack * (v * (0.5 + 0.5 * absf(sin(u * PI * 3.0))) if v > 0.9 else v)
			if row == 0:
				at += (Vector3.UP * 0.6 + out * 0.5) * lifted * held
			var over := 0.0
			if torn:
				# A corner has come off its ties and hangs down over a fold.
				var x := (1.0 - u if ends else u) * wide
				var y := (1.0 - v) * height
				over = maxf(0.0, 1.25 - x * 0.62 - y * 0.78)
				if over > 0.0:
					at += (Vector3.DOWN * 0.78 + (to.origin - from.origin).normalized() * (-0.62 if ends else 0.62)) * over * 1.75
					at -= out * minf(over, 0.4) * 0.5
			grid.append(at)
			folded.append(over)
	for row in ROWS:
		for column in COLUMNS:
			var a := row * (COLUMNS + 1) + column
			for k: int in [a, a + 1, a + COLUMNS + 1, a + 1, a + COLUMNS + 2, a + COLUMNS + 1]:
				var column_at := k % (COLUMNS + 1)
				st.set_uv(Vector2(along + float(column_at) / COLUMNS * wide, float(k / (COLUMNS + 1)) / ROWS * height) / WEAVE)
				st.set_smooth_group(0)
				st.add_vertex(grid[k])


static func _cable(st: SurfaceTool, from: Vector3, to: Vector3, sag: float) -> void:
	const STEPS := 5
	const SIDES := 4
	const RADIUS := 0.006
	var across := (to - from).cross(Vector3.UP).normalized()
	for i in STEPS:
		var ends: Array[Vector3] = []
		for t: float in [float(i) / STEPS, float(i + 1) / STEPS]:
			ends.append(from.lerp(to, t) + Vector3.DOWN * sag * sin(t * PI))
		for k in SIDES:
			var one := (across * cos(TAU * k / SIDES) + Vector3.UP * sin(TAU * k / SIDES)) * RADIUS
			var two := (across * cos(TAU * (k + 1) / SIDES) + Vector3.UP * sin(TAU * (k + 1) / SIDES)) * RADIUS
			for corner: Vector3 in [ends[0] + one, ends[1] + two, ends[1] + one, ends[0] + one, ends[0] + two, ends[1] + two]:
				st.set_color(Color(1.0, 0.0, 0.1))
				st.set_uv(Vector2(corner.x + corner.z, corner.y))
				st.add_vertex(corner)


## A torn plastic bag or a wet newspaper, about 30 cm of it, flat on the wire.
static func _scrap() -> ArrayMesh:
	const SIDE := 9
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var creases := FastNoiseLite.new()
	creases.seed = 4
	creases.frequency = 0.23
	creases.fractal_octaves = 2
	var points: Array[Vector3] = []
	for y in SIDE:
		for x in SIDE:
			var at := Vector2(x, y) / (SIDE - 1) - Vector2(0.5, 0.5)
			# Ragged, and narrower toward the corner it hangs by.
			at *= 1.0 - 0.45 * absf(creases.get_noise_2d(at.angle() * 6.0, 40.0)) - 0.35 * maxf(0.0, at.y + at.x)
			points.append(Vector3(at.x * 0.36, at.y * 0.3, 0.05 * creases.get_noise_2d(x * 2.3, y * 2.3) + rng.randf_range(-0.006, 0.006)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Crumpled: every crease a hard one.
	st.set_smooth_group(-1)
	for y in SIDE - 1:
		for x in SIDE - 1:
			if rng.randf() < 0.05:
				continue
			var a := y * SIDE + x
			for k: int in [a, a + SIDE, a + 1, a + 1, a + SIDE, a + SIDE + 1]:
				st.set_uv(Vector2(points[k].x, points[k].y))
				st.add_vertex(points[k])
	st.generate_normals()
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color(0.5, 0.47, 0.41)
	paper.roughness = 0.7
	paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	paper.backlight_enabled = true
	paper.backlight = Color(0.25, 0.23, 0.2)
	st.set_material(paper)
	return st.commit()


## A sign's width and height of vinyl, slack between the eyelets it hangs by.
static func _banner() -> ArrayMesh:
	const ACROSS := 20
	const DOWN := 4
	const EYELETS := 5.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := TrackDetails.SIGN_SIZE
	for y in DOWN:
		for x in ACROSS:
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var on := Vector2(float(x + corner.x) / ACROSS, float(y + corner.y) / DOWN)
				var loose := absf(sin(on.x * PI * EYELETS))
				st.set_uv(on)
				st.set_smooth_group(0)
				st.add_vertex(Vector3((on.x - 0.5) * size.x, (0.5 - on.y) * size.y - loose * 0.022 * (1.0 - on.y * 0.4),
					0.03 * sin(on.x * 11.0 + on.y * 2.0) + 0.02 * loose * (1.0 - on.y)))
	st.index()
	st.generate_normals()
	return st.commit()


static func _add(fair: Node3D, title: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fair.add_child(node)
	return node
