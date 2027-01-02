# SPDX-License-Identifier: GPL-3.0-or-later
# A circuit between concrete walls: an oval, a figure 8, a road course, or an
# open arena, in clay, asphalt or snow. The shape is a DHTrackPath (straights
# and arcs, banked in the turns); everything else, from the walls to the
# grandstand, is placed by asking it. Rebuilt on load, never saved into the
# scene.
@tool
class_name RaceTrack
extends Node3D

const SURFACE_PACKED_DIRT := 1  # the groomed racing surface
const SURFACE_CONCRETE := 4
const WALL_SEGMENT_LENGTH := 3.0
## How far below the surface the walls reach, so a banked one has no gap.
const WALL_FOOTING := 0.35
const EMBANKMENT_WIDTH := 8.0
## The start line stands clear of the last turn's banking.
const RUN_UP := 22.0

enum Paving { DIRT, PAVED, SNOW }
const PAVING_NAMES := ["Dirt", "Paved", "Snow (Christmas)"]
enum Layout { OVAL, FIGURE_EIGHT, ROAD, ARENA }
const LAYOUT_NAMES := ["Oval", "Figure 8", "Road course", "Arena"]
## The ones with a lap to drive.
const CIRCUIT_NAMES := ["Oval", "Figure 8", "Road course"]
## Drivers plan their speed for clay: how the others compare.
const GRIP_FACTORS := [1.0, 1.18, 0.53]
## How steeply the oval's turns are banked, and how much of that each layout gets.
const BANKING_DEGREES := [9.0, 12.0, 6.0]
const BANKING_SHARE := [1.0, 0.7, 0.45, 0.0]
## A mod's track that doesn't say gets this much.
const MOD_BANKING_SHARE := 0.45

@export var paving := Paving.DIRT:
	set(v):
		paving = v
		_queue_rebuild()

## Rain makes it as slick as it looks (see TrackGround).
@export var weather := Conditions.Weather.CLEAR:
	set(v):
		weather = v
		_queue_rebuild()

## One of ours, or a mod's (a number from TrackCatalog).
@export var layout := Layout.OVAL:
	set(v):
		layout = v
		_queue_rebuild()

## The oval's proportions; the other layouts have their own.
@export var straight_length := 100.0:
	set(v):
		straight_length = v
		_queue_rebuild()
@export var turn_radius := 32.0:
	set(v):
		turn_radius = v
		_queue_rebuild()
@export var track_width := 18.0:
	set(v):
		track_width = v
		_queue_rebuild()
@export var wall_height := 1.1
@export var wall_thickness := 0.7

var path := DHTrackPath.new()
var racing_line: Path3D
## Tyre marks painted into a texture the track shader reads.
var wear: TrackWear
## What the tires have dug, on clay and snow; null on pavement.
var ruts: TrackRuts
## Where the wall segments stand: a 1 m box scaled to each one's length.
var wall_places: Array[Transform3D] = []
var _rebuild_pending := false
## Instance id -> where on the lap it was last seen.
var _last_along := {}
var _last_found := {}  # the same -> [where it was, what where() said]
var _segments := PackedFloat64Array()


func _ready() -> void:
	_rebuild()


# --- Shape ------------------------------------------------------------------

func _shape_path() -> void:
	var start := Vector2.ZERO
	var heading := 0.0
	var segments := PackedFloat64Array()
	match layout:
		Layout.OVAL:
			start = Vector2(turn_radius, straight_length * 0.5 - RUN_UP)
			segments = _oval(straight_length, turn_radius, RUN_UP)
		Layout.FIGURE_EIGHT:
			track_width = 16.0
			var radius := 30.0
			var lean := deg_to_rad(35.0)  # each straight's angle to the long axis
			var reach := radius / tan(lean)  # from the crossing to a loop
			var loop := radius * (PI + 2.0 * lean)
			var along := Vector2(sin(lean), -cos(lean))
			start = -along * (reach - RUN_UP)
			heading = -lean
			segments = PackedFloat64Array([2.0 * reach - RUN_UP, 0.0, loop, 1.0 / radius, 2.0 * reach, 0.0, loop, -1.0 / radius, RUN_UP, 0.0])
		Layout.ROAD:
			track_width = 16.0
			start = Vector2(68.0, 10.0)
			segments = _from_corners(start, [Vector3(68, -78, 27), Vector3(8, -78, 22), Vector3(8, -18, 20),
				Vector3(-60, -18, 24), Vector3(-60, 68, 21), Vector3(4, 38, 34), Vector3(68, 68, 23)])
		Layout.ARENA:
			# An oval with nothing in the middle: the inner edge is the centre line.
			track_width = 26.0
			start = Vector2(13.0, 13.0)
			segments = _oval(26.0, 13.0, 0.0)
		_:
			var made := TrackCatalog.recipe(layout)
			track_width = made.width
			start = made.start
			heading = made.heading
			segments = made.segments
	_segments = segments
	path.set_path(start, heading, segments, track_width, deg_to_rad(banking_degrees()))


## How steeply its turns are banked.
func banking_degrees() -> float:
	if TrackCatalog.is_ours(layout):
		return BANKING_DEGREES[paving] * BANKING_SHARE[layout]
	var asked: float = TrackCatalog.recipe(layout).banking
	return asked if asked >= 0.0 else BANKING_DEGREES[paving] * MOD_BANKING_SHARE


## How far the grass bank behind a banked turn reaches past the track.
static func embankment_width(width: float, bank: float) -> float:
	return maxf(EMBANKMENT_WIDTH, 1.6 + width * tan(absf(bank)) / 0.6)


## Starting `run_up` metres along one of the straights.
static func _oval(straight: float, radius: float, run_up: float) -> PackedFloat64Array:
	var segments := PackedFloat64Array([straight - run_up, 0.0, PI * radius, 1.0 / radius, straight, 0.0, PI * radius, 1.0 / radius])
	if run_up > 0.0:
		segments.append_array([run_up, 0.0])
	return segments


## Straights between `corners` (x, z, radius), rounded off, starting and
## ending at `start`, which lies on the way to the first corner.
static func _from_corners(start: Vector2, corners: Array) -> PackedFloat64Array:
	var segments := PackedFloat64Array()
	var cursor := start
	for i in corners.size():
		var here := Vector2(corners[i].x, corners[i].y)
		var next: Vector2 = Vector2(corners[(i + 1) % corners.size()].x, corners[(i + 1) % corners.size()].y)
		var radius: float = corners[i].z
		var bend := (here - cursor).angle_to(next - here)  # + = right, as z points down
		var trim := radius * tan(absf(bend) * 0.5)
		segments.append_array([cursor.distance_to(here) - trim, 0.0, radius * absf(bend), -signf(bend) / radius])
		cursor = here + (next - here).normalized() * trim
	segments.append_array([cursor.distance_to(start), 0.0])
	return segments


## Length of the centreline, metres.
func lap_length() -> float:
	return path.get_lap_length()


## Point on the surface at `distance` metres from the start line, `lateral`
## metres to the right of the centreline (the outside, on an oval). Beyond
## the walls it's on the ground there.
func point_at(distance: float, lateral := 0.0) -> Vector3:
	return path.point(distance, lateral)


## Inverse of point_at for a point in this node's space: Vector2(distance
## along the lap, lateral offset from the centreline).
func track_coords(local_pos: Vector3) -> Vector2:
	return path.locate(local_pos)


## The same for a car, remembering which stretch it's on so it keeps its
## place where the track crosses itself. `at` is a point on it (default: its
## middle).
func where(body: Node3D, at := Vector3.INF) -> Vector2:
	var id := body.get_instance_id()
	if at.is_finite():
		var coords := path.locate(to_local(at), _last_along.get(id, -1.0))
		_last_along[id] = coords.x
		return coords
	# The bots, the scoring and the marshals all ask this of every car in the
	# same step.
	var here := body.global_position
	var last: Array = _last_found.get(id, [])
	if not last.is_empty() and last[0] == here:
		return last[1]
	var found := path.locate(to_local(here), _last_along.get(id, -1.0))
	_last_along[id] = found.x
	_last_found[id] = [here, found]
	return found


## Tells where() that `body` was put down at `along` metres into the lap.
func place(body: Node3D, along: float) -> void:
	_last_along[body.get_instance_id()] = fposmod(along, lap_length())
	_last_found.erase(body.get_instance_id())


## Fraction of the lap (0-1) nearest to a world position; `body` as in where().
func lap_fraction(world_pos: Vector3, body: Node3D = null) -> float:
	var along := path.locate(to_local(world_pos)).x if body == null else where(body, world_pos).x
	return clampf(along / lap_length(), 0.0, 1.0)


## Distance along the track from `distance` to the start of the next turn
## (0 if already in a turn).
func distance_to_turn(distance: float) -> float:
	return path.distance_to_turn(distance)


func is_raining() -> bool:
	return weather == Conditions.Weather.RAIN


## The grip there is today, against dry clay.
func grip_factor() -> float:
	return GRIP_FACTORS[paving] * (Conditions.RAIN_GRIP[paving] if is_raining() else 1.0)


## Fastest sensible speed at `distance`: the grip limit of the turns ahead,
## plus whatever can still be braked away before them.
func corner_speed_limit(distance: float, lateral := 0.0, grip := 0.6, braking := 5.0) -> float:
	var factor := grip_factor()
	return path.speed_limit(distance, lateral, grip * factor, braking * factor)


## Transform on the surface facing the direction of travel, leaning with it.
func transform_at(distance: float, lateral := 0.0) -> Transform3D:
	var here := point_at(distance, lateral)
	var ahead := path.direction(distance)
	var up := Vector3.UP
	if absf(lateral) <= track_width * 0.5:
		up = path.normal(distance, lateral)
		ahead = ahead.slide(up)
	return Transform3D(Basis.looking_at(ahead, up), here)


# --- For building things round it ---------------------------------------------

## The straights and turns in order: [start (m along the lap), length,
## curvature (+ = left)].
func stretches() -> Array:
	var list := []
	var begin := 0.0
	for i in range(0, _segments.size(), 2):
		list.append([begin, _segments[i], _segments[i + 1]])
		begin += _segments[i]
	return list


## Like transform_at, but upright however the track leans.
func upright_at(distance: float, lateral := 0.0) -> Transform3D:
	return Transform3D(Basis.looking_at(path.direction(distance), Vector3.UP), point_at(distance, lateral))


## Whether the wall on `side` (+1 right, -1 left) stands at `distance`: not
## where the track crosses itself, nor down the middle of the arena.
func has_wall(distance: float, side: float) -> bool:
	if layout == Layout.ARENA and side < 0.0:
		return false
	return is_clear(point_at(distance, side * (track_width * 0.5 + wall_thickness * 0.5)), distance, wall_thickness * 0.5)


## Whether that wall has spectators behind it rather than infield.
func faces_out(distance: float, side: float) -> bool:
	return not path.encloses(point_at(distance, side * (track_width * 0.5 + 2.0)))


## Metres into the infield from its edge; negative anywhere else.
func infield_depth(local_pos: Vector3) -> float:
	if not path.encloses(local_pos):
		return -1.0
	return absf(track_coords(local_pos).y) - track_width * 0.5 - wall_thickness

## Which side is outside the circuit: +1 right, -1 left, 0 neither.
func outside(distance: float) -> float:
	for side in [1.0, -1.0]:
		if faces_out(distance, side):
			return side
	return 0.0


## Whether a point beside the track at `distance` is at least `margin` metres
## off every other stretch of it.
func is_clear(point: Vector3, distance: float, margin := 0.0) -> bool:
	return path.clearance(point, distance) > track_width * 0.5 + margin


## The centreline's extent on the ground (x, z).
func bounds() -> Rect2:
	var rect := Rect2(Vector2(point_at(0.0).x, point_at(0.0).z), Vector2.ZERO)
	for i in range(1, 200):
		var p := point_at(lap_length() * i / 200.0)
		rect = rect.expand(Vector2(p.x, p.z))
	return rect


## Where the grandstand goes: the middle of its front, which way is back, and
## how long it is.
func stand() -> Dictionary:
	var half := track_width * 0.5
	if not TrackCatalog.is_ours(layout):
		return TrackCatalog.recipe(layout).stand
	match layout:
		Layout.FIGURE_EIGHT:  # in the fork, looking at the crossing
			return {"front": Vector3(-22.5, 0.0, 0.0), "back": Vector3.LEFT, "length": 24.0}
		Layout.ROAD:
			return {"front": Vector3(68.0 + half + 3.0, 0.0, -10.0), "back": Vector3.RIGHT, "length": 50.0}
		Layout.ARENA:
			return {"front": Vector3(-26.0 - 3.0, 0.0, 0.0), "back": Vector3.LEFT, "length": 36.0}
	return {"front": Vector3(-turn_radius - half - 3.0, 0.0, 0.0), "back": Vector3.LEFT, "length": straight_length * 0.6}


## The packed groove as fractions of the width: where it runs, how wide.
func groove() -> Vector2:
	if not TrackCatalog.is_ours(layout):
		return TrackCatalog.recipe(layout).groove
	match layout:
		Layout.OVAL:
			return Vector2(0.38, 0.32)
		Layout.ARENA:
			return Vector2(0.4, 0.9)
	return Vector2(0.5, 0.42)


# --- Building -----------------------------------------------------------------

func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_pending:
		return
	_rebuild_pending = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_pending = true  # so that setting the shape doesn't queue another
	_shape_path()
	_rebuild_pending = false
	_last_along.clear()
	_last_found.clear()
	wall_places.clear()
	for child in get_children():
		child.free()
	wear = TrackWear.new()
	wear.name = "Wear"
	wear.track = self
	add_child(wear)
	if paving != Paving.PAVED and Photoreal.on("ground"):
		wear.lines = TyreLines.create(track_width, lap_length())
		wear.add_child(wear.lines)
		var earlier := RandomNumberGenerator.new()
		earlier.seed = 7
		wear.lines.drive_in(groove(), layout == Layout.ARENA, 8 if paving == Paving.SNOW else 1, earlier)
	ruts = null
	_build_ground()
	_build_track_surface()
	_build_walls(track_width * 0.5 + wall_thickness * 0.5, "OuterWall")
	if layout != Layout.ARENA:
		_build_walls(-track_width * 0.5 - wall_thickness * 0.5, "InnerWall")
	_build_racing_line()
	var details := TrackDetails.new()
	details.name = "Details"
	add_child(details)
	details.build(self)


func _build_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.set_meta("dh_surface", SURFACE_PACKED_DIRT)
	var ground := TrackGround.build(self)
	body.set_meta("dh_ground_map", ground)
	if not Engine.is_editor_hint():
		ground.make_ruts(is_raining())
	if ground.has_ruts():
		ruts = TrackRuts.create(ground)
		add_child(ruts)
	var shape := BoxShape3D.new()
	shape.size = Vector3(600.0, 2.0, 600.0)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = -1.0
	body.add_child(collider)
	# The visible ground runs on well past the collider so it meets the sky's
	# horizon in the fog instead of ending at an edge.
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(3000.0, 3000.0)
	var visual := MeshInstance3D.new()
	visual.name = "Fairground"
	visual.mesh = mesh
	visual.material_override = SurfaceMaterials.fairground(paving == Paving.SNOW)
	body.add_child(visual)
	add_child(body)
	if banking_degrees() > 0.0:
		_build_banking(body)


## The banked turns: what the cars drive on (the flat ground runs underneath)
## and the grass bank behind the wall.
func _build_banking(body: StaticBody3D) -> void:
	var half := track_width * 0.5
	var steps := int(lap_length() / 1.5)
	var faces := PackedVector3Array()
	var slope := SurfaceTool.new()
	slope.begin(Mesh.PRIMITIVE_TRIANGLES)
	slope.set_smooth_group(0)
	var across: Array[float] = []
	var reach := embankment_width(track_width, deg_to_rad(banking_degrees()))
	for i in 7:
		across.append(lerpf(-half, half, i / 6.0))
	for i in steps:
		var d0 := lap_length() * i / steps
		var d1 := lap_length() * (i + 1) / steps
		var raised := path.lift(d0) > 0.0 or path.lift(d1) > 0.0  # a rounded dip
		if not raised and absf(path.bank(d0)) < 1e-4 and absf(path.bank(d1)) < 1e-4:
			continue
		for k in across.size() - 1:
			_add_quad(faces, d0, d1, across[k], across[k + 1])
		# The high side: a level footing for the wall, then down to the ground.
		# A rounded dip has lifted the low side off the ground too.
		var side := signf(path.bank(d0) + path.bank(d1))
		var bank := PackedVector3Array()
		for strip in [[half, half + 1.4], [half + 1.4, half + reach]]:
			if side > 0.0 or raised:
				_add_quad(bank, d0, d1, strip[0], strip[1])
			if side <= 0.0 or raised:
				_add_quad(bank, d0, d1, -strip[1], -strip[0])
		faces.append_array(bank)
		for vertex in bank:
			slope.add_vertex(vertex + Vector3.UP * 0.005)
	if faces.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.name = "Banking"
	collider.shape = shape
	body.add_child(collider)
	slope.index()
	slope.generate_normals()
	var visual := MeshInstance3D.new()
	visual.name = "Embankment"
	visual.mesh = slope.commit()
	visual.material_override = SurfaceMaterials.embankment(paving == Paving.SNOW)
	body.add_child(visual)


## Two triangles facing up, between two distances and two laterals.
func _add_quad(faces: PackedVector3Array, d0: float, d1: float, left: float, right: float) -> void:
	var a := point_at(d0, left)
	var b := point_at(d0, right)
	var c := point_at(d1, left)
	var d := point_at(d1, right)
	faces.append_array([a, c, b, b, c, d])


func _build_track_surface() -> void:
	# UV.x runs across the track (0 left, 1 right; inner and outer on an oval)
	# and UV.y along the lap (0-1), which the shaders and the tyre-wear map
	# use. COLOR.r and .g fade out the dirt piled against the right and left
	# walls where there is no wall.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := int(lap_length() / (2.0 if layout != Layout.ARENA else 1.0))
	var columns := 6
	var half := track_width * 0.5
	for i in steps + 1:
		var f := float(i) / steps
		var d := lap_length() * f
		for k in columns + 1:
			var u := float(k) / columns
			var at := point_at(d, lerpf(-half, half, u))
			var walled := smoothstep(half - 1.0, half + 3.0, path.clearance(at, d))
			# Where it crosses itself one stretch has to lie on top.
			at.y += 0.01 + (0.012 * (1.0 - walled) if _on_top(d) else 0.0)
			st.set_normal(path.normal(d, lerpf(-half, half, u)))
			st.set_uv(Vector2(u, f))
			st.set_color(Color(walled, 0.0 if layout == Layout.ARENA else walled, 0.0))
			st.add_vertex(at)
	for i in steps:
		for k in columns:
			var a := i * (columns + 1) + k
			var c := a + columns + 1
			# Clockwise seen from above: Godot's front faces.
			for index in [a, c, a + 1, a + 1, c, c + 1]:
				st.add_index(index)
	st.generate_tangents()
	var visual := MeshInstance3D.new()
	visual.name = "TrackSurface"
	visual.mesh = st.commit()
	var material: ShaderMaterial
	match paving:
		Paving.PAVED:
			material = SurfaceMaterials.asphalt(wear.texture())
		Paving.SNOW:
			material = SurfaceMaterials.snow_track(wear.texture())
		_:
			material = SurfaceMaterials.track(wear.texture())
	material.set_shader_parameter("lap_length", lap_length())
	material.set_shader_parameter("track_width", track_width)
	material.set_shader_parameter("groove_center", groove().x)
	material.set_shader_parameter("groove_width", groove().y)
	material.set_shader_parameter("start_line", layout != Layout.ARENA)
	if is_raining():
		SurfaceMaterials.soak(material, paving)
	if ruts != null:
		ruts.apply(material)
	if wear.lines != null:
		wear.lines.apply(material)
	visual.material_override = material
	add_child(visual)


## Whether this is the later of the two stretches at a crossing.
func _on_top(distance: float) -> bool:
	if TrackCatalog.is_ours(layout):
		return layout == Layout.FIGURE_EIGHT and distance > 0.4 * lap_length()
	for crossing in TrackCatalog.recipe(layout).crossings:
		if absf(distance - crossing) < track_width * 1.5 + 6.0:
			return true
	return false


func _build_walls(lateral: float, wall_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.set_meta("dh_surface", SURFACE_CONCRETE)
	var physics := PhysicsMaterial.new()
	physics.friction = 0.25
	physics.bounce = 0.15
	body.physics_material_override = physics

	var length := 0.0
	for i in 200:
		length += point_at(lap_length() * i / 200.0, lateral).distance_to(point_at(lap_length() * (i + 1) / 200.0, lateral))
	var count := int(ceil(length / WALL_SEGMENT_LENGTH))
	var tall := wall_height + WALL_FOOTING
	var places: Array[Transform3D] = []
	for i in count:
		# Walk the centreline so segment ends line up with the wall's own path.
		var d0 := lap_length() * i / count
		var d1 := lap_length() * (i + 1) / count
		var p0 := point_at(d0, lateral)
		var p1 := point_at(d1, lateral)
		if not has_wall((d0 + d1) * 0.5, signf(lateral)):
			continue  # the track crosses here
		var mid := (p0 + p1) * 0.5 + Vector3.UP * (tall * 0.5 - WALL_FOOTING)
		var seg_len := p0.distance_to(p1) + 0.15
		var xform := Transform3D.IDENTITY.looking_at(p1 - p0, Vector3.UP)
		xform.origin = mid

		var shape := BoxShape3D.new()
		shape.size = Vector3(wall_thickness, tall, seg_len)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.transform = xform
		body.add_child(collider)
		places.append(xform.scaled_local(Vector3(1.0, 1.0, seg_len)))
	wall_places.append_array(places)
	if PhotorealFair.on():
		body.add_child(PhotorealWalls.build(places, signf(lateral), wall_thickness, wall_height, WALL_FOOTING, TrackDetails.lettered(self), paving))
		add_child(body)
		return
	var box := BoxMesh.new()
	box.size = Vector3(wall_thickness, tall, 1.0)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = places.size()
	for i in places.size():
		multimesh.set_instance_transform(i, places[i])

	var visual := MultiMeshInstance3D.new()
	visual.multimesh = multimesh
	visual.material_override = SurfaceMaterials.wall()
	body.add_child(visual)
	add_child(body)


func _build_racing_line() -> void:
	racing_line = Path3D.new()
	racing_line.name = "RacingLine"
	var curve := Curve3D.new()
	curve.bake_interval = 0.5
	var steps := int(lap_length() / 2.0)
	for i in steps + 1:  # repeat the first point to close the loop
		curve.add_point(point_at(lap_length() * i / steps))
	racing_line.curve = curve
	add_child(racing_line)
