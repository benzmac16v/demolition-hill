# SPDX-License-Identifier: GPL-3.0-or-later
# Every paint job the game knows, by number: our own (OURS) first, then those
# from mods. Numbers, ids and what's sent to others work as for accessories
# (AccessoryCatalog). -1 is the car's plain paint.
#
# A paint job is a list of shapes, letters and pictures on the car's sides and
# top, measured in metres on a sedan and stretched to fit every other car.
# docs/MODDING.md describes it; PaintSheet draws it.
class_name PaintCatalog
extends RefCounted

const FOLDER := "res://assets/paint"
const OURS := ["racing_stripes", "flames", "checkers", "lightning", "two_tone", "roundel", "stars", "shark", "bait_and_ice", "drips"]

const MAX_RECIPE := 32768
const MAX_JOBS := 1024
const MAX_PARTS := 200
const MAX_POINTS := 64
const MAX_SAY := 24
## What career mode asks for one that doesn't say.
const PRICE := 75

const KEYS := ["name", "about", "price", "parts", "comment"]
const PLACES := ["sides", "left", "right", "top"]
## What each kind of part needs, and what it may have besides.
const PARTS := {
	"shape": [["points"], []], "line": [["points", "width"], []], "disc": [["at", "radius"], []],
	"checks": [["from", "to", "step"], []], "text": [["say", "at", "height"], ["turn", "edge", "font"]],
	"number": [["at", "height"], ["turn", "edge", "font"]], "picture": [["file", "at", "size"], ["turn"]],
}
const FOR_ANY := ["is", "on", "color", "mirror", "comment"]
const FONTS := ["slab", "narrow"]
## Metres: room round a sedan of 5.4 by 1.7 by 2.
const REACH := 12.0

static var _all: Array[Dictionary] = []
static var _numbers := {}


static func count() -> int:
	_load_ours()
	return _all.size()


## {id, text, name, about, price, parts, numbered, listed}, or {}.
static func recipe(number: int) -> Dictionary:
	return _all[number] if number >= 0 and number < count() else {}


static func choices() -> Array[int]:
	var list: Array[int] = []
	for number in count():
		if _all[number].listed:
			list.append(number)
	return list


static func name_of(number: int) -> String:
	return recipe(number).get("name", "Plain")


static func find(id: String) -> int:
	for number in choices():
		if _all[number].id == id:
			return number
	return -1


## The same job as its mod has it now; itself if the mod is gone.
static func as_now(number: int) -> int:
	if recipe(number).is_empty() or recipe(number).listed:
		return clean(number)
	var found := find(recipe(number).id)
	return found if found >= 0 else number


static func unlist() -> void:
	for number in range(OURS.size(), count()):
		_all[number].listed = false


## Takes a recipe in. Returns its number, or -1 with the reasons in `problems`.
static func admit(id: String, text: String, problems := PackedStringArray(), listed := false) -> int:
	_load_ours()
	return _admit(id, text, problems, listed)


static func _load_ours() -> void:
	if not _all.is_empty():
		return
	for id: String in OURS:
		var problems := PackedStringArray()
		if _admit(id, FileAccess.get_file_as_string("%s/%s.json" % [FOLDER, id]), problems, true) < 0:
			push_error("paint job %s: %s" % [id, "; ".join(problems)])


static func _admit(id: String, text: String, problems: PackedStringArray, listed: bool) -> int:
	var key := "%s\n%s" % [id, text.sha256_text()]
	if _numbers.has(key):
		if listed:
			_all[_numbers[key]].listed = true
		return _numbers[key]
	if text.length() > MAX_RECIPE:
		problems.append("the file is too long")
		return -1
	if _all.size() >= MAX_JOBS:
		problems.append("there are too many paint jobs already")
		return -1
	var json := JSON.new()
	if json.parse(text) != OK:
		problems.append("line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		return -1
	var made := read(json.data, problems)
	if made.is_empty():
		return -1
	made.merge({"id": id, "text": text, "listed": listed})
	_all.append(made)
	_numbers[key] = _all.size() - 1
	return _all.size() - 1


static func clean(number) -> int:
	return number if typeof(number) == TYPE_INT and number >= 0 and number < count() else -1


## What a job is like anywhere else: a name for ours, the recipe for a mod's.
static func pack(number: int) -> Variant:
	if clean(number) < 0:
		return ""
	return _all[number].id if number < OURS.size() else {"id": _all[number].id, "recipe": _all[number].text}


## The number here of a job packed anywhere, from untrusted data.
static func unpack(raw) -> int:
	if typeof(raw) == TYPE_STRING:
		return OURS.find(raw)
	if typeof(raw) == TYPE_DICTIONARY and typeof(raw.get("id")) == TYPE_STRING and typeof(raw.get("recipe")) == TYPE_STRING \
			and raw.id.length() <= 80 and raw.recipe.length() <= MAX_RECIPE:
		return admit(raw.id, raw.recipe)
	return -1


## What a bot turns up in: mostly plain paint.
static func pick(seed_value: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var list := choices()
	return list[rng.randi_range(0, list.size() - 1)] if rng.randf() < 0.3 else -1


# --- Reading a recipe -----------------------------------------------------------

static func read(raw, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		problems.append("the file must hold one { ... }")
		return {}
	for key in raw:
		if not KEYS.has(key):
			problems.append("\"%s\" isn't something a paint job has" % str(key).left(40))
	var title := CarCatalog._text(raw.get("name", ""), CarCatalog.MAX_NAME)
	if title.is_empty():
		problems.append("the paint job needs a \"name\"")
	var price = raw.get("price", PRICE)
	if not AccessoryCatalog._is_number(price, 0.0, 1000000.0):
		problems.append("\"price\" must be a number from 0 to 1000000")
	var parts := []
	var given = raw.get("parts")
	if typeof(given) != TYPE_ARRAY or given.is_empty() or given.size() > MAX_PARTS:
		problems.append("\"parts\" must be a list of 1 to %d parts" % MAX_PARTS)
	else:
		for i in given.size():
			parts.append(_read_part(given[i], "part %d" % (i + 1), problems))
			if problems.size() > 12:
				break
	if not problems.is_empty():
		return {}
	return {"name": title, "about": CarCatalog._text(raw.get("about", ""), CarCatalog.MAX_ABOUT), "price": int(price), "parts": parts,
		"numbered": parts.any(func(part): return part.is == "number")}


static func _read_part(raw, where: String, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or typeof(raw.get("is")) != TYPE_STRING or not PARTS.has(raw.get("is")):
		problems.append("%s needs an \"is\": %s" % [where, ", ".join(PARTS.keys())])
		return {}
	var kind: String = raw["is"]
	var at := "%s (%s)" % [where, kind]
	for key in PARTS[kind][0]:
		if not raw.has(key):
			problems.append("%s needs \"%s\"" % [at, key])
	var out := {"is": kind, "on": "sides", "color": Color.WHITE, "mirror": false, "turn": 0.0, "font": "slab"}
	for key in raw:
		var value = raw[key]
		if not (PARTS[kind][0].has(key) or PARTS[kind][1].has(key) or FOR_ANY.has(key)):
			problems.append("%s can't have \"%s\"" % [at, str(key).left(40)])
			continue
		var fine := true
		match key:
			"on":
				fine = PLACES.has(value)
				out[key] = value
			"at", "from", "to", "size":
				fine = _is_spot(value) and (key != "size" or value.min() > 0.0)
				if fine:
					out[key] = Vector2(value[0], value[1])
			"points":
				fine = typeof(value) == TYPE_ARRAY and value.size() >= (2 if kind == "line" else 3) and value.size() <= MAX_POINTS and value.all(_is_spot)
				if fine:
					out.points = PackedVector2Array(value.map(func(v): return Vector2(v[0], v[1])))
					if kind == "shape" and Geometry2D.triangulate_polygon(out.points).is_empty():
						problems.append("%s: its outline crosses itself" % at)
			"width", "radius", "height":
				fine = AccessoryCatalog._is_number(value, 0.005, REACH)
				out[key] = value
			"step":
				fine = AccessoryCatalog._is_number(value, 0.03, REACH)
				out[key] = value
			"turn":
				fine = AccessoryCatalog._is_number(value, -360.0, 360.0)
				out[key] = deg_to_rad(value) if fine else 0.0
			"say":
				out.say = CarCatalog._text(value, MAX_SAY)
				fine = not out.say.is_empty()
			"font":
				fine = FONTS.has(value)
				out[key] = value
			"file":
				fine = ModModels.tidy(value, ["png", "jpg", "jpeg"]) != ""
				out[key] = value
			"color", "edge":
				fine = typeof(value) == TYPE_STRING and value.length() < 40 and Color.from_string(value, Color(0, 0, 0, 0)).a > 0.0
				if fine:
					out[key] = Color.from_string(value, Color.WHITE)
			"mirror":
				fine = typeof(value) == TYPE_BOOL
				out[key] = value
		if not fine:
			problems.append("%s: \"%s\" can't be %s" % [at, key, str(value).left(40)])
	return out


static func _is_spot(value) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() == 2 and value.all(AccessoryCatalog._is_number.bind(-REACH, REACH))
