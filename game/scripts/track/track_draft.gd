# SPDX-License-Identifier: GPL-3.0-or-later
# A track being drawn: what's in its file (see docs/MODDING.md), with ways to
# change it and to change it back. It need not work yet; check() says what's
# in the way. Knows nothing of the screen.
class_name TrackDraft
extends RefCounted

const LEAST_CORNERS := 3
const MOST_CORNERS := 64
const RADIUS := [16.0, 250.0]
## What a new corner asks for. It gets less where there's no room.
const NEW_RADIUS := 30.0
const MAX_UNDO := 200
## The same kind of change this soon after the last is undone with it.
const SAME_MS := 900
const FIRST_KEYS := ["name", "about", "width", "banking", "start", "stand", "groove", "comment", "corners", "props"]

## The file's contents. Corners hold the radius asked for; see fitted().
var track := {}
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _last := ["", 0]


static func fresh(title: String) -> TrackDraft:
	var draft := TrackDraft.new()
	draft.track = {"name": title, "width": 16.0, "corners": [[65.0, -75.0, 34.0], [-65.0, -75.0, 34.0], [-65.0, 75.0, 34.0], [65.0, 75.0, 34.0]], "props": []}
	return draft


## From a track's file, or null if it hasn't even got corners.
static func parse(text: String) -> TrackDraft:
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return null
	var raw: Dictionary = json.data
	var corners = raw.get("corners")
	if typeof(corners) != TYPE_ARRAY or corners.size() < LEAST_CORNERS or corners.size() > MOST_CORNERS or not corners.all(func(c): return TrackCatalog._is_point(c, 3)):
		return null
	var draft := TrackDraft.new()
	for key in TrackCatalog.KEYS:
		if raw.has(key):
			draft.track[key] = raw[key]
	draft.track.name = CarCatalog._text(raw.get("name", ""), CarCatalog.MAX_NAME)
	draft.track.width = clampf(raw.width, TrackCatalog.WIDTH[0], TrackCatalog.WIDTH[1]) if typeof(raw.get("width")) in [TYPE_INT, TYPE_FLOAT] else 16.0
	if raw.has("banking") and not typeof(raw.banking) in [TYPE_INT, TYPE_FLOAT]:
		draft.track.erase("banking")
	if raw.has("start") and not typeof(raw.start) in [TYPE_INT, TYPE_FLOAT]:
		draft.track.erase("start")
	var props = raw.get("props", [])
	draft.track.props = props.filter(func(p): return typeof(p) == TYPE_DICTIONARY and TrackCatalog.PROPS.has(p.get("is")) and TrackCatalog._is_point(p.get("at"), 2)) if typeof(props) == TYPE_ARRAY else []
	return draft


# --- Changing it ------------------------------------------------------------------

## Call before every change. `kind` joins a run of small ones into one step.
func remember(kind := "") -> void:
	var now := Time.get_ticks_msec()
	var same: bool = kind != "" and kind == _last[0] and now - _last[1] < SAME_MS
	_last = [kind, now]
	if same:
		return
	_undo.append(track.duplicate(true))
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func undo() -> bool:
	return _swap(_undo, _redo)


func redo() -> bool:
	return _swap(_redo, _undo)


func _swap(from: Array[Dictionary], to: Array[Dictionary]) -> bool:
	if from.is_empty():
		return false
	to.append(track.duplicate(true))
	track = from.pop_back()
	_last = ["", 0]
	return true


## Forgets the last remembered step, for a change that came to nothing.
func take_back() -> void:
	if not _undo.is_empty():
		track = _undo.pop_back()


func corner(i: int) -> Vector2:
	return Vector2(track.corners[i][0], track.corners[i][1])


func prop(i: int) -> Vector2:
	return Vector2(track.props[i].at[0], track.props[i].at[1])


func move_corner(i: int, to: Vector2) -> void:
	to = to.round().clampf(-TrackCatalog.REACH, TrackCatalog.REACH)
	track.corners[i][0] = to.x
	track.corners[i][1] = to.y


func move_prop(i: int, to: Vector2) -> void:
	to = (to * 2.0).round().clampf(-580.0, 580.0) * 0.5
	track.props[i].at = [to.x, to.y]


## From the radius it has, not the one it once asked for: every press shows.
func change_radius(i: int, by: float) -> void:
	track.corners[i][2] = clampf(roundf(fitted()[i][2] + by), RADIUS[0], RADIUS[1])


func turn_prop(i: int, degrees: float) -> void:
	var turn = track.props[i].get("turn", 0.0)
	track.props[i].turn = fposmod((turn if typeof(turn) in [TYPE_INT, TYPE_FLOAT] else 0.0) + degrees, 360.0)


## The edge nearest to a spot: the corner it leaves from.
func nearest_edge(at: Vector2) -> int:
	var best := 0
	var least := INF
	var n: int = track.corners.size()
	for i in n:
		var off := at.distance_to(Geometry2D.get_closest_point_to_segment(at, corner(i), corner((i + 1) % n)))
		if off < least:
			least = off
			best = i
	return best


## A new corner in the nearest edge. Returns which it is, or -1.
func add_corner(at: Vector2) -> int:
	if track.corners.size() >= MOST_CORNERS:
		return -1
	var i := nearest_edge(at) + 1
	track.corners.insert(i, [0.0, 0.0, NEW_RADIUS])
	move_corner(i, at)
	_renumber(i, 1)
	return i


func remove_corner(i: int) -> bool:
	if track.corners.size() <= LEAST_CORNERS:
		return false
	track.corners.remove_at(i)
	_renumber(i, -1)
	return true


## What names a corner by its number (from 1) follows it. `at` is the place
## (from 0) where one came or went.
func _renumber(at: int, by: int) -> void:
	for holder in [[track, "start"], [track.get("stand"), "after"]]:
		if typeof(holder[0]) == TYPE_DICTIONARY and typeof(holder[0].get(holder[1])) in [TYPE_INT, TYPE_FLOAT]:
			var number := int(holder[0][holder[1]])
			if number > at + (1 if by < 0 else 0):
				holder[0][holder[1]] = number + by
			elif by < 0 and number == at + 1:
				holder[0].erase(holder[1])


func add_prop(kind: String, at: Vector2) -> int:
	if track.props.size() >= TrackCatalog.MAX_PROPS:
		return -1
	track.props.append({"is": kind, "at": [0.0, 0.0]})
	move_prop(track.props.size() - 1, at)
	return track.props.size() - 1


func set_start(at: Vector2) -> void:
	track.start = nearest_edge(at) + 1


# --- What comes of it ---------------------------------------------------------------

func _bend(i: int) -> float:
	var n: int = track.corners.size()
	return (corner(i) - corner(i - 1 if i > 0 else n - 1)).angle_to(corner((i + 1) % n) - corner(i))


## The corners as [x, z, radius], each radius cut to what there's room for.
func fitted() -> Array:
	var n: int = track.corners.size()
	var trims := []
	for i in n:
		trims.append(track.corners[i][2] * tan(minf(absf(_bend(i)), deg_to_rad(175.0)) * 0.5))
	var share := []
	share.resize(n)
	share.fill(1.0)
	for i in n:
		var next := (i + 1) % n
		var need: float = trims[i] + trims[next]
		var have := corner(i).distance_to(corner(next))
		if need > have:
			share[i] = minf(share[i], have / need)
			share[next] = minf(share[next], have / need)
	var out := []
	for i in n:
		out.append([track.corners[i][0], track.corners[i][1], floorf(track.corners[i][2] * share[i] * 10.0) / 10.0])
	return out


## Down the middle of the track, all the way round, whether it works or not:
## {"line": points, "exits": where each corner lets go, "entries": where it starts}.
func outline() -> Dictionary:
	var corners := fitted()
	var n := corners.size()
	var line := PackedVector2Array()
	var entries := PackedVector2Array()
	var exits := PackedVector2Array()
	for i in n:
		var at := corner(i)
		var into := (at - corner(i - 1 if i > 0 else n - 1)).normalized()
		var out := (corner((i + 1) % n) - at).normalized()
		var bend := _bend(i)
		var radius: float = corners[i][2]
		var trim := radius * tan(minf(absf(bend), deg_to_rad(175.0)) * 0.5)
		entries.append(at - into * trim)
		exits.append(at + out * trim)
		var middle := entries[i] + into.orthogonal() * -signf(bend) * radius
		var steps := maxi(1, ceili(absf(bend) * radius / 4.0))
		for k in steps + 1:
			line.append(middle + (entries[i] - middle).rotated(bend * k / steps))
	return {"line": line, "entries": entries, "exits": exits}


## The corner whose straight has the start line, from 0.
func start_after() -> int:
	var n: int = track.corners.size()
	if track.has("start") and int(track.start) >= 1 and int(track.start) <= n:
		return int(track.start) - 1
	var shape := outline()
	var best := 0
	for i in n:
		if shape.exits[i].distance_to(shape.entries[(i + 1) % n]) > shape.exits[best].distance_to(shape.entries[(best + 1) % n]) + 0.01:
			best = i
	return best


## The file as it would be saved.
func text() -> String:
	var out := track.duplicate(true)
	out.corners = fitted()
	if out.props.is_empty():
		out.erase("props")
	var lines := PackedStringArray()
	for key: String in FIRST_KEYS:
		if not out.has(key):
			continue
		if key in ["corners", "props"]:
			lines.append("\t\"%s\": [\n\t\t%s\n\t]" % [key, ",\n\t\t".join(out[key].map(func(one): return JSON.stringify(_short(one))))])
		else:
			lines.append("\t\"%s\": %s" % [key, JSON.stringify(_short(out[key]))])
	return "{\n%s\n}\n" % ",\n".join(lines)


## Whole numbers without ".0".
static func _short(value):
	if typeof(value) == TYPE_FLOAT and value == roundf(value) and absf(value) < 1.0e9:
		return int(value)
	if typeof(value) == TYPE_ARRAY:
		return value.map(_short)
	if typeof(value) == TYPE_DICTIONARY:
		var out := {}
		for key in value:
			out[key] = _short(value[key])
		return out
	return value


## {"problems", "recipe" (as from TrackCatalog.read(), {} if there are any),
## "corners", "props" (which ones the problems name), "spots" (where)}.
func check() -> Dictionary:
	var problems := PackedStringArray()
	var recipe := TrackCatalog.read(JSON.parse_string(text()), problems)
	var out := {"problems": problems, "recipe": recipe, "corners": [], "props": [], "spots": []}
	var corner_name := RegEx.create_from_string("^corners? (\\d+)(?: and (\\d+))?")
	var prop_name := RegEx.create_from_string("^prop (\\d+)")
	var spot_name := RegEx.create_from_string("near \\[(-?\\d+), (-?\\d+)\\]")
	for problem in problems:
		var found := corner_name.search(problem)
		if found != null:
			for k in [1, 2]:
				if found.get_string(k) != "":
					out.corners.append(int(found.get_string(k)) - 1)
		found = prop_name.search(problem)
		if found != null:
			out.props.append(int(found.get_string(1)) - 1)
		found = spot_name.search(problem)
		if found != null:
			out.spots.append(Vector2(float(found.get_string(1)), float(found.get_string(2))))
	# Not a problem, but marked on the map all the same.
	if not recipe.is_empty() and not recipe.sags.is_empty():
		var path := DHTrackPath.new()
		path.set_path(recipe.start, recipe.heading, recipe.segments, recipe.width, 0.0)
		for along: float in recipe.sags:
			var at := path.point(along, 0.0)
			out.spots.append(Vector2(at.x, at.z))
	return out


func lap_length() -> float:
	var shape := outline()
	var length := 0.0
	for i in shape.line.size():
		length += shape.line[i].distance_to(shape.line[(i + 1) % shape.line.size()])
	return length
