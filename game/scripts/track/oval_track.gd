# SPDX-License-Identifier: GPL-3.0-or-later
# Procedural greybox dirt oval: two straights joined by semicircular turns,
# in clay or asphalt, concrete walls inside and out, and a racing line (Path3D) for lap progress
# and, later, the truck's route. Rebuilt on load, never saved into the scene.
@tool
class_name OvalTrack
extends Node3D

const SURFACE_PACKED_DIRT := 1  # the groomed racing surface
const SURFACE_CONCRETE := 4
const WALL_SEGMENT_LENGTH := 3.0

enum Paving { DIRT, PAVED }
const PAVING_NAMES := ["Dirt", "Paved"]
const PAVED_GRIP := 1.18

@export var paving := Paving.DIRT:
	set(v):
		paving = v
		_queue_rebuild()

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

var racing_line: Path3D
## Tyre marks painted into a texture the track shader reads.
var wear: TrackWear
var _rebuild_pending := false


func _ready() -> void:
	_rebuild()


## Length of the centreline, metres.
func lap_length() -> float:
	return 2.0 * straight_length + TAU * turn_radius


## Point on the centreline at `distance` metres from the start line, offset
## sideways by `lateral` metres (positive = outside of the oval).
func point_at(distance: float, lateral := 0.0) -> Vector3:
	var d := fposmod(distance, lap_length())
	var half := straight_length * 0.5
	var r := turn_radius + lateral
	# Segment 1: right-hand straight, heading -Z.
	if d < straight_length:
		return Vector3(turn_radius + lateral, 0.0, half - d)
	d -= straight_length
	# Segment 2: far turn around (0, 0, -half).
	var turn := PI * turn_radius
	if d < turn:
		var a := d / turn_radius
		return Vector3(cos(a) * r, 0.0, -half - sin(a) * r)
	d -= turn
	# Segment 3: left-hand straight, heading +Z.
	if d < straight_length:
		return Vector3(-turn_radius - lateral, 0.0, -half + d)
	d -= straight_length
	# Segment 4: near turn around (0, 0, +half).
	var b := d / turn_radius
	return Vector3(-cos(b) * r, 0.0, half + sin(b) * r)


## Inverse of point_at for a point in this node's space: Vector2(distance
## along the lap, lateral offset from the centreline).
func track_coords(local_pos: Vector3) -> Vector2:
	var half := straight_length * 0.5
	var x := local_pos.x
	var z := local_pos.z
	if absf(z) <= half:
		if x >= 0.0:
			return Vector2(half - z, x - turn_radius)
		return Vector2(straight_length + PI * turn_radius + (z + half), -x - turn_radius)
	if z < -half:
		var a := atan2(-(z + half), x)
		return Vector2(straight_length + a * turn_radius, Vector2(x, z + half).length() - turn_radius)
	var b := atan2(z - half, -x)
	return Vector2(2.0 * straight_length + PI * turn_radius + b * turn_radius, Vector2(x, z - half).length() - turn_radius)


## Distance along the track from `distance` to the start of the next turn
## (0 if already in a turn).
func distance_to_turn(distance: float) -> float:
	var d := fposmod(distance, lap_length())
	var turn := PI * turn_radius
	var segment_starts := [0.0, straight_length, straight_length + turn, 2.0 * straight_length + turn]
	if d < segment_starts[1]:
		return segment_starts[1] - d
	if d < segment_starts[2]:
		return 0.0
	if d < segment_starts[3]:
		return segment_starts[3] - d
	return 0.0


## Fastest sensible speed at `distance`: the turn's grip limit, plus whatever
## can still be braked away before the next turn.
func corner_speed_limit(distance: float, lateral := 0.0, grip := 0.6, braking := 5.0) -> float:
	if paving == Paving.PAVED:
		# Callers plan for clay; asphalt gives about a fifth more.
		grip *= PAVED_GRIP
		braking *= PAVED_GRIP
	var turn_speed := sqrt(grip * 9.81 * maxf(turn_radius + lateral, 5.0))
	return sqrt(turn_speed * turn_speed + 2.0 * braking * distance_to_turn(distance))


## Transform on the centreline facing the direction of travel.
func transform_at(distance: float, lateral := 0.0) -> Transform3D:
	var here := point_at(distance, lateral)
	var ahead := point_at(distance + 0.5, lateral)
	return Transform3D.IDENTITY.looking_at(ahead - here, Vector3.UP).translated(here)


## Fraction of a lap (0..1) for the point on the track closest to `world_pos`.
func lap_fraction(world_pos: Vector3) -> float:
	# Exact, and far cheaper than searching the racing line's curve: this is
	# asked for every car several times a physics step.
	return clampf(track_coords(to_local(world_pos)).x / lap_length(), 0.0, 1.0)


func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_pending:
		return
	_rebuild_pending = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_pending = false
	for child in get_children():
		child.free()
	wear = TrackWear.new()
	wear.name = "Wear"
	wear.track = self
	add_child(wear)
	_build_ground()
	_build_track_surface()
	_build_walls(track_width * 0.5 + wall_thickness * 0.5, "OuterWall")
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
	body.set_meta("dh_ground_map", TrackGround.build(self))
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
	visual.mesh = mesh
	visual.material_override = SurfaceMaterials.fairground()
	body.add_child(visual)
	add_child(body)


func _build_track_surface() -> void:
	# UV.x runs across the track (0 inner, 1 outer) and UV.y along the lap
	# (0-1), which the dirt shader and the tyre-wear map use.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var steps := int(lap_length() / 2.0)
	var half := track_width * 0.5
	for i in steps:
		var f0 := float(i) / steps
		var f1 := float(i + 1) / steps
		var a := point_at(lap_length() * f0, -half) + Vector3.UP * 0.01
		var b := point_at(lap_length() * f0, half) + Vector3.UP * 0.01
		var c := point_at(lap_length() * f1, -half) + Vector3.UP * 0.01
		var d := point_at(lap_length() * f1, half) + Vector3.UP * 0.01
		# Clockwise seen from above: Godot's front faces.
		for corner in [[a, Vector2(0, f0)], [c, Vector2(0, f1)], [b, Vector2(1, f0)], [b, Vector2(1, f0)], [c, Vector2(0, f1)], [d, Vector2(1, f1)]]:
			st.set_uv(corner[1])
			st.add_vertex(corner[0])
	st.generate_tangents()
	var visual := MeshInstance3D.new()
	visual.name = "TrackSurface"
	visual.mesh = st.commit()
	var material := SurfaceMaterials.asphalt(wear.texture()) if paving == Paving.PAVED else SurfaceMaterials.track(wear.texture())
	material.set_shader_parameter("lap_length", lap_length())
	material.set_shader_parameter("track_width", track_width)
	visual.material_override = material
	add_child(visual)


func _build_walls(lateral: float, wall_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = wall_name
	body.set_meta("dh_surface", SURFACE_CONCRETE)
	var physics := PhysicsMaterial.new()
	physics.friction = 0.25
	physics.bounce = 0.15
	body.physics_material_override = physics

	var radius := absf(turn_radius + lateral)
	var length := lap_length() if is_zero_approx(lateral) else 2.0 * straight_length + TAU * radius
	var count := int(ceil(length / WALL_SEGMENT_LENGTH))
	var box := BoxMesh.new()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = count
	box.size = Vector3(wall_thickness, wall_height, 1.0)

	for i in count:
		# Walk the centreline so segment ends line up with the wall's own path.
		var d0 := lap_length() * i / count
		var d1 := lap_length() * (i + 1) / count
		var p0 := point_at(d0, lateral)
		var p1 := point_at(d1, lateral)
		var mid := (p0 + p1) * 0.5 + Vector3.UP * wall_height * 0.5
		var seg_len := p0.distance_to(p1) + 0.15
		var xform := Transform3D.IDENTITY.looking_at(p1 - p0, Vector3.UP)
		xform.origin = mid

		var shape := BoxShape3D.new()
		shape.size = Vector3(wall_thickness, wall_height, seg_len)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.transform = xform
		body.add_child(collider)
		multimesh.set_instance_transform(i, xform.scaled_local(Vector3(1.0, 1.0, seg_len)))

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
