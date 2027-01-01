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
const RUTS := preload("res://shaders/photoreal/ruts.gdshader")
const FLAG := preload("res://shaders/photoreal/flag.gdshader")
const STAND_BAY := 3.0
## One bay in so many has steps.
const AISLE_EVERY := 5
const ROOF_BAY := 6.0
const WHEEL_RADIUS := 16.0
const GONDOLAS := 16
const GONDOLA_PAINTS := [Color(0.42, 0.03, 0.025), Color(0.55, 0.34, 0.04), Color(0.03, 0.14, 0.3), Color(0.05, 0.22, 0.12)]


# --- The stand --------------------------------------------------------------

## `root` gets the seating and the roof; `place` stands at the middle of the
## first tier, Z running back from the track.
## `lamps`: 0-1; `daylight`: what comes through the clear sheets in the roof.
static func grandstand(root: Node3D, place: Transform3D, length: float, lamps := 0.0, daylight := Color.BLACK) -> void:
	var seating: Array[Transform3D] = []
	var steps: Array[Transform3D] = []
	var bays := _bays(place, length, STAND_BAY)
	for i in bays.size():
		(steps if i % AISLE_EVERY == AISLE_EVERY / 2 else seating).append(bays[i])
	root.add_child(many("Seating", PhotorealFair.model("stand_bay"), seating))
	if not steps.is_empty():
		root.add_child(many("Aisles", PhotorealFair.model("stand_aisle"), steps))
	for tiers in root.get_children():
		if tiers.name in [&"Seating", &"Aisles"]:
			tiers.set_meta(RayScene.TOO_THIN, ["nosing", "galv", "primer"])
	_light_up("strip_lamp", Color(0.9, 0.96, 1.0), 5.0 * lamps)
	_light_up("skylight", daylight, 1.5)
	# Moss and leaves lie on them.
	var skylight := PhotorealFair.surface("skylight") as StandardMaterial3D
	skylight.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	skylight.emission_texture = SurfaceMaterials.macro_noise()
	skylight.uv1_scale = Vector3(0.31, 0.31, 0.31)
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
	var mixed: Array[Transform3D] = []
	for i in int(length * 3.5):
		var tier := rng.randi_range(0, FairDressing.STAND_TIERS - 1)
		var at := Vector3(rng.randf_range(-0.5, 0.5) * length, 0.8 + tier * 0.6 + 0.004, tier * 1.2 + rng.randf_range(-0.45, 0.4))
		# The wind and everyone's feet push it under the seats behind.
		at.z += 0.1
		(dropped if rng.randf() < 0.6 else mixed).append(place * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), at))
	for lot: Array in [["Litter", "litter", dropped], ["LitterMixed", "litter_mixed", mixed]]:
		var litter := many(lot[0], PhotorealFair.model(lot[1]), lot[2])
		litter.visibility_range_end = 30.0
		litter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(litter)


## Where the steps go up through the seats, metres either way of the middle.
static func aisles(length: float) -> PackedFloat32Array:
	var at := PackedFloat32Array()
	var bays := _bays(Transform3D.IDENTITY, length, STAND_BAY)
	for i in range(AISLE_EVERY / 2, bays.size(), AISLE_EVERY):
		at.append(bays[i].origin.x)
	return at


## What a material everything shares shines with; it outlives the round.
static func _light_up(title: String, color: Color, energy: float) -> void:
	var material := PhotorealFair.surface(title) as StandardMaterial3D
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy


static func _row(node_name: String, title: String, place: Transform3D, length: float, bay: float) -> MultiMeshInstance3D:
	return many(node_name, PhotorealFair.model(title), _bays(place, length, bay))


## Bays side by side along X, stretched a little to come out even.
static func _bays(place: Transform3D, length: float, bay: float) -> Array[Transform3D]:
	var count := maxi(1, roundi(length / bay))
	var stretch := length / (count * bay)
	var places: Array[Transform3D] = []
	for i in count:
		var x := ((i + 0.5) / count - 0.5) * length
		places.append(place * Transform3D(Basis.from_scale(Vector3(stretch, 1.0, 1.0)), Vector3(x, 0.0, 0.0)))
	return places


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

## The spectators' cars, by how often each turns up.
const CARS := {"saloon": 0.36, "estate": 0.2, "hatch": 0.26, "pickup": 0.18}
## Metres from the player's camera at which a car swaps to its simple version.
## As parked_swap.gdshaderinc.
const CAR_SWAP := 34.0
## Close cars are drawn in groups no wider than this, to leave out the rest.
const CAR_GROUP := 20.0
## What was on the road by the early nineties: whites, silvers and greys,
## then dark blues, reds and greens, browns, and the odd one that stands out.
const CAR_PAINTS: Array[Color] = [
	Color(0.55, 0.54, 0.5), Color(0.5, 0.49, 0.46), Color(0.42, 0.39, 0.32), Color(0.27, 0.275, 0.28), Color(0.2, 0.205, 0.21), Color(0.09, 0.093, 0.097), Color(0.03, 0.031, 0.034),
	Color(0.017, 0.026, 0.055), Color(0.035, 0.055, 0.09), Color(0.09, 0.11, 0.125), Color(0.07, 0.011, 0.011), Color(0.125, 0.018, 0.015), Color(0.017, 0.033, 0.024),
	Color(0.055, 0.062, 0.045), Color(0.055, 0.037, 0.025), Color(0.17, 0.135, 0.09), Color(0.028, 0.06, 0.066)]


static func parking(fair: Node3D, spots: Array, rng: RandomNumberGenerator) -> void:
	var covered: Array[Transform3D] = []
	var cars: Array[Array] = []
	for row: Array in spots:
		for spot: Transform3D in row:
			if rng.randf() < 0.04:
				covered.append(spot)  # somebody's pride and joy
			else:
				cars.append([any_car(rng), spot, CAR_PAINTS[rng.randi_range(0, CAR_PAINTS.size() - 1)]])
	park(fair, "ParkedCars", cars, rng)
	fair.add_child(many("CoveredCars", PhotorealFair.prop("covered_car"), covered))


static func any_car(rng: RandomNumberGenerator) -> String:
	var left := rng.randf()
	for kind: String in CARS:
		left -= CARS[kind]
		if left < 0.0:
			return kind
	return "saloon"


## `cars`: [kind, where, paint] each. All of a kind are drawn at once in their
## simple version; the shaders leave out the ones that are close, which their
## group's full version draws.
static func park(fair: Node3D, title: String, cars: Array[Array], rng: RandomNumberGenerator) -> void:
	var kinds := {}
	var groups := {}
	for car: Array in cars:
		var it := [car[1], Color(car[2] * rng.randf_range(0.85, 1.1), rng.randf_range(0.001, 0.999))]
		var at: Vector3 = car[1].origin
		kinds.get_or_add(car[0], []).append(it)
		groups.get_or_add([car[0], floori(at.x / CAR_GROUP), floori(at.z / CAR_GROUP)], []).append(it)
	for kind: String in kinds:
		var far := _cars("%s_%s_far" % [title, kind], "parked_%s_far" % kind, kinds[kind])
		far.visibility_range_end = 320.0
		fair.add_child(far)
	for key: Array in groups:
		var near := _cars("%s_%s_%d_%d" % [title, key[0], key[1], key[2]], "parked_" + key[0], groups[key])
		# Until the last of them has swapped.
		near.visibility_range_end = CAR_SWAP + near.get_aabb().size.length() * 0.5
		fair.add_child(near)
	if not cars.is_empty():
		fair.add_child(_under_cars(title, cars))


## The dark under each of `cars`, on the ground.
static func _under_cars(title: String, cars: Array[Array]) -> MultiMeshInstance3D:
	const ROUND := 1.3  # times the car's own size
	var places: Array[Transform3D] = []
	for car: Array in cars:
		var size := PhotorealFair.model("parked_%s_far" % car[0]).get_aabb().size
		places.append((car[1] as Transform3D).translated_local(Vector3.UP * 0.015).scaled_local(Vector3(size.x * ROUND, 1.0, size.z * ROUND)))
	var node := many(title + "_under", PhotorealFair.under_car(), places)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func _cars(node_name: String, model: String, cars: Array) -> MultiMeshInstance3D:
	var places: Array[Transform3D] = []
	places.assign(cars.map(func(car: Array) -> Transform3D: return car[0]))
	var node := many(node_name, PhotorealFair.model(model), places, true)
	for i in cars.size():
		node.multimesh.set_instance_custom_data(i, cars[i][1])
	return node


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
static func fairgoers(fair: Node3D, stalls: Array[Transform3D], free: Callable, ground: Callable) -> void:
	var spots: Array[Transform3D] = []
	for i in stalls.size():
		for k in ROUND_THE_COUNTER.size():
			if (i * 3 + k * 2) % 7 == 0:
				continue  # not the same queue at every stall
			var spot: Array = ROUND_THE_COUNTER[k]
			var at := stalls[i] * Transform3D(Basis(Vector3.UP, deg_to_rad(spot[2] + 17.0 * sin(i * 5.0 + k))), Vector3(spot[0] + 0.25 * sin(i * 3.0 + k * 2.0), 0.0, spot[1] + 0.2 * cos(i + k * 3.0)))
			if free.call(at.origin):
				at.origin.y = ground.call(at.origin)
				spots.append(at)
	if not spots.is_empty():
		PhotorealCrowd.stand_about(fair, spots)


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


## `free` says whether a spot (world) is clear of the track and the stand,
## `ground` how high the ground is there: banked turns have a slope behind.
static func clutter(fair: Node3D, stalls: Array[Transform3D], towers: Array[Transform3D], free: Callable, ground: Callable) -> void:
	var places := {}
	for kind: Array in [[stalls, ROUND_A_STALL, 1], [towers, ROUND_A_TOWER, 2]]:
		for i in range(0, kind[0].size(), kind[2]):
			var side := 1.0 if i % 2 == 0 else -1.0
			for thing: Array in kind[1]:
				var at: Transform3D = kind[0][i] * Transform3D(Basis(Vector3.UP, deg_to_rad(thing[3] + i * 23.0 * float(kind[2]))), Vector3(thing[1] * side, 0.0, thing[2]))
				if free.call(at.origin):
					at.origin.y = ground.call(at.origin)
					places.get_or_add(thing[0], []).append(at)
	for title: String in places:
		var at: Array[Transform3D] = []
		at.assign(places[title])
		var some := many("Clutter_" + title, PhotorealFair.prop(title), at)
		some.visibility_range_end = 140.0
		fair.add_child(some)


# --- Behind the outer fence -------------------------------------------------

## What stands together out there: [thing, x, z, degrees, height], the track
## toward -Z. "folk" are people, "car" one of the fair's own; "?" before a name
## means it isn't always there.
const LOTS := {
	"pit": [["box_trailer", -3.0, 2.0, 84.0], ["car", 3.6, 2.2, 262.0], ["old_tyre", -1.0, -0.7, 0.0], ["?old_tyre", -1.05, -0.68, 40.0, 0.2], ["old_tyre", -0.2, -1.0, 10.0],
		["?barrel_01", -5.8, -0.4, 30.0], ["plastic_monobloc_chair_01", 0.9, -1.2, 160.0], ["?plastic_monobloc_chair_01", 1.9, -0.9, 205.0], ["?wooden_crate_02", -2.4, -0.5, 12.0],
		["portable_generator", -4.6, -0.5, 88.0], ["?trashbag", 6.6, 0.2, 0.0], ["?cone", 6.9, -1.8, 0.0], ["folk", 0.2, -1.9, 200.0], ["?folk", 1.3, -2.4, 20.0], ["lot_lamp", -0.9, 0.35, 10.0]],
	"spares": [["car", -4.4, 1.9, 96.0], ["stock_rack", 0.4, 1.6, 4.0], ["stock_rack", 2.7, 1.8, -8.0], ["old_tyre", -0.9, -0.2, 0.0], ["old_tyre", -0.85, -0.25, 70.0, 0.2], ["?old_tyre", -0.9, -0.2, 20.0, 0.4], ["old_tyre", 4.6, 0.3, 0.0],
		["?old_tyre", 4.65, 0.28, 0.0, 0.2], ["barrel_03", 5.8, 1.2, 60.0], ["?barrel_01", 6.4, 0.7, 10.0], ["wooden_picnic_table", 1.4, -1.9, 82.0], ["folk", 0.1, -0.6, 170.0], ["?folk", 3.0, -0.4, 215.0], ["lot_lamp", 4.0, 2.4, 0.0]],
	"toilets": [["toilet", -3.0, 0.0, 2.0], ["toilet", -1.6, 0.05, -1.0], ["toilet", -0.2, 0.0, 1.0], ["toilet", 1.2, 0.08, -3.0], ["?toilet", 2.6, 0.0, 2.0],
		["metal_trash_can", 4.0, -0.6, 0.0], ["?trashbag", 4.6, -0.2, 40.0], ["barrier", -5.2, -1.4, 85.0], ["?barrier", 5.6, -1.6, 97.0], ["folk", -1.3, -2.0, 175.0], ["?folk", 1.0, -3.0, 190.0], ["?folk", 1.7, -3.6, 150.0], ["lot_lamp", 3.6, 0.5, 20.0]],
	"works": [["car", -4.0, 1.6, 78.0], ["spool", 0.2, 0.4, 0.0], ["?spool", 1.5, 0.9, 70.0], ["tote", 3.4, 0.2, 5.0], ["?tote", 4.8, 0.4, -4.0], ["portable_generator", 2.0, -1.3, 100.0],
		["barrel_03", 6.2, 0.2, 0.0], ["?barrel_01", 6.9, 0.5, 70.0], ["wooden_crate_02", -0.9, -0.9, 30.0], ["?utility_box_01", 0.2, -1.6, 180.0], ["cone", -7.2, -0.6, 0.0], ["?cone", -6.9, 2.8, 0.0], ["folk", -0.6, -2.3, 120.0], ["lot_lamp", 2.6, 1.3, -15.0]],
	"cars": [["car", -4.2, 0.8, 8.0], ["car", -1.2, 1.2, -4.0], ["box_trailer", 3.6, 2.6, 3.0], ["barrier", -4.0, -3.4, 2.0], ["?barrier", -1.7, -3.45, -2.0], ["barrier", 0.6, -3.4, 3.0], ["?barrel_03", 6.3, -1.0, 0.0], ["?trashbag", 6.2, -0.2, 10.0]],
	"hay": [["bale", -2.6, 0.6, 88.0, 0.24], ["bale", -2.6, 1.15, 91.0, 0.24], ["bale", -2.55, 0.9, 86.0, 0.72], ["bale", -1.4, 0.7, 84.0, 0.24], ["?bale", -1.4, 1.2, 95.0, 0.24], ["bale", 0.3, -0.9, 20.0, 0.24], ["?bale", 1.6, -1.5, -35.0, 0.24],
		["car", 4.2, 1.5, 200.0], ["tote", -5.0, 0.8, 12.0], ["barrier", -4.6, -2.6, 8.0], ["barrier", -2.3, -2.5, -5.0], ["?barrier", -0.2, -2.9, 25.0], ["wooden_crate_02", 1.3, 0.8, 40.0], ["folk", 1.0, -0.4, 185.0], ["?folk", -0.7, -0.6, 140.0]],
	"camp": [["box_trailer", 2.8, 2.4, 268.0], ["car", -4.4, 2.0, 100.0], ["wooden_picnic_table", -0.6, -1.0, 74.0], ["plastic_monobloc_chair_01", 1.6, -0.9, 140.0], ["plastic_monobloc_chair_01", 2.4, -1.4, 190.0], ["?plastic_monobloc_chair_01", 1.3, -2.1, 60.0],
		["barrel_03", 5.0, -0.6, 0.0], ["metal_trash_can", -2.4, -0.2, 0.0], ["?trashbag", -2.9, 0.1, 80.0], ["folk", 0.6, -1.9, 210.0], ["folk", -1.6, -1.7, 130.0], ["?folk", 3.4, -1.2, 165.0], ["lot_lamp", 0.4, 0.5, -20.0]],
	"stored": [["covered_car", -4.0, 1.4, 14.0], ["?covered_car", -1.1, 1.7, 8.0], ["car", 2.2, 1.2, 188.0], ["wooden_crate_02", 4.8, 0.2, 10.0], ["?wooden_crate_02", 4.9, 0.9, 62.0], ["?wooden_crate_02", 4.8, 0.25, 33.0, 0.462], ["spool", 6.2, 1.2, 20.0], ["old_tyre", 0.4, -1.2, 0.0], ["?barrier", -5.6, -2.0, 80.0]],
}
## Which of them, going round the outside, with room between.
const ROUND_THE_BACK := ["pit", "toilets", "cars", "camp", "", "works", "hay", "spares", "stored", "toilets", "", "camp", "works", "pit"]
const LOT_SIZE := Vector2(9.0, 5.5)


## Fills the ground behind the outer fence where `free` says there's
## room. `beyond`: metres from the middle of the track to where
## the ground is level.
static func back_lots(fair: Node3D, track: RaceTrack, beyond: float, free: Callable, lamps := 0.0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 57
	var places := {}
	var folk: Array[Transform3D] = []
	var paths := SurfaceTool.new()
	paths.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cables := SurfaceTool.new()
	cables.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stops := maxi(8, roundi(track.lap_length() / 19.5))
	var last := Vector3.INF
	for i in stops:
		var lateral := beyond + LOT_SIZE.y + rng.randf_range(1.0, 5.0)
		var here := track.transform_at(track.lap_length() * (i + 0.5) / stops, lateral)
		# Turned to the track, which lies to its left.
		var lot := Transform3D(Basis.looking_at(-Vector3(here.basis.x.x, 0.0, here.basis.x.z), Vector3.UP), Vector3(here.origin.x, 0.0, here.origin.z))
		lot.basis = lot.basis.rotated(Vector3.UP, rng.randf_range(-0.14, 0.14))
		var level := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2.ZERO].all(func(corner: Vector2) -> bool:
			return free.call(lot * Vector3(corner.x * LOT_SIZE.x, 0.0, corner.y * LOT_SIZE.y)))
		# On a figure eight the far side of one loop is the middle of the other.
		if not level or track.path.encloses(lot.origin):
			last = Vector3.INF
			continue
		# The way everyone drives along the back.
		var way := lot * Vector3(0.0, 0.0, LOT_SIZE.y - 1.0 + rng.randf_range(-0.6, 0.6))
		if last.is_finite() and last.distance_to(way) < 45.0:
			_wheel_tracks(paths, last, way)
		last = way
		var kind: String = ROUND_THE_BACK[i % ROUND_THE_BACK.size()]
		if kind == "":
			continue
		_wheel_tracks(paths, way, lot * Vector3(rng.randf_range(-3.0, 3.0), 0.0, -LOT_SIZE.y))
		for thing: Array in lot_things(LOTS[kind], rng):
			if thing[0] == "folk":
				folk.append(lot * thing[1])
			else:
				places.get_or_add(thing[0], []).append(lot * thing[1])
		if kind != "cars":
			_cable(cables, lot * Vector3(rng.randf_range(1.0, 2.5), 0.0, -0.8), lot * Vector3(rng.randf_range(-2.0, 2.0), 0.0, -LOT_SIZE.y), rng)
	_big_ones(fair, track, beyond, free)
	if places.is_empty():
		return
	var cars: Array[Array] = []
	for i in places.get("car", []).size():
		cars.append(["pickup" if i % 3 != 2 else any_car(rng), places.car[i], CAR_PAINTS[(i * 7) % CAR_PAINTS.size()]])
	park(fair, "FairPickups", cars, rng)
	places.erase("car")
	if lamps > 0.0:
		_light_lots(fair, places.get("lot_lamp", []), lamps)
	for title: String in places:
		var at: Array[Transform3D] = []
		at.assign(places[title])
		var some := stock("Back_" + title, title, at, lamps)
		# Small things are gone in the grass long before trailers are.
		some.visibility_range_end = 260.0 if title in ["box_trailer", "toilet"] else 130.0
		fair.add_child(some)
	if not folk.is_empty():
		PhotorealCrowd.stand_about(fair, folk)
	var ruts := MeshInstance3D.new()
	ruts.name = "BackTracks"
	ruts.mesh = paths.commit()
	var worn := ShaderMaterial.new()
	worn.shader = RUTS
	worn.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	worn.set_shader_parameter("soil", load(SurfaceMaterials.TEXTURES + "muddytracks/albedo.jpg"))
	ruts.material_override = worn
	ruts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fair.add_child(ruts)
	var runs := MeshInstance3D.new()
	runs.name = "BackCables"
	cables.generate_normals()
	runs.mesh = cables.commit()
	runs.material_override = PhotorealFair.surface("rubber")
	runs.visibility_range_end = 60.0
	runs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fair.add_child(runs)


## Any number of one model or scanned prop; `lamps` lights the work lamps.
static func stock(node_name: String, title: String, at: Array[Transform3D], lamps: float) -> MultiMeshInstance3D:
	var some := many(node_name, PhotorealFair.model(title) if ResourceLoader.exists(PhotorealFair.FOLDER + "models/%s.glb" % title) else PhotorealFair.prop(title), at)
	if title == "lot_lamp" and lamps > 0.0:
		some.multimesh.mesh = some.multimesh.mesh.duplicate()
		for i in some.multimesh.mesh.get_surface_count():
			if PhotorealFair.made_of(some.multimesh.mesh, i) == "tent_lamp":
				some.multimesh.mesh.surface_set_material(i, _lamp(Color(1.0, 0.72, 0.4), 9.0 * lamps))
	return some


## One laying out of a lot, as [thing, where] each: as it's written down or the
## other way round, somewhat askew, and without some of what needn't be there.
static func lot_things(plan: Array, rng: RandomNumberGenerator) -> Array:
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	var askew := rng.randf_range(-7.0, 7.0)
	var things := []
	for thing: Array in plan:
		var title: String = thing[0]
		if title.begins_with("?"):
			if rng.randf() < 0.4:
				continue
			title = title.substr(1)
		var small := not title in ["car", "box_trailer", "covered_car", "toilet", "stock_rack", "bale", "old_tyre", "wooden_crate_02"]
		# What others are stacked on stays put.
		var wander := 0.35 if small else 0.05
		var at := Vector3(thing[1] * side + rng.randf_range(-wander, wander), thing[4] if thing.size() > 4 else 0.0, thing[2] + rng.randf_range(-wander, wander))
		things.append([title, Transform3D(Basis(Vector3.UP, deg_to_rad(askew)), Vector3.ZERO) * Transform3D(Basis(Vector3.UP, deg_to_rad(thing[3] * side + rng.randf_range(-4.0, 4.0) * (6.0 if small else 1.0))), at)])
	return things


## The work lights among the trailers: a warm pool each, without shadows, and
## only while someone is near enough to see it.
static func _light_lots(fair: Node3D, places: Array, lamps: float) -> void:
	for place: Transform3D in places:
		var glow := OmniLight3D.new()
		glow.name = "LotGlow"
		glow.light_color = Color(1.0, 0.74, 0.45)
		glow.light_energy = 1.5 * lamps
		glow.light_specular = 0.4
		glow.light_volumetric_fog_energy = 0.0
		glow.omni_range = 9.0
		glow.omni_attenuation = 1.3
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 90.0
		glow.distance_fade_length = 30.0
		glow.position = place * Vector3(0.0, 2.3, -0.5)
		fair.add_child(glow, true)


## Barns and tents further back, tall enough to see over a banked turn's wall.
static func _big_ones(fair: Node3D, track: RaceTrack, beyond: float, free: Callable) -> void:
	var stops := maxi(5, roundi(track.lap_length() / 38.0))
	var barns: Array[Transform3D] = []
	var tents: Array[Transform3D] = []
	for i in stops:
		var barn := i % 3 != 1
		var here := track.transform_at(track.lap_length() * (i + 0.2) / stops, beyond + (27.0 if barn else 21.0))
		var at := Transform3D(Basis(Vector3.UP, atan2(here.basis.x.x, here.basis.x.z) + 0.35 * sin(i * 2.3) + (PI * 0.5 if i % 2 == 0 else 0.0)), Vector3(here.origin.x, 0.0, here.origin.z))
		# Not into the last one, or inside a loop of the track.
		var clear := not track.path.encloses(at.origin) and (barns + tents).all(func(other: Transform3D) -> bool: return at.origin.distance_to(other.origin) > 25.0)
		for x: float in [-10.0, -3.5, 3.5, 10.0]:
			for z: float in [-10.0, -3.5, 3.5, 10.0]:
				clear = clear and free.call(at * Vector3(x, 0.0, z))
		if clear:
			(barns if barn else tents).append(at)
	if not barns.is_empty():
		fair.add_child(many("Barns", PhotorealFair.model("barn"), barns))
	for at in tents:
		var tent := PhotorealFair.instance("tent", at)
		_replace(tent, "tent_lamp", _lamp(Color(1.0, 0.72, 0.4), 0.0))
		fair.add_child(tent)


## A strip where cars have driven: UV.x across it (-1 to 1), UV.y metres along.
static func _wheel_tracks(st: SurfaceTool, from: Vector3, to: Vector3) -> void:
	var along := to - from
	var side := along.normalized().cross(Vector3.UP) * 1.7
	var steps := maxi(2, int(along.length() / 2.0))
	var before: Vector3
	for i in steps + 1:
		var t := float(i) / steps
		var at := from + along * t + side * 0.35 * sin(t * PI * 2.0) + Vector3.UP * 0.02
		if i > 0:
			var t0 := float(i - 1) / steps
			for corner: Array in [[before, -1.0, t0], [at, -1.0, t], [at, 1.0, t], [before, -1.0, t0], [at, 1.0, t], [before, 1.0, t0]]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(corner[1], corner[2] * along.length()))
				st.set_color(Color(smoothstep(0.0, 0.12, corner[2]) * smoothstep(1.0, 0.88, corner[2]), 0.0, 0.0))
				st.add_vertex(corner[0] + side * corner[1])
		before = at


## A cable lying about on the ground between two places.
static func _cable(st: SurfaceTool, from: Vector3, to: Vector3, rng: RandomNumberGenerator) -> void:
	const R := 0.017
	var side := (to - from).normalized().cross(Vector3.UP)
	var bends := Vector3(rng.randf_range(2.0, 4.0), rng.randf_range(5.0, 9.0), rng.randf() * TAU)
	var lie := func(t: float) -> Vector3:
		return from.lerp(to, t) + side * (sin(t * bends.x * PI + bends.z) * 0.4 + sin(t * bends.y * PI) * 0.12) * sin(t * PI)
	const STEPS := 28
	for i in STEPS:
		var a: Vector3 = lie.call(float(i) / STEPS)
		var b: Vector3 = lie.call(float(i + 1) / STEPS)
		for k in 3:
			# An upside-down gutter: nobody sees under it.
			var low := Vector2(cos(PI * k / 3.0), sin(PI * k / 3.0)) * R
			var high := Vector2(cos(PI * (k + 1) / 3.0), sin(PI * (k + 1) / 3.0)) * R
			var corners := [a + side * low.x + Vector3.UP * low.y, b + side * low.x + Vector3.UP * low.y, b + side * high.x + Vector3.UP * high.y, a + side * high.x + Vector3.UP * high.y]
			for c in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(1.0, 0.0, 0.3))
				st.set_uv(Vector2(corners[c].x, corners[c].z))
				st.add_vertex(corners[c])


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
