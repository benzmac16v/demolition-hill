# SPDX-License-Identifier: GPL-3.0-or-later
# What monster trucks play on in the derby arena: two dirt ramps, each with a
# row of junk cars behind it, side by side and driven opposite ways, and a row
# on the flat between them. The ramps are built here, the same everywhere; the
# junk is ordinary cars that the round spawns in junk_place().
class_name StuntCourse
extends Node3D

const MOST_JUNK := 10
## Metres, arena space: nose to tail of the arena is z, +-39; across is x, +-26.
const LANE := 7.5
const RAMP_LENGTH := 7.0
const RAMP_HEIGHT := 1.7
const RAMP_WIDTH := 5.6
const RAMP_FOOT := 15.0    # where a lane's ramp begins, from the middle
const SIDE_SLOPE := 1.3    # m out at the foot for the ramp's height
const ROW_GAP := 2.35      # between the cars in a row, middle to middle
const ROWS := 3            # cars in a row
const PACKED_DIRT := 1


## Where junk car number `index` stands, in the arena's space.
static func junk_place(index: int) -> Transform3D:
	if index < ROWS * 2:
		var lane := index % 2
		var way := lane_way(lane)
		# Broadside behind the ramp, and off to one side, so that one wheel goes
		# over the roof and the other over the trunk.
		var at := lane_start(lane) + way * (RAMP_LENGTH + 2.0 + (index / 2) * ROW_GAP)
		at += way.cross(Vector3.UP) * (0.9 if index / 2 % 2 == 0 else -0.5)
		return Transform3D(Basis.looking_at(way.cross(Vector3.UP), Vector3.UP), at)
	# The rest in a row down the middle, on the flat, for both directions.
	var along := (index - ROWS * 2 - (MOST_JUNK - ROWS * 2 - 1) * 0.5) * (ROW_GAP + 0.5)
	return Transform3D(Basis(Vector3.UP, PI * 0.5 if index % 2 == 0 else -PI * 0.5), Vector3(0.5 if index % 2 == 0 else -0.5, 0.0, along))


## Where truck `slot` of `count` waits: at the two ends by turns, facing the
## course, so that nobody has to cross it to begin.
static func truck_place(slot: int, count: int) -> Transform3D:
	var end := 1.0 if slot % 2 == 0 else -1.0
	var here := (count + 1) / 2 if slot % 2 == 0 else count / 2
	var x := (slot / 2 - (here - 1) * 0.5) * minf(12.0, 38.0 / maxf(here - 1, 1.0))
	return Transform3D(Basis(Vector3.UP, 0.0 if end > 0.0 else PI), Vector3(x * end, 0.0, 29.0 * end))


## The foot of a lane's ramp.
static func lane_start(lane: int) -> Vector3:
	return Vector3(-LANE, 0.0, RAMP_FOOT) if lane == 0 else Vector3(LANE, 0.0, -RAMP_FOOT)


## Which way it's driven.
static func lane_way(lane: int) -> Vector3:
	return Vector3.FORWARD if lane == 0 else Vector3.BACK


static func build(track: RaceTrack) -> StuntCourse:
	var course := StuntCourse.new()
	course.name = "StuntCourse"
	track.add_child(course)
	var clay := SurfaceMaterials.pbr("ground037", 0.0, 0.45, Color(0.36, 0.31, 0.29))
	clay.metallic_specular = 0.2  # dry, not wet
	if track.paving == RaceTrack.Paving.SNOW:
		clay = SurfaceMaterials.fresh_snow()
	for lane in 2:
		course._add_ramp(lane, clay)
	return course


func _add_ramp(lane: int, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = "Ramp%d" % lane
	body.set_meta("dh_surface", PACKED_DIRT)
	body.transform = Transform3D(Basis.looking_at(lane_way(lane), Vector3.UP), lane_start(lane))
	var shape := ConvexPolygonShape3D.new()
	shape.points = _corners()
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var visual := MeshInstance3D.new()
	visual.mesh = _heap(lane)
	visual.material_override = material
	body.add_child(visual)
	add_child(body)


static func _corners() -> PackedVector3Array:
	var half := RAMP_WIDTH * 0.5
	return PackedVector3Array([Vector3(-half, 0, 0), Vector3(half, 0, 0), Vector3(-half, RAMP_HEIGHT, -RAMP_LENGTH), Vector3(half, RAMP_HEIGHT, -RAMP_LENGTH),
		Vector3(-half - SIDE_SLOPE, 0, -RAMP_LENGTH), Vector3(half + SIDE_SLOPE, 0, -RAMP_LENGTH),
		Vector3(-half, 0, -RAMP_LENGTH - 0.9), Vector3(half, 0, -RAMP_LENGTH - 0.9)])


## The same, as dirt lies: lumpy, trodden smooth up the middle.
static func _heap(seed_value: int) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 3
	noise.frequency = 0.9
	const ACROSS := 44
	const ALONG := 48
	var half := RAMP_WIDTH * 0.5
	var wide := half + SIDE_SLOPE + 0.6
	var long := RAMP_LENGTH + 1.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for j in ALONG + 1:
		for i in ACROSS + 1:
			var x := lerpf(-wide, wide, i / float(ACROSS))
			var z := lerpf(0.4, -long, j / float(ALONG))
			var along := clampf(-z / RAMP_LENGTH, 0.0, 1.0)
			var top := RAMP_HEIGHT * along
			top -= maxf(-z - RAMP_LENGTH, 0.0) * RAMP_HEIGHT / 0.9
			top = minf(top, (half + SIDE_SLOPE * along - absf(x)) * RAMP_HEIGHT / SIDE_SLOPE)
			var rough := smoothstep(half - 0.9, half + 0.3, absf(x)) + smoothstep(RAMP_LENGTH - 0.3, RAMP_LENGTH + 0.3, -z)
			var y := top + noise.get_noise_2d(x * 2.0, z * 2.0) * (0.03 + 0.16 * minf(rough, 1.0))
			st.set_uv(Vector2(x, z) * 0.45)
			st.add_vertex(Vector3(x, maxf(y, -0.05), z))
	for j in ALONG:
		for i in ACROSS:
			var a := j * (ACROSS + 1) + i
			for corner: int in [a, a + ACROSS + 1, a + 1, a + 1, a + ACROSS + 1, a + ACROSS + 2]:
				st.add_index(corner)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()
