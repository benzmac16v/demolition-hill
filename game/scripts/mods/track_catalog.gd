# SPDX-License-Identifier: GPL-3.0-or-later
# Every track the game knows, by number: our own (RaceTrack.Layout) first,
# then mods', in the order they turned up. As with cars (see CarCatalog),
# those later numbers mean nothing outside this computer, so saves and
# network messages carry the track itself: see pack() and unpack().
#
# A track is JSON: its corners, and what to put round it. docs/MODDING.md
# describes it. The only shapes turned down are ones that can't be driven or
# built.
class_name TrackCatalog
extends RefCounted

const OURS := 4
const MAX_TEXT := 32768
## Longer circuits of ours, made for arcade races and on offer for races and
## the hill too. They're recipes like a mod's, so they travel over the network
## the same way.
const ARCADE_DIR := "res://assets/tracks/"
const ARCADE := ["county_loop", "salvage_speedway", "dead_mans_eight", "switchback_quarry"]
## A lap this long is good for an arcade race, and changes how the others are
## run: see RaceRules.laps_for and HillRound.ride_laps.
const LONG_LAP := 900.0
## Every version driven in the editor is one.
const MAX_TRACKS := 2048
const KEYS := ["name", "about", "width", "banking", "corners", "start", "stand", "groove", "props", "comment"]
const PROPS := ["tyres", "hay", "booth", "tree", "car"]
const MAX_PROPS := 400

const WIDTH := [12.0, 40.0]
const BANKING := [0.0, 35.0]
## Corners lie this far from the middle at most: the ground is 600 m square.
const REACH := 220.0
const LAP := [200.0, 2400.0]
const TIGHTEST := 16.0  # m, for the truck and its trailer
const SHORTEST_START := 24.0  # m of straight
const WALL := 0.7
## Metres a prop's middle keeps from the wall.
const PROP_ROOM := {"tyres": 0.5, "hay": 0.6, "booth": 2.6, "tree": 1.5, "car": 2.8}
const STAND_DEPTH := 10.0
const STAND_GAP := 3.0
## Stretches crossing at less than this run into each other instead.
const LEAST_CROSSING_DEGREES := 35.0

static var _mods: Array[Dictionary] = []
static var _numbers := {}


static func count() -> int:
	return OURS + _mods.size()


static func is_ours(layout: int) -> bool:
	return layout < OURS


## The track behind a number, or {} if it's one of ours (or none at all):
## {id, text, name, about, width, banking, start, heading, segments, crossings, sags, stand, groove, props, listed}.
static func recipe(layout: int) -> Dictionary:
	return _mods[layout - OURS] if layout >= OURS and layout < count() else {}


static func name_of(layout: int) -> String:
	return RaceTrack.LAYOUT_NAMES[clampi(layout, 0, OURS - 1)] if is_ours(layout) else str(recipe(layout).get("name", ""))


static func id_of(layout: int) -> String:
	return name_of(layout).to_lower() if is_ours(layout) else str(recipe(layout).get("id", ""))


## The circuits to pick from: ours, and those of the mods that are on.
static func choices() -> Array[int]:
	var list: Array[int] = []
	for layout in count():
		if layout < RaceTrack.CIRCUIT_NAMES.size() or (not is_ours(layout) and recipe(layout).listed):
			list.append(layout)
	return list


static func our_long_ones() -> Array[int]:
	var list: Array[int] = []
	for name: String in ARCADE:
		list.append(admit("arcade/" + name, FileAccess.get_file_as_string(ARCADE_DIR + name + ".json")))
	return list


## The circuits for an arcade race: our long ones, and any long ones of mods.
static func arcade_choices() -> Array[int]:
	var list := our_long_ones()
	for layout in choices():
		if not is_ours(layout) and _lap_of(layout) >= LONG_LAP:
			list.append(layout)
	return list


## What the host can pick: every circuit there is, or only long ones for an
## arcade race. Career events draw theirs from choices().
static func choices_for(arcade: bool) -> Array[int]:
	if arcade:
		return arcade_choices()
	var list: Array[int] = []
	list.assign(range(RaceTrack.CIRCUIT_NAMES.size()))
	list.append_array(our_long_ones())
	list.append_array(choices().filter(func(layout): return not is_ours(layout)))
	return list


static func _lap_of(layout: int) -> float:
	var lap := 0.0
	var segments: PackedFloat64Array = recipe(layout).segments
	for i in range(0, segments.size(), 2):
		lap += segments[i]
	return lap


## The track on offer under a name, or -1.
static func find(id: String) -> int:
	for layout in choices():
		if id_of(layout) == id:
			return layout
	return -1


static func unlist() -> void:
	for track in _mods:
		track.listed = false


## Takes a track in. Returns its number, or -1 with the reasons in `problems`.
static func admit(id: String, text: String, problems := PackedStringArray(), listed := false) -> int:
	var key := "%s\n%s" % [id, text.sha256_text()]
	if _numbers.has(key):
		if listed:
			recipe(_numbers[key]).listed = true
		return _numbers[key]
	if text.length() > MAX_TEXT:
		problems.append("the file is too long")
		return -1
	if count() >= MAX_TRACKS:
		problems.append("there are too many tracks already")
		return -1
	var json := JSON.new()
	if json.parse(text) != OK:
		problems.append("line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		return -1
	var track := read(json.data, problems)
	if track.is_empty():
		return -1
	# Allowed, but whoever made it should know.
	if not track.sags.is_empty():
		push_warning("track %s: %s" % [id, sag_warning(track)])
	track.merge({"id": id, "text": text, "listed": listed})
	_mods.append(track)
	_numbers[key] = count() - 1
	return count() - 1


## What to tell the maker of a recipe with `sags`: where along the lap the
## banking leaves a dip too sharp to drive, which the game rounds off.
static func sag_warning(track: Dictionary) -> String:
	var places := PackedStringArray()
	for along: float in track.sags:
		places.append("%.0f m" % along)
	return ("banked turns of opposite hand make a sharp dip %s along the lap, which is rounded off: "
		+ "a longer straight between them or less banking avoids it") % " and ".join(places)


## A copy of `config` (a round's, the lobby's, a career event) that makes
## sense anywhere.
static func pack(config: Dictionary) -> Dictionary:
	var out := config.duplicate()
	var track := recipe(int(config.get("layout", 0)))
	if not track.is_empty():
		out.layout = 0
		out.track = {"id": track.id, "recipe": track.text}
	return out


## The number here of a packed config's track, from untrusted data. One that
## can't be built becomes the oval.
static func unpack_layout(from: Dictionary) -> int:
	var track = from.get("track")
	if typeof(track) == TYPE_DICTIONARY and typeof(track.get("id")) == TYPE_STRING and typeof(track.get("recipe")) == TYPE_STRING \
			and track.id.length() <= 80 and track.recipe.length() <= MAX_TEXT:
		return maxi(admit(track.id, track.recipe), 0)
	var layout = from.get("layout")
	return int(layout) if typeof(layout) in [TYPE_INT, TYPE_FLOAT] and layout >= 0 and layout < RaceTrack.CIRCUIT_NAMES.size() else 0


# --- Reading a track --------------------------------------------------------------

static func read(raw, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		problems.append("the file must hold one { ... }")
		return {}
	for key in raw:
		if not KEYS.has(key):
			problems.append("\"%s\" isn't something a track has" % str(key).left(40))
	var title := CarCatalog._text(raw.get("name", ""), CarCatalog.MAX_NAME)
	if title.is_empty():
		problems.append("the track needs a \"name\"")
	var width := _number(raw, "width", 16.0, WIDTH, problems)
	# Without one it's ours: steeper on asphalt, gentler on snow.
	var banking := _number(raw, "banking", -1.0, BANKING, problems)
	var groove := Vector2(0.5, 0.42)
	if raw.has("groove"):
		if _is_point(raw.groove, 2) and raw.groove[0] >= 0.0 and raw.groove[0] <= 1.0 and raw.groove[1] >= 0.05 and raw.groove[1] <= 1.0:
			groove = Vector2(raw.groove[0], raw.groove[1])
		else:
			problems.append("\"groove\" must be [where across the track, how wide], both as shares from 0 to 1")
	var corners := _corners(raw.get("corners"), width, problems)
	if not problems.is_empty():
		return {}
	var shape := _shape(corners, int(_number(raw, "start", 0.0, [1.0, corners.size()], problems)), problems)
	if not problems.is_empty():
		return {}
	var path := DHTrackPath.new()
	var steepest: float = banking if banking >= 0.0 else RaceTrack.BANKING_DEGREES.max() * RaceTrack.MOD_BANKING_SHARE
	if not path.set_path(shape.start, shape.heading, shape.segments, width, deg_to_rad(steepest)):
		problems.append("the corners don't join up into a lap")
		return {}
	if path.get_lap_length() < LAP[0] or path.get_lap_length() > LAP[1]:
		problems.append("a lap is %.0f m; it has to be from %.0f to %.0f" % [path.get_lap_length(), LAP[0], LAP[1]])
		return {}
	var crossings := _crossings(path, width, problems)
	if not problems.is_empty():
		return {}
	var sags := PackedFloat64Array()
	for sag in path.get_sags():
		sags.append(sag.x)
	var stand := _stand(raw, path, width, shape.straights, problems)
	var props := _props(raw.get("props", []), path, width, problems)
	if not problems.is_empty():
		return {}
	return {"name": title, "about": CarCatalog._text(raw.get("about", ""), CarCatalog.MAX_ABOUT), "width": width, "banking": banking,
		"start": shape.start, "heading": shape.heading, "segments": shape.segments, "crossings": crossings, "sags": sags, "stand": stand, "groove": groove, "props": props}


static func _number(raw: Dictionary, key: String, otherwise: float, within: Array, problems: PackedStringArray) -> float:
	if not raw.has(key):
		return otherwise
	var value = raw[key]
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= within[0] and value <= within[1]:
		return float(value)
	problems.append("\"%s\" must be a number from %s to %s" % [key, within[0], within[1]])
	return otherwise


static func _is_point(value, size: int) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() == size and value.all(func(v): return typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(v))


## [x, z, radius] each, as Vector3.
static func _corners(raw, width: float, problems: PackedStringArray) -> Array[Vector3]:
	var corners: Array[Vector3] = []
	if typeof(raw) != TYPE_ARRAY or raw.size() < 3 or raw.size() > 64 or not raw.all(func(corner): return _is_point(corner, 3)):
		problems.append("\"corners\" must be a list of 3 to 64 [x, z, radius]")
		return corners
	var tightest := maxf(TIGHTEST, width * 0.5 + WALL + 1.3)
	for i in raw.size():
		var corner := Vector3(raw[i][0], raw[i][1], raw[i][2])
		if absf(corner.x) > REACH or absf(corner.y) > REACH:
			problems.append("corner %d is more than %.0f m from the middle" % [i + 1, REACH])
		if corner.z < tightest or corner.z > 1000.0:
			problems.append("corner %d has a radius of %.1f m; on a track this wide it has to be %.1f or more" % [i + 1, corner.z, tightest])
		corners.append(corner)
	return corners


## Rounds the corners off and starts the lap on a straight: {start, heading,
## segments, straights}. `after` is the corner it follows, 0 for the longest.
static func _shape(corners: Array[Vector3], after: int, problems: PackedStringArray) -> Dictionary:
	var n := corners.size()
	var at: Array[Vector2] = []
	for corner in corners:
		at.append(Vector2(corner.x, corner.y))
	var bends: Array[float] = []
	var trims: Array[float] = []
	for i in n:
		var into := at[i] - at[i - 1]
		var out := at[(i + 1) % n] - at[i]
		if into.length() < 1.0:
			problems.append("corner %d is on top of the one before" % (i + 1))
			return {}
		var bend := into.angle_to(out)  # + = right, as z points down
		if absf(bend) > deg_to_rad(170.0):
			problems.append("corner %d doubles straight back" % (i + 1))
			return {}
		if absf(bend) < deg_to_rad(0.5):
			bend = 0.0
			problems.append("corner %d is on a straight line and does nothing" % (i + 1))
		bends.append(bend)
		trims.append(corners[i].z * tan(absf(bend) * 0.5))
	var straights: Array[float] = []  # after each corner
	for i in n:
		var left := at[i].distance_to(at[(i + 1) % n]) - trims[i] - trims[(i + 1) % n]
		if left < -0.01:
			problems.append("corners %d and %d are %.1f m too close together for their radii" % [i + 1, (i + 1) % n + 1, -left])
		straights.append(maxf(left, 0.0))
	if not problems.is_empty():
		return {}
	var first := after - 1
	if first < 0:
		first = straights.find(straights.max())
	if straights[first] < SHORTEST_START:
		problems.append("the start needs a straight of at least %.0f m; the one after corner %d is %.0f" % [SHORTEST_START, first + 1, straights[first]])
		return {}
	var run_up := minf(RaceTrack.RUN_UP, straights[first] * 0.5)
	var ahead := (at[(first + 1) % n] - at[first]).normalized()
	var segments := PackedFloat64Array([straights[first] - run_up, 0.0])
	var begins := {first: -run_up}
	var along := straights[first] - run_up
	for k in n:
		var i := (first + 1 + k) % n
		var arc := corners[i].z * absf(bends[i])
		segments.append_array([arc, -signf(bends[i]) / corners[i].z])
		along += arc
		if k < n - 1:
			begins[i] = along
			along += straights[i]
			if straights[i] > 0.01:
				segments.append_array([straights[i], 0.0])
	segments.append_array([run_up, 0.0])
	var list := []  # by corner: [start along the lap, length]
	for i in n:
		list.append([begins[i], straights[i]])
	return {"start": at[first] + ahead * (trims[first] + run_up), "heading": atan2(-ahead.x, -ahead.y), "segments": segments, "straights": list}


## Where the track crosses itself, as the later distance along the lap of
## each crossing. Stretches that touch in any other way are a problem.
static func _crossings(path: DHTrackPath, width: float, problems: PackedStringArray) -> PackedFloat64Array:
	var lap := path.get_lap_length()
	var steps := int(lap / 3.0)
	var step := lap / steps
	var points := PackedVector2Array()
	for i in steps:
		var p := path.point(i * step, 0.0)
		points.append(Vector2(p.x, p.z))
	var room := width + 2.0 * WALL
	# Nearer along the lap than this is only the same bend.
	var apart := ceili(1.75 * (width + 4.0) / step)
	var met := []  # [earlier, later, distance between]
	for i in steps:
		var j := i + apart
		while j < mini(steps, i + steps - apart + 1):
			var gap := points[i].distance_to(points[j])
			if gap > room:
				j += maxi(1, int((gap - room) / step))
				continue
			var a := path.direction(i * step)
			if absf(a.dot(path.direction(j * step))) > cos(deg_to_rad(LEAST_CROSSING_DEGREES)):
				problems.append("it runs into itself near [%.0f, %.0f]: it may cross, at %.0f degrees or more, but not touch" % [points[i].x, points[i].y, LEAST_CROSSING_DEGREES])
				return []
			if absf(path.bank(i * step)) > 0.003 or absf(path.bank(j * step)) > 0.003:
				problems.append("it crosses itself in or beside a banked turn, near [%.0f, %.0f]: only level straights can cross" % [points[i].x, points[i].y])
				return []
			var known := false
			for one in met:
				if absf(one[0] - i * step) < 2.0 * room and absf(one[1] - j * step) < 2.0 * room:
					known = true
					if gap < one[2]:
						one[0] = i * step
						one[1] = j * step
						one[2] = gap
			if not known:
				met.append([i * step, j * step, gap])
			j += 1
	# The grass bank behind a banked turn mustn't spill onto another stretch.
	for i in steps:
		var bank := path.bank(i * step)
		if absf(bank) < 0.003:
			continue
		var high := signf(bank) * width * 0.5
		var far := high + signf(bank) * RaceTrack.embankment_width(width, bank)
		if path.clearance(path.point(i * step, far), i * step) < width * 0.5 + WALL:
			problems.append("the bank behind the turn near [%.0f, %.0f] spills onto the track: less banking, or more room" % [points[i].x, points[i].y])
			return []
	var later := PackedFloat64Array()
	for one in met:
		later.append(one[1])
	return later


## Beside a straight, on the outside, wherever it fits best.
static func _stand(raw: Dictionary, path: DHTrackPath, width: float, straights: Array, problems: PackedStringArray) -> Dictionary:
	var asked = raw.get("stand", {})
	if typeof(asked) != TYPE_DICTIONARY:
		problems.append("\"stand\" must be { ... }")
		return {}
	for key in asked:
		if not key in ["after", "length"]:
			problems.append("\"stand.%s\" isn't something a stand has" % str(key).left(40))
	var after := int(_number(asked, "after", 0.0, [1.0, straights.size()], problems))
	var wanted := _number(asked, "length", 0.0, [10.0, 120.0], problems)
	var order := range(straights.size())
	if after > 0:
		order = [after - 1]
	else:
		order.sort_custom(func(a, b): return straights[a][1] > straights[b][1])
	for i: int in order:
		var length: float = wanted if wanted > 0.0 else clampf(straights[i][1] * 0.6, 14.0, 60.0)
		var middle: float = straights[i][0] + straights[i][1] * 0.5
		var ahead := path.direction(middle)
		for side: float in [1.0, -1.0]:
			var back := ahead.cross(Vector3.UP) * side
			var from: Vector3 = path.point(middle, 0.0) + back * (width * 0.5 + STAND_GAP)
			from.y = 0.0
			if _has_room(path, width, from, back, length):
				return {"front": from, "back": back, "length": length}
	if after > 0:
		problems.append("there's no room for a stand beside the straight after corner %d" % after)
		return {}
	# Out past everything.
	var least := INF
	var lap := path.get_lap_length()
	for i in int(lap):
		least = minf(least, path.point(i, 0.0).x)
	return {"front": Vector3(least - width * 0.5 - 12.0, 0.0, 0.0), "back": Vector3.LEFT, "length": wanted if wanted > 0.0 else 36.0}


static func _has_room(path: DHTrackPath, width: float, from: Vector3, back: Vector3, length: float) -> bool:
	var along := back.cross(Vector3.UP)
	for t in 9:
		for depth in [0.0, STAND_DEPTH * 0.5, STAND_DEPTH]:
			var corner: Vector3 = from + along * (t / 8.0 - 0.5) * length + back * depth
			if path.encloses(corner) or absf(path.locate(corner).y) < width * 0.5 + STAND_GAP - 0.5:
				return false
	return true


static func _props(raw, path: DHTrackPath, width: float, problems: PackedStringArray) -> Array:
	var props := []
	if typeof(raw) != TYPE_ARRAY or raw.size() > MAX_PROPS:
		problems.append("\"props\" must be a list of up to %d" % MAX_PROPS)
		return props
	for i in raw.size():
		var prop = raw[i]
		if typeof(prop) != TYPE_DICTIONARY or not PROPS.has(prop.get("is")) or not _is_point(prop.get("at"), 2):
			problems.append("prop %d must be { \"is\": one of %s, \"at\": [x, z] }" % [i + 1, ", ".join(PROPS)])
			continue
		var turn = prop.get("turn", 0.0)
		if typeof(turn) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(turn):
			problems.append("prop %d's \"turn\" must be degrees" % (i + 1))
			continue
		var at := Vector3(prop.at[0], 0.0, prop.at[1])
		if maxf(absf(at.x), absf(at.z)) > 290.0:
			problems.append("prop %d is off the edge of the fairground" % (i + 1))
			continue
		var on := path.locate(at)
		if absf(on.y) < width * 0.5 + WALL + PROP_ROOM[prop.is]:
			problems.append("prop %d, a %s, stands on the track or in the wall" % [i + 1, prop.is])
			continue
		at.y = path.point(on.x, on.y).y  # up on the bank, if there is one
		props.append({"is": prop.is, "at": at, "turn": deg_to_rad(turn)})
	return props
