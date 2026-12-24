# SPDX-License-Identifier: GPL-3.0-or-later
# Every accessory the game knows, by number: our own (OURS) first, then those
# from mods. Ours are written in the same JSON as anybody's, in
# res://assets/accessories. As with cars, a mod's numbers mean nothing on
# another computer, so the recipe goes along instead: see pack().
#
# A recipe is a mount, a list of simple parts and what they do to the car.
# docs/MODDING.md describes it.
class_name AccessoryCatalog
extends RefCounted

const FOLDER := "res://assets/accessories"
const OURS := ["number_sign", "light_bar", "flag", "bull_horns", "blower", "stacks", "wing", "fuel_drum", "push_bar", "teeth", "spare_tire", "tin_cans", "side_pipes", "armor"]
## Where they go, one on each, and what the menu calls it.
const MOUNTS := ["roof", "hood", "trunk", "front", "rear", "sides"]
const MOUNT_NAMES := ["Roof", "Hood", "Trunk", "Front", "Rear", "Sides"]

const MAX_RECIPE := 32768
const MAX_ACCESSORIES := 1024
const MAX_PARTS := 200
const MAX_POINTS := 64
const MAX_SAY := 24
## What career mode asks for one that doesn't say.
const PRICE := 100
## Metres from the mount.
const REACH := 8.0

const KEYS := ["name", "mount", "about", "price", "parts", "effect", "loosens", "drops", "stretch", "model", "comment"]
## Kilos, shares, and square metres of drag.
const EFFECTS := {"weight": [0.0, 10000.0], "power": [0.0, 50.0], "grip": [0.1, 10.0], "drag": [0.0, 20.0], "body": [0.1, 10.0]}
## What each kind of part needs, and what it may have besides.
const PARTS := {
	"box": [["size"], ["at", "turn"]], "ball": [["size"], ["at", "turn"]],
	"cylinder": [["radius", "height"], ["top", "at", "turn"]],
	"pipe": [["points", "radius"], []], "plate": [["points"], ["thick"]],
	"text": [["say", "height"], ["at", "turn"]],
}
const FOR_ANY := ["is", "look", "color", "glow", "mirror", "comment"]
const LOOKS := ["matte", "chrome", "paint", "lamp"]

static var _all: Array[Dictionary] = []
static var _numbers := {}


static func count() -> int:
	_load_ours()
	return _all.size()


## {id, text, name, about, price, mount, parts, effect, loosens, drops, stretch, model, listed}, or {}.
static func recipe(number: int) -> Dictionary:
	return _all[number] if number >= 0 and number < count() else {}


## Those that go on `mount` and are there to pick.
static func choices(mount: String) -> Array[int]:
	var list: Array[int] = []
	for number in count():
		if _all[number].listed and _all[number].mount == mount:
			list.append(number)
	return list


static func find(id: String) -> int:
	for number in count():
		if _all[number].listed and _all[number].id == id:
			return number
	return -1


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
			push_error("accessory %s: %s" % [id, "; ".join(problems)])


static func _admit(id: String, text: String, problems: PackedStringArray, listed: bool) -> int:
	var key := "%s\n%s" % [id, text.sha256_text()]
	if _numbers.has(key):
		if listed:
			_all[_numbers[key]].listed = true
		return _numbers[key]
	if text.length() > MAX_RECIPE:
		problems.append("the file is too long")
		return -1
	if _all.size() >= MAX_ACCESSORIES:
		problems.append("there are too many accessories already")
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


## A tidy set from anything: known numbers, one to a mount, in mount order.
static func clean(raw) -> Array:
	var by_mount := {}
	if typeof(raw) == TYPE_ARRAY:
		for number in raw.slice(0, 32):
			if typeof(number) == TYPE_INT and not recipe(number).is_empty():
				by_mount[recipe(number).mount] = number
	return MOUNTS.filter(func(mount): return by_mount.has(mount)).map(func(mount): return by_mount[mount])


## What a set is like anywhere else: names for ours, recipes for mods'.
static func pack(numbers: Array) -> Array:
	return numbers.map(func(number: int):
		return _all[number].id if number < OURS.size() else {"id": _all[number].id, "recipe": _all[number].text})


## The numbers here of a set packed anywhere, from untrusted data.
static func unpack(raw) -> Array:
	return clean(unpack_all(raw, MOUNTS.size()))


## The same for a shelf full, with any number to a mount.
static func unpack_all(raw, most: int) -> Array:
	var numbers := []
	if typeof(raw) == TYPE_ARRAY:
		for item in raw.slice(0, most):
			if typeof(item) == TYPE_STRING and OURS.has(item):
				numbers.append(OURS.find(item))
			elif typeof(item) == TYPE_DICTIONARY and typeof(item.get("id")) == TYPE_STRING and typeof(item.get("recipe")) == TYPE_STRING \
					and item.id.length() <= 80 and item.recipe.length() <= MAX_RECIPE:
				numbers.append(admit(item.id, item.recipe))
	return numbers.filter(func(number): return number >= 0)


## What a bot might have bolted on: usually nothing.
static func pick(seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var numbers := []
	for mount in MOUNTS:
		var list := choices(mount)
		if rng.randf() < 0.14 and not list.is_empty():
			numbers.append(list[rng.randi_range(0, list.size() - 1)])
	return numbers


## "+35 kg, +6% power", or "" if it's only for looks.
static func effect_text(number: int) -> String:
	var effect: Dictionary = recipe(number).get("effect", {})
	var said := PackedStringArray()
	if effect.get("weight", 0.0) >= 0.5:
		said.append("+%d kg" % roundi(effect.weight))
	for key in ["power", "grip", "body"]:
		var change := roundi((effect.get(key, 1.0) - 1.0) * 100.0)
		if change != 0:
			said.append("%+d%% %s" % [change, {"body": "strength"}.get(key, key)])
	if effect.get("drag", 0.0) > 0.0:
		said.append("more drag")
	return ", ".join(said)


# --- Reading a recipe -----------------------------------------------------------

static func read(raw, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		problems.append("the file must hold one { ... }")
		return {}
	for key in raw:
		if not KEYS.has(key):
			problems.append("\"%s\" isn't something an accessory has" % str(key).left(40))
	var title := CarCatalog._text(raw.get("name", ""), CarCatalog.MAX_NAME)
	if title.is_empty():
		problems.append("the accessory needs a \"name\"")
	var mount = raw.get("mount")
	if typeof(mount) != TYPE_STRING or not MOUNTS.has(mount):
		problems.append("\"mount\" must be one of: %s" % ", ".join(MOUNTS))
	var effect := CarCatalog._numbers_in(raw, "effect", EFFECTS, problems)
	var when := {"loosens": 45.0, "drops": 18.0}
	for key in when:
		var value = raw.get(key, when[key])
		if not _is_number(value, 0.0, 100.0):
			problems.append("\"%s\" must be a number from 0 to 100" % key)
		else:
			when[key] = float(value)
	var price = raw.get("price", PRICE)
	if not _is_number(price, 0.0, 1000000.0):
		problems.append("\"price\" must be a number from 0 to 1000000")
	if typeof(raw.get("stretch", false)) != TYPE_BOOL:
		problems.append("\"stretch\" must be true or false")
	if raw.has("model") and ModModels.tidy(raw.model) == "":
		problems.append("\"model\" must be the name of a .glb file beside this one")
	var parts := []
	var given = raw.get("parts")
	if given == null and raw.has("model"):
		pass  # seen only by those who have the mod
	elif typeof(given) != TYPE_ARRAY or given.is_empty() or given.size() > MAX_PARTS:
		problems.append("\"parts\" must be a list of 1 to %d parts" % MAX_PARTS)
	else:
		for i in given.size():
			var part := _read_part(given[i], "part %d" % (i + 1), problems)
			if problems.size() > 12:
				break
			parts.append(part)
	if not problems.is_empty():
		return {}
	return {"name": title, "model": raw.get("model", ""), "about": CarCatalog._text(raw.get("about", ""), CarCatalog.MAX_ABOUT), "price": int(price), "mount": mount, "parts": parts, "effect": effect,
		"loosens": when.loosens, "drops": when.drops, "stretch": raw.get("stretch", false)}


static func _read_part(raw, where: String, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or typeof(raw.get("is")) != TYPE_STRING or not PARTS.has(raw.get("is")):
		problems.append("%s needs an \"is\": %s" % [where, ", ".join(PARTS.keys())])
		return {}
	var kind: String = raw["is"]
	var at := "%s (%s)" % [where, kind]
	for key in PARTS[kind][0]:
		if not raw.has(key):
			problems.append("%s needs \"%s\"" % [at, key])
	var out := {"is": kind, "at": Vector3.ZERO, "turn": Vector3.ZERO, "thick": 0.01}
	for key in raw:
		var value = raw[key]
		if not (PARTS[kind][0].has(key) or PARTS[kind][1].has(key) or FOR_ANY.has(key)):
			problems.append("%s can't have \"%s\"" % [at, str(key).left(40)])
			continue
		var fine := true
		match key:
			"at":
				fine = _is_point(value, REACH)
				if fine:
					out.at = _vector(value)
			"turn":
				fine = _is_point(value, 3600.0)
				if fine:
					out.turn = _vector(value) * (PI / 180.0)
			"size":
				fine = _is_point(value, REACH) and value.all(func(v): return v >= 0.002)
				if fine:
					out.size = _vector(value)
			"radius", "thick":
				fine = _is_number(value, 0.002, 3.0)
				out[key] = value
			"height":
				fine = _is_number(value, 0.002, REACH)
				out[key] = value
			"top":
				fine = _is_number(value, 0.0, 3.0)
				out[key] = value
			"points":
				fine = typeof(value) == TYPE_ARRAY and value.size() >= (2 if kind == "pipe" else 3) and value.size() <= MAX_POINTS and value.all(_is_point.bind(REACH))
				if fine:
					out.points = value.map(_vector)
					for i in value.size() - 1:
						fine = fine and out.points[i].distance_to(out.points[i + 1]) > 0.001
			"say":
				out.say = CarCatalog._text(value, MAX_SAY)
				fine = not out.say.is_empty()
			"look":
				fine = LOOKS.has(value)
			"color":
				fine = typeof(value) == TYPE_STRING and value.length() < 40 and Color.from_string(value, Color(0, 0, 0, 0)).a > 0.0
			"glow":
				fine = _is_number(value, 0.0, 1.0)
			"mirror":
				fine = typeof(value) == TYPE_BOOL
		if not fine:
			problems.append("%s: \"%s\" can't be %s" % [at, key, str(value).left(40)])
	if not problems.is_empty():
		return {}
	out.look = raw.get("look", "matte")
	var color := Color.from_string(raw.get("color", {"matte": "#2a2a2a", "chrome": "#c8c8cc", "lamp": "#ffb020"}.get(out.look, "white")), Color.WHITE)
	color.a = raw.get("glow", 0.6) if out.look == "lamp" else 1.0
	out.color = color
	out.mirror = raw.get("mirror", false)
	return out


static func _is_number(value, low: float, high: float) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= low and value <= high


static func _is_point(value, reach: float) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() == 3 and value.all(_is_number.bind(-reach, reach))


static func _vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])
