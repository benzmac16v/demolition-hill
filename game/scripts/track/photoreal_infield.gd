# SPDX-License-Identifier: GPL-3.0-or-later
# What's happened to the infield of the photoreal trial: the way the service
# trucks drive round it, footpaths, yards trodden bare, puddles in the ruts,
# and who and what stands by there. Nothing of it is solid, and all of it is
# well behind the walls, where no car gets.
#
# The ground's wear is drawn into a picture of the infield seen from above
# ("plan"), which ground_photo and snowfield_photo draw and PhotoCover plants by.
class_name PhotorealInfield
extends RefCounted

## Metres a pixel of the plan covers, unless the track is very large.
const PIXEL := 0.16
const MOST_PIXELS := 1536
## How far inside the walls the service road goes round.
const LANE := 6.2
## Half the distance between a truck's wheels.
const GAUGE := 0.78
## Metres between the middle of a yard and the nearest wall.
const YARD_DEPTH := 10.5
const YARD_SIZE := 7.5
const YARDS_APART := 26.0
## Metres between a wall and the nearest thing put down on purpose.
const KEPT_CLEAR := 1.5
## Metres between the middle of a yard and the Christmas tree's.
const FROM_TREE := 13.0

## As PhotorealFairground.LOTS, the nearest wall toward -Z: what stands by,
## what's spare and what's been dragged off the track.
const YARDS := {
	"rescue": [["ambulance", -3.0, 0.6, 28.0], ["fire", 3.0, 1.0, -20.0], ["cone", -5.9, -2.6, 0.0], ["cone", 0.4, -2.9, 0.0], ["?cone", 5.5, -1.6, 0.0], ["folk", 0.3, -1.6, 185.0], ["folk", 1.2, -2.1, 205.0], ["?folk", -1.9, -2.9, 170.0],
		["plastic_monobloc_chair_01", -0.6, -1.2, 200.0], ["?plastic_monobloc_chair_01", 1.1, -0.2, 160.0], ["?wooden_crate_02", -5.5, 0.9, 20.0], ["metal_trash_can", 5.8, 0.8, 0.0], ["?trashbag", 6.2, 0.4, 30.0], ["lot_lamp", 0.2, 2.6, 8.0]],
	"wreckers": [["wrecker", -3.0, 0.6, 30.0], ["?wrecker", 3.6, 1.4, -25.0], ["fuel_can", 0.7, -0.7, 20.0], ["fuel_can", 1.05, -0.6, 65.0], ["?fuel_can", 0.8, -0.25, -40.0], ["old_tyre", 0.5, 1.7, 0.0], ["old_tyre", 0.52, 1.74, 50.0, 0.2], ["?old_tyre", 0.48, 1.7, 10.0, 0.4],
		["?old_tyre", 1.2, 2.3, 0.0], ["spool", -6.1, -0.6, 40.0], ["barrel_03", 2.1, -1.7, 0.0], ["?portable_generator", 0.9, 0.5, 100.0], ["cone", -6.3, -1.9, 0.0], ["?cone", 1.6, -3.1, 0.0], ["folk", 0.1, -1.7, 190.0], ["?folk", 1.2, -2.3, 130.0], ["lot_lamp", 0.2, 3.3, -12.0]],
	"stores": [["barrel_01", -3.2, -0.4, 0.0], ["barrel_01", -2.6, -0.5, 70.0], ["barrel_01", -2.9, 0.1, 140.0], ["?barrel_03", -2.2, 0.1, 30.0], ["tote", -4.8, 0.6, 6.0], ["?tote", -4.7, 1.9, -5.0], ["site_fence", 0.0, 2.7, 3.0], ["site_fence", 2.75, 2.6, -2.0], ["?site_fence", -2.75, 2.8, 2.0],
		["old_tyre", 1.1, 0.1, 0.0], ["old_tyre", 1.12, 0.14, 30.0, 0.2], ["old_tyre", 1.08, 0.1, 80.0, 0.4], ["?old_tyre", 1.1, 0.12, 10.0, 0.6], ["old_tyre", 1.8, 0.4, 0.0], ["?old_tyre", 1.78, 0.42, 20.0, 0.2], ["bale", 3.9, 0.4, 84.0, 0.24], ["bale", 3.9, 0.95, 93.0, 0.24], ["?bale", 3.95, 0.7, 88.0, 0.72],
		["?bale", 5.3, -0.9, 20.0, 0.24], ["fuel_can", 0.1, -1.1, 15.0], ["?wooden_crate_02", -0.9, 0.9, 30.0], ["cone", 5.6, 1.6, 0.0], ["?folk", -1.5, -1.5, 160.0]],
}
const IN_TURN := ["rescue", "wreckers", "stores"]
const PAINTS := {"ambulance": Color(0.56, 0.55, 0.51), "fire": Color(0.3, 0.022, 0.018), "wrecker": Color(0.5, 0.33, 0.05)}
## Metres from their middle to their tail, where their tracks begin.
const TAILS := {"ambulance": 3.0, "fire": 2.6, "wrecker": 3.0}

## The plan: how much barer than the field around (R), how deep a wheel has
## sunk in (G), how long water stands (B).
var plan: Image
## Where it lies: its corner (x, z) and one over its size in metres.
var box := Vector4.ZERO
## Where yards are, -Z toward the nearest wall.
var yards: Array[Transform3D] = []
## By model: where each stands, in the track's space.
var things := {}

var _track: RaceTrack
var _tree := Vector3.INF
var _pixel := PIXEL
var _across := 0
var _down := 0
var _bytes := PackedByteArray()
## Squares of TOUCHED metres with anything drawn on them: most have nothing, and
## a hundred thousand tufts ask.
const TOUCHED := 2.0
var _touched := {}
var _rng := RandomNumberGenerator.new()


## The plan of `track`'s infield; one without room for anything has no yards.
## In snow there's a large tree to keep away from.
static func of(track: RaceTrack, snowy := false) -> PhotorealInfield:
	var made := PhotorealInfield.new()
	made._track = track
	if snowy:
		made._tree = ChristmasDressing.tree_place(track)
	made._rng.seed = 23
	made._draw()
	return made


func _draw() -> void:
	var bounds := _track.bounds()
	_pixel = maxf(PIXEL, maxf(bounds.size.x, bounds.size.y) / MOST_PIXELS)
	_across = ceili(bounds.size.x / _pixel)
	_down = ceili(bounds.size.y / _pixel)
	box = Vector4(bounds.position.x, bounds.position.y, 1.0 / (_across * _pixel), 1.0 / (_down * _pixel))
	_bytes.resize(_across * _down * 3)
	_find_yards()
	var lane := _lane()
	for stretch: PackedVector3Array in lane:
		_drive(stretch, 0.85)
	for i in yards.size():
		_lay_out(i, lane)
	plan = Image.create_from_data(_across, _down, false, Image.FORMAT_RGB8, _bytes)
	plan.generate_mipmaps()
	_bytes = PackedByteArray()


## At a place (x, z): bare, sunk and wet, 0 to 1 each.
func at(flat: Vector2) -> Color:
	var x := int((flat.x - box.x) / _pixel)
	var y := int((flat.y - box.y) / _pixel)
	if x < 0 or y < 0 or x >= _across or y >= _down:
		return Color(0.0, 0.0, 0.0)
	return plan.get_pixel(x, y)


## How worn it is for a tuft of grass that spreads some way round `flat`.
func wear_at(flat: Vector2) -> float:
	const SPREAD := 0.34
	if not _touched.has(Vector2i((flat / TOUCHED).floor())):
		return 0.0
	var most := 0.0
	for off: Vector2 in [Vector2.ZERO, Vector2(SPREAD, 0.0), Vector2(-SPREAD, 0.0), Vector2(0.0, SPREAD), Vector2(0.0, -SPREAD)]:
		var here := at(flat + off)
		most = maxf(most, here.r * 0.9 + here.g * 0.5 + here.b)
	return most


## Tells what plants the grass where nothing much can grow.
func tell(places: DHGroundCover) -> void:
	places.set_trodden(plan.get_data(), Vector2i(_across, _down), Vector2(box.x, box.y), _pixel)


## Hands the plan to a ground material, which may be shared with the last track.
func show_on(material: ShaderMaterial) -> void:
	material.set_shader_parameter("plan", ImageTexture.create_from_image(plan))
	material.set_shader_parameter("plan_box", box)


# --- Where ------------------------------------------------------------------

func _find_yards() -> void:
	const STEP := 2.5
	var spots: Array[Vector3] = []
	var bounds := _track.bounds()
	for x in int(bounds.size.x / STEP):
		for z in int(bounds.size.y / STEP):
			var spot := Vector3(bounds.position.x + x * STEP, 0.0, bounds.position.y + z * STEP)
			if absf(_track.infield_depth(spot) - YARD_DEPTH) < 1.5 and _roomy(spot) and not spot.distance_to(_tree) < FROM_TREE:
				spots.append(spot)
	# The first where the field is when it's let go, the others well away from it.
	var start := _track.point_at(28.0)
	while not spots.is_empty() and yards.size() < IN_TURN.size():
		var best := spots[0]
		var score := -INF
		for spot in spots:
			var far := INF
			for yard in yards:
				far = minf(far, yard.origin.distance_to(spot))
			var good := -spot.distance_to(start) if yards.is_empty() else far
			if good > score:
				score = good
				best = spot
		if not yards.is_empty() and score < YARDS_APART:
			break
		var coords := _track.track_coords(best)
		var wall := _track.point_at(coords.x, signf(coords.y) * _track.track_width * 0.5)
		var toward := Vector3(wall.x - best.x, 0.0, wall.z - best.z)
		yards.append(Transform3D(Basis.looking_at(toward, Vector3.UP).rotated(Vector3.UP, _rng.randf_range(-0.2, 0.2)), best))


func _roomy(spot: Vector3) -> bool:
	for i in 8:
		if _track.infield_depth(spot + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 8.0) * YARD_SIZE) < KEPT_CLEAR:
			return false
	return true


## The service road: along the inside of the walls, in pieces wherever there's
## room for it.
func _lane() -> Array[PackedVector3Array]:
	const STEP := 1.0
	var found: Array[PackedVector3Array] = []
	for side: float in [-1.0, 1.0]:
		var piece := PackedVector3Array()
		for i in int(_track.lap_length() / STEP) + 1:
			var along := i * STEP
			var wander := (SurfaceMaterials.macro_at(Vector2(along * 0.006, side)) - 0.5) * 3.0
			var spot := _track.point_at(along, side * (_track.track_width * 0.5 + _track.wall_thickness + LANE + wander))
			spot.y = 0.0
			# In a tight turn what's beside one place is nearer to another.
			if absf(_track.infield_depth(spot) - LANE - wander) < 0.6:
				piece.append(spot)
			elif not piece.is_empty():
				if piece.size() > 12:
					found.append(piece)
				piece = PackedVector3Array()
		if piece.size() > 12:
			found.append(piece)
	return found


func _lay_out(which: int, lane: Array[PackedVector3Array]) -> void:
	var yard := yards[which]
	_trample(yard.origin, YARD_SIZE * 0.95, 0.75)
	# People walk from there to the wall to watch.
	_walk(yard * Vector3(0.5, 0.0, -2.0), yard * Vector3(-0.5, 0.0, -YARD_DEPTH + 1.0))
	for k in 2:
		_soak(yard * Vector3(_rng.randf_range(-5.0, 5.0), 0.0, _rng.randf_range(-4.5, -2.5)), _rng.randf_range(0.5, 1.1))
	for thing: Array in PhotorealFairground.lot_things(YARDS[IN_TURN[which]], _rng):
		var place: Transform3D = yard * (thing[1] as Transform3D)
		if _track.infield_depth(Vector3(place.origin.x, 0.0, place.origin.z)) < KEPT_CLEAR:
			continue
		things.get_or_add(thing[0], []).append(place)
		if not TAILS.has(thing[0]):
			continue
		# It was driven in off the lane, nose first.
		var tail := place * Vector3(0.0, 0.0, TAILS[thing[0]])
		var nearest := Vector3.INF
		for stretch in lane:
			for spot in stretch:
				if spot.distance_to(tail) > 9.0 and (spot - tail).dot(place.basis.z) > 2.0 and spot.distance_to(tail) < nearest.distance_to(tail):
					nearest = spot
		if nearest.is_finite():
			var way := PackedVector3Array()
			var pull := place * Vector3(0.0, 0.0, TAILS[thing[0]] + 5.0)
			for i in 25:
				var t := i / 24.0
				way.append(place.origin.lerp(pull, t).lerp(pull.lerp(nearest, t), t))
			_drive(way, 1.0)


# --- Drawing ----------------------------------------------------------------

## Goes over the pixels within `radius` of `middle`; `press` gets how far away
## each is (0 to 1) and where it is, and gives back bare, sunk and wet.
func _press(middle: Vector3, radius: float, press: Callable) -> void:
	var low := Vector2i(maxi(0, int((middle.x - radius - box.x) / _pixel)), maxi(0, int((middle.z - radius - box.y) / _pixel)))
	var high := Vector2i(mini(_across - 1, int((middle.x + radius - box.x) / _pixel)), mini(_down - 1, int((middle.z + radius - box.y) / _pixel)))
	var beside := radius + TOUCHED * 0.5
	for x in range(floori((middle.x - beside) / TOUCHED), floori((middle.x + beside) / TOUCHED) + 1):
		for z in range(floori((middle.z - beside) / TOUCHED), floori((middle.z + beside) / TOUCHED) + 1):
			_touched[Vector2i(x, z)] = true
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var flat := Vector2(box.x + (x + 0.5) * _pixel, box.y + (y + 0.5) * _pixel)
			var away := flat.distance_to(Vector2(middle.x, middle.z)) / radius
			if away >= 1.0:
				continue
			var much: Vector3 = press.call(away, flat)
			var i := (y * _across + x) * 3
			for channel in 3:
				_bytes[i + channel] = maxi(_bytes[i + channel], int(clampf(much[channel], 0.0, 1.0) * 255.0))


## A truck's two wheel tracks along `way`, which several have taken, none of
## them quite the same.
func _drive(way: PackedVector3Array, often: float) -> void:
	const PASSES := 3
	const WHEEL := 0.42
	for pass_ in PASSES:
		var off := _rng.randf_range(-0.45, 0.45) if pass_ > 0 else 0.0
		var phase := _rng.randf() * 40.0
		for i in way.size() - 1:
			var ahead := way[i + 1] - way[i]
			var steps := maxi(1, ceili(ahead.length() / 0.16))
			var right := ahead.normalized().cross(Vector3.UP)
			for k in steps:
				var spot := way[i] + ahead * (float(k) / steps)
				var flat := Vector2(spot.x, spot.z)
				# Deep where it's soft, hardly to be seen where it's firm.
				var soft := smoothstep(0.38, 0.62, SurfaceMaterials.macro_at(flat * 0.045 + Vector2(phase, 0.3)))
				var standing := smoothstep(0.6, 0.72, SurfaceMaterials.macro_at(flat * 0.09 + Vector2(0.1, phase))) * soft
				var wave := off + 0.16 * sin((i + float(k) / steps) * 0.33 + phase)
				var strong := often * (1.0 if pass_ == 0 else 0.55)
				if k == 0 and pass_ == 0:
					# What's between and beside the wheels is flattened too.
					_press(spot + right * wave, 1.7, func(away: float, _flat: Vector2) -> Vector3:
						return Vector3((1.0 - smoothstep(0.55, 1.0, away)) * strong * lerpf(0.25, 0.5, soft), 0.0, 0.0))
				for side: float in [-1.0, 1.0]:
					_press(spot + right * (side * GAUGE + wave), WHEEL, func(away: float, _flat: Vector2) -> Vector3:
						var in_it := 1.0 - smoothstep(0.45, 1.0, away)
						return Vector3(in_it * strong * (0.55 + 0.45 * soft), in_it * strong * (0.35 + 0.65 * soft), (1.0 - away * away) * standing * strong))


## A narrow path, trodden bare in the middle.
func _walk(from: Vector3, to: Vector3) -> void:
	var right := (to - from).normalized().cross(Vector3.UP)
	for i in 41:
		var t := i / 40.0
		_press(from.lerp(to, t) + right * 0.5 * sin(t * 5.0), 0.55, func(away: float, _flat: Vector2) -> Vector3:
			return Vector3(0.7 * (1.0 - away * away), 0.0, 0.0))


## Ground stood and turned on until nothing grows, ragged toward its edge.
func _trample(middle: Vector3, radius: float, much: float) -> void:
	_press(middle, radius, func(away: float, flat: Vector2) -> Vector3:
		var ragged := (SurfaceMaterials.macro_at(flat * 0.11) - 0.5) * 0.9
		return Vector3(much * (1.0 - smoothstep(0.45, 1.0, away + ragged)), 0.0, 0.0))


## A hollow where rain stays for days.
func _soak(middle: Vector3, radius: float) -> void:
	_press(middle, radius * 1.5, func(away: float, flat: Vector2) -> Vector3:
		var deep := 1.0 - smoothstep(0.25, 0.95, away + (SurfaceMaterials.macro_at(flat * 0.3) - 0.5) * 0.8)
		return Vector3(0.9 * deep, 0.35 * deep, deep))


# --- What stands there ------------------------------------------------------

## Puts it all into `fair`; `lamps` is how bright the fair's lights are.
func furnish(fair: Node3D, lamps: float) -> void:
	var cars: Array[Array] = []
	var folk: Array[Transform3D] = []
	for title: String in things:
		var at_all: Array[Transform3D] = []
		at_all.assign(things[title])
		if PAINTS.has(title):
			for place in at_all:
				cars.append([title, place, PAINTS[title]])
		elif title == "folk":
			folk = at_all
		else:
			var some := PhotorealFairground.stock("Infield_" + title, title, at_all, lamps)
			some.visibility_range_end = 150.0
			fair.add_child(some)
	if not cars.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 29
		PhotorealFairground.park(fair, "InfieldTrucks", cars, rng)
	if not folk.is_empty():
		PhotorealCrew.stand(fair, folk)
	if lamps > 0.0:
		PhotorealFairground._light_lots(fair, things.get("lot_lamp", []), lamps)
