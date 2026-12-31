# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the fairground of the photoreal trial (--photoreal=fair) out of
# models: stand, lamps, fence, stalls, wheel and what lies about. FairDressing
# still decides where things go, how bright they are and what's lit; it hands
# over here only for what they look like. Nothing here is solid.
class_name PhotorealFairground
extends RefCounted

const CHAIN_LINK := preload("res://shaders/photoreal/chain_link.gdshader")
## Things that never stop moving.
const MOVING := &"photoreal_moving"
const BULB := preload("res://shaders/photoreal/bulb.gdshader")
const FLAG := preload("res://shaders/photoreal/flag.gdshader")
const STAND_BAY := 3.0
const ROOF_BAY := 6.0
const WHEEL_RADIUS := 16.0
const GONDOLAS := 16
const GONDOLA_PAINTS := [Color(0.42, 0.03, 0.025), Color(0.55, 0.34, 0.04), Color(0.03, 0.14, 0.3), Color(0.05, 0.22, 0.12)]


# --- The stand --------------------------------------------------------------

## `root` gets the seating and the roof; `place` stands at the middle of the
## first tier, Z running back from the track.
static func grandstand(root: Node3D, place: Transform3D, length: float) -> void:
	root.add_child(_row("Seating", "stand_bay", place, length, STAND_BAY))
	root.add_child(_row("Roof", "roof_bay", place, length + 2.0, ROOF_BAY))
	for side: float in [-1.0, 1.0]:
		var end := PhotorealFair.instance("stand_end", place)
		# The same end turned inside out for the other side, so mirrored.
		if side > 0.0:
			end.transform = place * Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), Vector3(length * 0.5, 0.0, 0.0))
		else:
			end.transform = place.translated_local(Vector3(-length * 0.5, 0.0, 0.0))
		root.add_child(end)


	# The announcer sits over the middle, on the roof.
	var box := PhotorealFair.instance("press_box", place)
	var board := StandardMaterial3D.new()
	board.albedo_texture = load(PhotorealFair.FOLDER + "textures/stand_name.jpg")
	board.roughness = 0.75
	_replace(box, "stand_name", board)
	root.add_child(box)
	var flying := ShaderMaterial.new()
	flying.shader = FLAG
	for x: float in [-4.75, 4.75]:
		var flag := PhotorealFair.instance("pennant", place.translated_local(Vector3(x, 12.15, -0.85)))
		flag.material_override = flying
		flag.add_to_group(MOVING)
		root.add_child(flag)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var dropped: Array[Transform3D] = []
	for i in int(length * 3.0):
		var tier := rng.randi_range(0, FairDressing.STAND_TIERS - 1)
		var at := Vector3(rng.randf_range(-0.5, 0.5) * length, 0.8 + tier * 0.6 + 0.004, tier * 1.2 + rng.randf_range(-0.45, 0.4))
		dropped.append(place * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), at))
	var litter := many("Litter", PhotorealFair.model("litter"), dropped)
	litter.visibility_range_end = 30.0
	litter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(litter)


## Bays side by side along X, stretched a little to come out even.
static func _row(node_name: String, title: String, place: Transform3D, length: float, bay: float) -> MultiMeshInstance3D:
	var count := maxi(1, roundi(length / bay))
	var stretch := length / (count * bay)
	var places: Array[Transform3D] = []
	for i in count:
		var x := ((i + 0.5) / count - 0.5) * length
		places.append(place * Transform3D(Basis.from_scale(Vector3(stretch, 1.0, 1.0)), Vector3(x, 0.0, 0.0)))
	return many(node_name, PhotorealFair.model(title), places)


# --- Lamps ------------------------------------------------------------------

static func tower(pole: Node3D, head: Node3D, energy: float) -> void:
	pole.add_child(PhotorealFair.instance("tower"))
	var lamps := PhotorealFair.instance("tower_head")
	_replace(lamps, "lamp", _lamp(Color(1.0, 0.95, 0.85), energy))
	head.add_child(lamps)


## Glass that's lit from behind when `energy` isn't 0.
static func _lamp(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.62, 0.63, 0.62)
	material.metallic = 0.4
	material.roughness = 0.12
	material.emission_enabled = energy > 0.0
	material.emission = color
	material.emission_energy_multiplier = energy
	return material


static func _replace(node: MeshInstance3D, title: String, material: Material) -> void:
	for i in node.mesh.get_surface_count():
		if PhotorealFair.made_of(node.mesh, i) == title:
			node.set_surface_override_material(i, material)


## A bulb hanging from its socket, `radius` across the glass.
static func bulb(radius: float) -> ArrayMesh:
	const SIDES := 10
	# Outward and down, in radii; glass from the fourth on.
	var outline := [Vector2(0.0, 1.3), Vector2(0.52, 1.3), Vector2(0.55, 0.45), Vector2(0.5, 0.45), Vector2(0.8, 0.05), Vector2(1.0, -0.5), Vector2(0.85, -1.05), Vector2(0.45, -1.4), Vector2(0.0, -1.5)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in outline.size():
		var before: Vector2 = outline[maxi(i - 1, 0)]
		var after: Vector2 = outline[mini(i + 1, outline.size() - 1)]
		var slope := (after - before).normalized()
		for k in SIDES + 1:
			var a := TAU * k / SIDES
			st.set_color(Color.BLACK if i < 3 else Color.WHITE)
			st.set_normal(Vector3(-slope.y * cos(a), slope.x, -slope.y * sin(a)).normalized())
			st.add_vertex(Vector3(outline[i].x * cos(a), outline[i].y, outline[i].x * sin(a)) * radius)
	for i in outline.size() - 1:
		for k in SIDES:
			var a := i * (SIDES + 1) + k
			var b := a + SIDES + 1
			for index in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(index)
	return st.commit()


# --- Fence ------------------------------------------------------------------

static func chain_link() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CHAIN_LINK
	material.set_shader_parameter("weave", load(PhotorealFair.FOLDER + "textures/chain_link.webp"))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return material


# --- Stalls -----------------------------------------------------------------

## `which` of the lettered boards; `lamps` 0-1, how lit up the fair is.
static func booth(root: Node3D, which: int, color: Color, lamps: float) -> void:
	const BOARDS := 5
	var stall := PhotorealFair.instance("booth")
	root.add_child(stall)
	var canvas := PhotorealFair.painted("canvas_b", Color(color.r, color.g, color.b).lerp(Color(0.3, 0.05, 0.03), 0.35) * 0.55)
	_replace(stall, "canvas_a", canvas)
	var board := StandardMaterial3D.new()
	board.albedo_texture = load(PhotorealFair.FOLDER + "textures/stalls.jpg")
	board.uv1_scale = Vector3(1.0, 1.0 / BOARDS, 1.0)
	board.uv1_offset = Vector3(0.0, float(which % BOARDS) / BOARDS, 0.0)
	board.roughness = 0.55
	board.emission_enabled = lamps > 0.0
	board.emission_texture = board.albedo_texture
	board.emission_energy_multiplier = 0.7 * lamps
	_replace(stall, "lettering", board)
	_replace(stall, "bulb", _lamp(Color(1.0, 0.72, 0.38), 7.0 * lamps))
	_replace(stall, "strip_lamp", _lamp(Color(1.0, 0.85, 0.65), 2.0 + 2.0 * lamps))


# --- Ferris wheel -----------------------------------------------------------

## The gondolas, for hang_gondolas to move.
static func ferris_wheel(stand: Node3D, turning: Node3D) -> Array[MultiMeshInstance3D]:
	stand.add_child(PhotorealFair.instance("wheel_frame"))
	var spokes := PhotorealFair.instance("wheel")
	spokes.add_to_group(MOVING)
	turning.add_child(spokes)
	var gondolas: Array[MultiMeshInstance3D] = []
	for paint: Color in GONDOLA_PAINTS:
		var mesh := PhotorealFair.model("gondola").duplicate() as ArrayMesh
		for i in mesh.get_surface_count():
			if PhotorealFair.made_of(mesh, i) == "gondola":
				mesh.surface_set_material(i, PhotorealFair.painted("gondola", paint))
		var places: Array[Transform3D] = []
		places.resize(GONDOLAS / GONDOLA_PAINTS.size())
		places.fill(Transform3D.IDENTITY)
		var some := many("Gondolas%d" % gondolas.size(), mesh, places)
		some.position = turning.position
		some.custom_aabb = AABB(Vector3(-18.0, -20.0, -2.0), Vector3(36.0, 38.0, 4.0))
		some.add_to_group(MOVING)
		# Placed every frame, not every physics tick.
		some.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		stand.add_child(some)
		gondolas.append(some)
	hang_gondolas(gondolas, turning.rotation.z)
	return gondolas


## They go round with the wheel but stay upright.
static func hang_gondolas(gondolas: Array[MultiMeshInstance3D], angle: float) -> void:
	for i in GONDOLAS:
		gondolas[i % gondolas.size()].multimesh.set_instance_transform(i / gondolas.size(), gondola_at(i, angle))


static func gondola_at(i: int, angle: float) -> Transform3D:
	var a := angle + TAU * i / GONDOLAS
	return Transform3D(Basis.IDENTITY, Vector3(cos(a), sin(a), 0.0) * WHEEL_RADIUS)


# --- Parked cars ------------------------------------------------------------

const CARS := ["sedan", "wagon", "pickup"]


## `spots` as FairDressing hands them out, a list for each of three kinds.
static func parking(fair: Node3D, spots: Array, paints: Array, rng: RandomNumberGenerator) -> void:
	var covered: Array[Transform3D] = []
	for k in CARS.size():
		var places: Array[Transform3D] = []
		for spot: Transform3D in spots[k]:
			if rng.randf() < 0.05:
				covered.append(spot)  # somebody's pride and joy
			else:
				places.append(spot)
		var cars := many("ParkedCars%d" % k, PhotorealFair.model(CARS[k]), places, true)
		for i in places.size():
			cars.multimesh.set_instance_custom_data(i, Color(paints[rng.randi_range(0, paints.size() - 1)], rng.randf()))
		fair.add_child(cars)
	fair.add_child(many("CoveredCars", PhotorealFair.prop("covered_car"), covered))


# --- Odds and ends ----------------------------------------------------------

## What stands about round a stall: [prop, x, z, degrees], with the stall's
## front toward -Z.
const ROUND_A_STALL := [
	["metal_trash_can", 2.6, -1.9, 20.0], ["wooden_picnic_table", 5.2, -1.6, 12.0], ["portable_generator", -2.7, 1.2, 95.0],
	["plastic_monobloc_chair_01", 3.3, 1.0, 215.0], ["wooden_crate_02", -2.75, -0.3, 4.0], ["trashbag", 2.5, 1.3, 70.0],
	["trashbag", 2.95, 1.6, 200.0], ["barrel_03", -2.6, 2.3, 0.0], ["plastic_monobloc_chair_01", 7.1, -2.6, 100.0],
]
const ROUND_A_TOWER := [["utility_box_01", 1.0, 0.7, 180.0], ["barrel_01", -1.0, 0.8, 40.0], ["barrel_03", -1.5, 0.3, 130.0]]


## A lamp keeps its shadow map until something casting into it moves. The
## wheel and the flags always do, and had every lamp redraw every frame.
static func still_lamp_shadows(fair: Node) -> void:
	for node: GeometryInstance3D in fair.find_children("*", "GeometryInstance3D", true, false):
		if node.is_in_group(MOVING):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Who's waiting or eating round a stall: [x, z, degrees they face].
const ROUND_THE_COUNTER := [[-0.5, -2.9, 180.0], [0.25, -3.5, 170.0], [0.9, -4.3, 195.0], [-1.7, -3.7, 120.0], [-2.5, -3.9, -75.0], [4.3, -3.6, 200.0], [6.9, -0.4, 100.0]]


## The big tents by the wheel, and people at the stalls.
static func fairgoers(fair: Node3D, stalls: Array[Transform3D], free: Callable) -> void:
	var spots: Array[Transform3D] = []
	for i in stalls.size():
		for k in ROUND_THE_COUNTER.size():
			if (i * 3 + k * 2) % 7 == 0:
				continue  # not the same queue at every stall
			var spot: Array = ROUND_THE_COUNTER[k]
			var at := stalls[i] * Transform3D(Basis(Vector3.UP, deg_to_rad(spot[2] + 17.0 * sin(i * 5.0 + k))), Vector3(spot[0] + 0.25 * sin(i * 3.0 + k * 2.0), 0.0, spot[1] + 0.2 * cos(i + k * 3.0)))
			if free.call(at.origin):
				spots.append(at)
	if not spots.is_empty():
		PhotorealFair.stand_people(fair, spots)


const TENT_CORNERS: Array[Vector3] = [Vector3.ZERO, Vector3(-9, 0, -6.5), Vector3(9, 0, -6.5), Vector3(9, 0, 6.5), Vector3(-9, 0, 6.5)]


## Marquees either side of the wheel, `center` its foot. `free` says whether a
## spot on the ground is clear of the track and the stand.
static func tents(fair: Node3D, center: Vector3, lamps: float, free: Callable) -> void:
	for place: Array in [[-31.0, 3.0, 12.0], [29.0, -5.0, -20.0], [47.0, 8.0, 35.0], [-52.0, -8.0, 0.0]]:
		var at := Transform3D(Basis(Vector3.UP, deg_to_rad(place[2])), center + Vector3(place[0], 0.0, place[1]))
		# Out to the stakes: layouts differ in how near the wheel the track runs.
		if not TENT_CORNERS.all(func(corner: Vector3) -> bool: return free.call(at * corner)):
			continue
		var tent := PhotorealFair.instance("tent", at)
		_replace(tent, "tent_lamp", _lamp(Color(1.0, 0.72, 0.4), 6.0 * lamps))
		fair.add_child(tent)


## `free` says whether a spot (world) is clear of the track and the stand.
static func clutter(fair: Node3D, stalls: Array[Transform3D], towers: Array[Transform3D], free: Callable) -> void:
	var places := {}
	for kind: Array in [[stalls, ROUND_A_STALL, 1], [towers, ROUND_A_TOWER, 2]]:
		for i in range(0, kind[0].size(), kind[2]):
			var side := 1.0 if i % 2 == 0 else -1.0
			for thing: Array in kind[1]:
				var at: Transform3D = kind[0][i] * Transform3D(Basis(Vector3.UP, deg_to_rad(thing[3] + i * 23.0 * float(kind[2]))), Vector3(thing[1] * side, 0.0, thing[2]))
				if free.call(at.origin):
					places.get_or_add(thing[0], []).append(at)
	for title: String in places:
		var at: Array[Transform3D] = []
		at.assign(places[title])
		var some := many("Clutter_" + title, PhotorealFair.prop(title), at)
		some.visibility_range_end = 140.0
		fair.add_child(some)


static func many(node_name: String, mesh: Mesh, places: Array[Transform3D], custom := false) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = custom
	multimesh.mesh = mesh
	multimesh.instance_count = places.size()
	for i in places.size():
		multimesh.set_instance_transform(i, places[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = multimesh
	return node
