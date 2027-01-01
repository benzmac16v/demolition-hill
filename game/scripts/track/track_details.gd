# SPDX-License-Identifier: GPL-3.0-or-later
# Small things that make the track look raced on: dirt (or snow) plowed up against
# the walls, clods thrown to the edges, signs painted on the concrete, a start
# gantry and hay bales. All visual (no collision, so handling is untouched)
# and batched: a handful of draw calls in total.
@tool
class_name TrackDetails
extends Node3D

const SIGN_SIZE := Vector2(6.4, 0.86)
const SIGN_ROWS := 8
const GANTRY_HEIGHT := 6.4
## Clods are split along the lap so far ones can be culled.
const CLOD_SECTORS := 10
const CLODS_PER_SECTOR := 520
const CLOD_RANGE := 55.0

## Where the wall signs hang and the gantry's bars run (kept because a
## MultiMesh can't be read back without a renderer).
var sign_places: Array[Transform3D] = []
var gantry_bars: Array[Transform3D] = []
## Where bales lie, for what would grow there.
var bale_places: Array[Transform3D] = []

## The photoreal trial's, which its clods lie on as well.
static var OUTER_BERM := PhotorealBerm.new(0.23, 1.45)
static var INNER_BERM := PhotorealBerm.new(0.17, 1.05)

var _track: RaceTrack
var _rng := RandomNumberGenerator.new()


func build(track: RaceTrack) -> void:
	_track = track
	_rng.seed = 41
	if track.paving != RaceTrack.Paving.PAVED:
		var half := track.track_width * 0.5
		var snow := track.paving == RaceTrack.Paving.SNOW
		var dirt := (track.get_node("TrackSurface") as MeshInstance3D).material_override
		var scanned := PhotoGround.covers(track.paving)
		_add_mesh("OuterBerm", OUTER_BERM.mesh(track, half, -1.0) if scanned else _berm(half, -1.0, 0.34 if snow else 0.26, 1.5), dirt)
		if track.layout != RaceTrack.Layout.ARENA:
			_add_mesh("InnerBerm", INNER_BERM.mesh(track, -half, 1.0) if scanned else _berm(-half, 1.0, 0.26 if snow else 0.17, 1.0), dirt)
		_build_clods()
	_build_signs()
	if _has_start_line():
		_build_gantry()
	_build_bales()


## The arena has no laps to count.
func _has_start_line() -> bool:
	return _track.layout != RaceTrack.Layout.ARENA


# --- Dirt -------------------------------------------------------------------

## Dirt plowed against a wall: a lumpy wedge round the whole lap. `inward` is
## the direction (+1/-1 lateral) from the wall to the racing surface.
func _berm(wall: float, inward: float, height: float, width: float) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = 3 + int(inward)
	noise.frequency = 0.11
	noise.fractal_octaves = 3
	var profile := [Vector2(0.0, 1.0), Vector2(0.22, 0.86), Vector2(0.5, 0.42), Vector2(0.78, 0.12), Vector2(1.0, 0.0)]
	var steps := int(_track.lap_length())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var columns := profile.size()
	for i in steps + 1:
		var f := float(i) / steps
		# The noise wraps with the lap because it's sampled in world space.
		var here := _track.point_at(_track.lap_length() * f, wall)
		var lump := 0.65 + 0.6 * noise.get_noise_2d(here.x, here.z)
		var spread := 0.8 + 0.5 * noise.get_noise_2d(here.z + 90.0, here.x)
		for k in columns:
			var lateral: float = wall + inward * profile[k].x * width * spread
			var at := _track.point_at(_track.lap_length() * f, lateral)
			var bump := 0.03 * noise.get_noise_2d(at.x * 9.0, at.z * 9.0)
			at.y += maxf(profile[k].y * height * lump + bump * profile[k].y, 0.0) + (0.012 if k < columns - 1 else 0.004)
			st.set_uv(Vector2(lateral / _track.track_width + 0.5, f))
			st.add_vertex(at)
	for i in steps:
		if not _track.has_wall(_track.lap_length() * (i + 0.5) / steps, signf(wall)):
			continue
		for k in columns - 1:
			var a := i * columns + k
			var b := a + columns
			var quad := [a, b, a + 1, a + 1, b, b + 1] if inward > 0.0 else [a, a + 1, b, a + 1, b + 1, b]
			for index in quad:
				st.add_index(index)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


## Clods and stones, thick along the edges and rare on the racing line.
func _build_clods() -> void:
	if PhotoGround.covers(_track.paving):
		_build_scanned_clods()
		return
	# Round ones for the photoreal trial: hard edges give the others away.
	var mesh := PhotorealFair.model("clod") if PhotorealFair.on() else _lump()
	var material := SurfaceMaterials.fresh_snow() if _track.paving == RaceTrack.Paving.SNOW \
		else SurfaceMaterials.pbr("ground112", 0.0, 0.9, Color(0.6, 0.47, 0.38))
	if PhotorealFair.on() and _track.paving != RaceTrack.Paving.SNOW:
		# Drawn at a tenth of its size: grain as coarse as the ground's.
		material = material.duplicate()
		material.uv1_scale = Vector3.ONE * 0.2
		material.albedo_color = Color(0.6, 0.49, 0.4)
		# Dry clay; the ground's own shine comes from the damp in it.
		material.roughness_texture = null
		material.roughness = 1.0
		material.metallic_specular = 0.1
	var half := _track.track_width * 0.5
	var sectors := maxi(CLOD_SECTORS, int(_track.lap_length() / 60.0))
	var sector := _track.lap_length() / sectors
	for s in sectors:
		var center := _track.point_at(sector * (s + 0.5))
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = CLODS_PER_SECTOR
		for i in CLODS_PER_SECTOR:
			# Distance in from a wall: most within a couple of metres.
			var from_wall := minf(0.3 + 8.0 * pow(_rng.randf(), 2.2), half)
			var lateral := (half - from_wall) * (1.0 if _rng.randf() < 0.62 else -1.0)
			var size := _rng.randf_range(0.03, 0.1) * (1.8 if _rng.randf() < 0.07 else 1.0)
			if from_wall < 1.6 and _rng.randf() < 0.2:
				size = _rng.randf_range(0.16, 0.3)  # where no wheel has broken it up
			var xf := Transform3D(Basis.from_euler(Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0.0)).scaled(Vector3(size, size * 0.7, size * 1.2)), Vector3.ZERO)
			var along := sector * (s + _rng.randf())
			if not _track.has_wall(along, signf(lateral)):
				continue  # left at the clods' centre, under the ground
			xf.origin = _track.point_at(along, lateral) - center + Vector3.UP * (size * 0.15 + maxf(0.0, 0.16 - from_wall * 0.14))
			multimesh.set_instance_transform(i, xf)
		var clods := _add_multimesh("Clods%d" % s, multimesh, material)
		clods.position = center
		clods.visibility_range_end = CLOD_RANGE + sector * 0.5


## The same for the photoreal trial: broken clay in the shape of scanned stones,
## with crumbs between that only show from close by.
func _build_scanned_clods() -> void:
	# Its own chances, so everything else lies where it always does.
	var rng := RandomNumberGenerator.new()
	rng.seed = 43
	const CRUMB_RANGE := 26.0
	const AT_THE_WALL := 620  # spilled along the foot of it, on the berm
	const LARGE_AT_THE_WALL := 190  # of those, the ones you'd see from a car
	var material := PhotoCover.clod_material()
	var half := _track.track_width * 0.5
	var sectors := maxi(CLOD_SECTORS, int(_track.lap_length() / 20.0))
	var sector := _track.lap_length() / sectors
	for s in sectors:
		var center := _track.point_at(sector * (s + 0.5))
		var big := []
		var crumbs := []
		for i in 900 + AT_THE_WALL:
			var spilled := i >= 900
			var crumb := i >= 260 and i < 900 + AT_THE_WALL - LARGE_AT_THE_WALL
			var from_wall := minf(0.25 + (7.0 if crumb else 8.0) * pow(rng.randf(), 1.5 if crumb else 2.2), half)
			if spilled:
				from_wall = 0.02 + (0.9 if crumb else 1.2) * pow(rng.randf(), 1.5)
			var lateral := (half - from_wall) * (1.0 if rng.randf() < 0.62 else -1.0)
			var size := rng.randf_range(0.015, 0.04) * (2.0 if spilled else 1.0) if crumb else rng.randf_range(0.04, 0.1) * (1.6 if rng.randf() < 0.07 else 1.0)
			if not crumb and from_wall < 1.4 and rng.randf() < (0.14 if spilled else 0.16):
				size = rng.randf_range(0.12, 0.24)  # where no wheel has broken it up
			var along := sector * (s + rng.randf())
			if not _track.has_wall(along, signf(lateral)):
				continue
			var at := _track.point_at(along, lateral)
			var foot := _track.point_at(along, half * signf(lateral))
			var berm := OUTER_BERM if lateral > 0.0 else INNER_BERM
			var lies := berm.rise(Vector2(foot.x, foot.z), Vector2(at.x, at.z), from_wall) if lateral > 0.0 or _track.layout != RaceTrack.Layout.ARENA else 0.0
			# Half sunk into what came down with it.
			var place := Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))).scaled(Vector3.ONE * size),
				at - center + Vector3.UP * (size * 0.12 + lies))
			var shade := rng.randf_range(0.6, 1.1) * lerpf(0.7, 1.0, clampf(1.0 - from_wall / 5.0, 0.0, 1.0))
			if spilled:
				shade *= 0.72  # from underneath, and still damp
			(crumbs if crumb else big).append([place, Color(shade, shade, shade)])
		# One shape for each lot: turned every way and in every size nobody can
		# tell, and each node costs the processor whether it's in sight or not.
		for lot: Array in [["Clods", big, CLOD_RANGE, 0], ["Crumbs", crumbs, CRUMB_RANGE, 2]]:
			if lot[1].is_empty():
				continue
			var mesh := PhotoCover.model("Clod" + "ABCD"[(s + lot[3]) % 4])
			var clods := _add_multimesh("%s%d" % [lot[0], s], PhotoCover.tinted(mesh, lot[1]), material)
			clods.position = center
			clods.visibility_range_end = lot[2] + sector * 0.5


## A torn lump of clay about a metre across: hard edges, no two sides alike.
static func _lump() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 0.8
	ball.radial_segments = 8
	ball.rings = 4
	var arrays := ball.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		var at := points[index]
		# From the position, so shared corners move together.
		st.add_vertex(at * (1.0 + 0.26 * sin(at.x * 9.0 + at.y * 5.0) * cos(at.z * 8.0 - at.y * 6.0) + 0.14 * sin(at.x * 19.0 + at.z * 23.0)))
	st.generate_normals()
	return st.commit()


# --- Walls ------------------------------------------------------------------

## Where signs go along the straights: all of the walls facing the public,
## fewer inside.
static func wall_signs(track: RaceTrack) -> Array[Transform3D]:
	var half := track.track_width * 0.5
	var places: Array[Transform3D] = []
	for stretch in track.stretches():
		if stretch[2] != 0.0:
			continue
		var spacing := SIGN_SIZE.x + 2.2
		var count := int((stretch[1] - 1.0) / spacing)
		var first: float = (stretch[1] - (count - 1) * spacing) * 0.5
		for i in count:
			var at: float = stretch[0] + first + i * spacing
			for side in [1.0, -1.0]:
				if (track.faces_out(at, side) or i % 2 == 0) and track.has_wall(at - SIGN_SIZE.x * 0.5, side) \
						and track.has_wall(at + SIGN_SIZE.x * 0.5, side):
					places.append(_sign_transform(track, at, side * (half - 0.012), side > 0.0))
	return places


## Whether sign `i` is a board screwed to the wall in the photoreal trial; the
## others are painted on the concrete.
static func is_board(i: int) -> bool:
	return fposmod(i * 0.618034 + 0.13, 1.0) < PhotorealWalls.BOARDS


## The painted ones: {"at", "row" in the picture of them all, "age" 0-1}.
static func lettered(track: RaceTrack) -> Array[Dictionary]:
	var signs: Array[Dictionary] = []
	var places := wall_signs(track)
	for i in places.size():
		if not is_board(i):
			signs.append({"at": places[i].origin, "row": _row_of(i), "age": 0.2 + 0.7 * fposmod(i * 0.381966, 1.0)})
	return signs


static func _row_of(i: int) -> int:
	return 1 + (i * 3) % (SIGN_ROWS - 1)


func _build_signs() -> void:
	var places := wall_signs(_track)
	sign_places = places.duplicate()
	var banner := _track.transform_at(0.0)
	var on_gantry_from := places.size()
	for back in 2 if _has_start_line() else 0:
		var face := banner
		if back == 1:
			face.basis = face.basis.rotated(Vector3.UP, PI)
		# Clear of the truss on both sides.
		face.origin += face.basis.z * 0.42 + Vector3.UP * (GANTRY_HEIGHT - 0.1)
		face.basis = face.basis.scaled_local(Vector3(1.6, 1.75, 1.0))
		places.append(face)
	var quad := QuadMesh.new()
	quad.size = SIGN_SIZE
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	var looks: Array[Color] = []
	for i in places.size():
		looks.append(Color(0.0, 0.0, 0.5) if i >= on_gantry_from else Color(_row_of(i), _rng.randf_range(0.25, 0.9), _rng.randf()))
	var shown: Array = range(places.size())
	if PhotorealFair.on():
		# Most are paint on the wall itself.
		shown = shown.filter(func(i: int) -> bool: return i >= on_gantry_from or is_board(i))
	multimesh.instance_count = shown.size()
	for k in shown.size():
		multimesh.set_instance_transform(k, places[shown[k]])
		multimesh.set_instance_custom_data(k, looks[shown[k]])
	_add_multimesh("Signs", multimesh, PhotorealFair.signs(_track.wall_height, _track.paving) if PhotorealFair.on() else SurfaceMaterials.signs())


## On a wall, facing the track.
static func _sign_transform(track: RaceTrack, distance: float, lateral: float, right: bool) -> Transform3D:
	var along := track.upright_at(distance, lateral)
	var basis := along.basis.rotated(Vector3.UP, -PI * 0.5 if right else PI * 0.5)
	return Transform3D(basis, along.origin + Vector3.UP * (track.wall_height * 0.54))


# --- Gantry and bales ----------------------------------------------------------

## A truss over the start line on two lattice legs outside the walls.
func _build_gantry() -> void:
	var across := _track.track_width * 0.5 + _track.wall_thickness + 0.7
	var bars: Array[Transform3D] = []
	var w := 0.3
	for corner in [Vector2(-w, -w), Vector2(w, -w), Vector2(-w, w), Vector2(w, w)]:
		bars.append(_bar(Vector3(-across - w, GANTRY_HEIGHT + corner.x, corner.y), Vector3(across + w, GANTRY_HEIGHT + corner.x, corner.y), 0.07))
		for side in [-1.0, 1.0]:
			bars.append(_bar(Vector3(side * across + corner.x, 0.0, corner.y), Vector3(side * across + corner.x, GANTRY_HEIGHT + w, corner.y), 0.07))
	var bays := int(across * 2.0 / 0.9)
	for i in bays:
		var x0 := -across + across * 2.0 * i / bays
		var x1 := -across + across * 2.0 * (i + 1) / bays
		var up := w if i % 2 == 0 else -w
		for z in [-w, w]:
			bars.append(_bar(Vector3(x0, GANTRY_HEIGHT - up, z), Vector3(x1, GANTRY_HEIGHT + up, z), 0.035))
	for side in [-1.0, 1.0]:
		for i in 7:
			var y0 := GANTRY_HEIGHT * i / 7.0
			var y1 := GANTRY_HEIGHT * (i + 1) / 7.0
			var lean := w if i % 2 == 0 else -w
			for z in [-w, w]:
				bars.append(_bar(Vector3(side * across - lean, y0, z), Vector3(side * across + lean, y1, z), 0.035))
	gantry_bars = bars
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.56, 0.57)
	steel.metallic = 0.7
	steel.roughness = 0.45
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = bars.size()
	for i in bars.size():
		multimesh.set_instance_transform(i, bars[i])
	if PhotorealFair.on():
		multimesh.mesh = PhotorealFair.model("rail")
		steel = null
	_add_multimesh("Gantry", multimesh, steel).transform = _track.transform_at(0.0)


## A square bar between two points, as a scaled unit cube.
static func _bar(from: Vector3, to: Vector3, thickness: float) -> Transform3D:
	var direction := to - from
	var up := Vector3.RIGHT if absf(direction.normalized().y) > 0.95 else Vector3.UP
	var basis := Basis.looking_at(direction, up).scaled_local(Vector3(thickness, thickness, direction.length()))
	return Transform3D(basis, (from + to) * 0.5)


## Hay bales on the infield behind the wall through the turns, some stacked.
func _build_bales() -> void:
	var places: Array[Transform3D] = []
	for stretch in _track.stretches():
		if stretch[2] == 0.0:
			continue
		var d: float = stretch[0] + 4.0
		while d < stretch[0] + stretch[1] - 4.0:
			var side := -1.0 if stretch[2] > 0.0 else 1.0
			var lateral := side * (_track.track_width * 0.5 + _track.wall_thickness + 0.55)
			if not _track.faces_out(d, side) and _track.has_wall(d, side) and _rng.randf() < 0.72:
				var xf := _track.upright_at(d, lateral)
				xf.basis = xf.basis.rotated(Vector3.UP, _rng.randf_range(-0.12, 0.12))
				places.append(xf.translated(Vector3.UP * 0.25))
				if _rng.randf() < 0.3:
					places.append(xf.translated(Vector3.UP * 0.74).rotated_local(Vector3.UP, _rng.randf_range(-0.25, 0.25)))
			# The centreline is longer than the inner edge.
			d += 1.35 / maxf(1.0 + lateral * stretch[2], 0.3)
	if places.is_empty():
		return
	bale_places = places
	if PhotorealFair.on():
		PhotorealBales.stack(self, places)
		return
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.48, 1.05)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = box
	multimesh.instance_count = places.size()
	for i in places.size():
		multimesh.set_instance_transform(i, places[i])
		multimesh.set_instance_color(i, Color.from_hsv(_rng.randf_range(0.1, 0.13), _rng.randf_range(0.45, 0.6), _rng.randf_range(0.6, 0.85)))
	_add_multimesh("HayBales", multimesh, _straw())


## Straw: short streaks along the bale, dark between flakes, two strings.
static func _straw() -> StandardMaterial3D:
	var size := 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var image := Image.create(size, size, false, Image.FORMAT_RGB8)
	image.fill(Color(0.42, 0.38, 0.3))
	for i in 2600:
		var x := rng.randi() % size
		var y := rng.randi() % size
		var shade := rng.randf_range(0.45, 1.0)
		var length := rng.randi_range(4, 16)
		var drift := rng.randf_range(-0.35, 0.35)
		for k in length:
			image.set_pixel(posmod(x + k, size), posmod(y + int(k * drift), size), Color(shade, shade * 0.95, shade * 0.85))
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.uv1_scale = Vector3(3.0, 2.0, 1.0)
	return material


# --- Helpers ----------------------------------------------------------------

func _add_mesh(node_name: String, mesh: Mesh, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


func _add_multimesh(node_name: String, multimesh: MultiMesh, material: Material) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance
