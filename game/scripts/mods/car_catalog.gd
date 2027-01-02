# SPDX-License-Identifier: GPL-3.0-or-later
# Every car the game knows, by number: our own (CarBodyBuilder.Style) come
# first and keep their places, then recipes from mods in the order they turned
# up. Those later numbers only mean something on this computer until the game
# closes, so whatever leaves it (saves, network messages) carries the recipe
# itself instead: see pack() and unpack(). That's also why nobody needs a mod
# installed to race against a car from it.
#
# A recipe is JSON: one of our cars and what to change. docs/MODDING.md
# describes it. Nothing here limits what a car may be, only what the body
# builder and the physics can work with at all.
class_name CarCatalog
extends RefCounted

const OURS := 16
## What one recipe may be, and how many one game will take in.
const MAX_RECIPE := 32768
const MAX_CARS := 512
const MAX_NAME := 32
const MAX_ABOUT := 160

const DECADES := [1970, 1980, 1990, 2000]
const KEYS := ["name", "monster", "base", "about", "decade", "price", "engine", "wheels", "size", "shape", "drive", "physics", "model", "comment"]
## Metres. The body builder's nose and tail need the shortest.
const SIZES := {"length": [2.6, 14.0], "width": [1.2, 3.6], "wheelbase": [1.0, 6.0], "track": [0.8, 3.0],
	"wheel_radius": [0.2, 1.0], "wheel_width": [0.1, 1.3], "lift": [-0.2, 1.2]}
## Shares of the sedan's, but for mass (kg), height, balance (m), tires, slip.
const DRIVE := {"mass": [200.0, 30000.0], "power": [0.0, 50.0], "brakes": [0.0, 40.0], "body": [0.1, 10.0], "firm": [0.2, 6.0],
	"lean": [0.0, 10.0], "height": [-1.0, 1.0], "balance": [-2.0, 2.0], "tires": [1.0, 60.0], "slip": [0.0, 10.0],
	"front_drive": [0.0, 1.0], "drag": [0.0, 10.0], "give": [0.0, 0.2],
	"final": [0.5, 20.0], "gears": [3.0, 4.0], "locked": [0.0, 1.0], "idle": [300.0, 3000.0], "redline": [2000.0, 15000.0]}
const MOST_GEARS := 8
## Metres the doors fold in past what the metal at the wheels does, both sides
## together (see CrumpleParams::door_depth).
const DOORS_GIVE := 0.3
## Set on the car as they are, after everything else (see DHVehicle).
const PHYSICS := ["grip_scale", "peak_slip_ratio", "peak_slip_angle_deg", "sliding_grip", "relaxation_length", "max_steer_deg",
	"drag_area", "converter_multiplier", "engine_brake_torque", "handbrake_torque", "front_roll_center", "rear_roll_center",
	"front_roll_steer", "rear_roll_steer", "axle_offset", "locked_differential"]
## Parts of a shape that no car of ours need have, and what they look like.
const EXTRAS := {"spacing": 0.1, "hip": 0.0, "crease": 0.0, "bulge": 0.0, "fender": 0.0, "tail_taper": 0.0, "nose_lean": 0.0, "bow": 0.0,
	"line": 0.7, "trim": 0.0, "trunk": true, "scoop": false, "ducktail": false, "vent": false, "guards": false, "high_lamp": false,
	"brightwork": false, "cab_over": false, "vinyl": false, "tail_band": false, "vents": "slots", "badge": "script", "mirror": "body",
	"turn": "under", "front": {"frame": "chrome", "fill": false, "corners": false, "fog": false, "split": false, "emblem": "bar", "turn": "under"},
	"lamp_wrap": [0.3, 0.2, -0.06, 0.06, 0.3], "tail_wrap": [0.3, 0.2, -0.06, 0.06, 0.3]}
const EXTRA_CABIN := {"rack": false, "pillar": 0.05, "quarter": 0.2, "rear_margin": 0.12, "crown": 0.03, "half_width": 0.9, "bow": 0.1, "rear_bow": 0.1}
const EXTRA_BUMPER := {"strip": false, "plastic": false, "cover": false, "rub": false, "bare": false, "grey": 0.3}

## The recipes, in order; the first is car number OURS.
static var _mods: Array[Dictionary] = []
static var _numbers := {}  # id and recipe -> number


static func count() -> int:
	return OURS + _mods.size()


static func is_ours(style: int) -> bool:
	return style < OURS


## The recipe behind a car, or {} if it's one of ours (or no car at all):
## {id, text, name, about, profile, spec, size, physics, wheels, engine, price, model, listed}.
static func recipe(style: int) -> Dictionary:
	return _mods[style - OURS] if style >= OURS and style < count() else {}


## The cars to pick from: ours, and those of the mods that are on. Monster
## trucks aren't cars: ask for monsters().
static func choices() -> Array[int]:
	var list: Array[int] = []
	for style in count():
		if is_ours(style) or (recipe(style).listed and not recipe(style).monster):
			list.append(style)
	return list


## The monster trucks to pick from, ours first.
static func monsters() -> Array[int]:
	var list := MonsterTruck.ours().duplicate()
	for style in range(OURS, count()):
		if recipe(style).monster and recipe(style).listed and not list.has(style):
			list.append(style)
	return list


## Whether it's a truck on tires as tall as a car. Ordinary events have none.
static func is_monster(style: int) -> bool:
	return recipe(style).get("monster", false)


## What somebody who picked `style` drives where only monster trucks run
## (`only`), or where they don't at all: a truck becomes the car it's made from,
## a car one of our trucks, going by `seat` so that not everybody gets the same.
static func allowed(style: int, only: bool, too: bool, seat := 0) -> int:
	if only and not is_monster(style):
		return MonsterTruck.ours()[posmod(seat, MonsterTruck.ours().size())]
	return base_of(style) if is_monster(style) and not only and not too else style


## A name for messages and saves: "sedan", "rusty-county/hearse".
static func id_of(style: int) -> String:
	return str(CarBodyBuilder.STYLE_NAMES[clampi(style, 0, OURS - 1)]).to_lower() if is_ours(style) else str(recipe(style).get("id", "sedan"))


## The car on offer under a name, or -1.
static func find(id: String) -> int:
	for style in choices() + monsters():
		if id_of(style) == id:
			return style
	return -1


## Clears the list to pick from, before the mods are read again. Cars already
## in use stay known.
static func unlist() -> void:
	for car in _mods:
		car.listed = false


## Takes a recipe in. Returns its number, or -1 with the reasons in `problems`.
static func admit(id: String, text: String, problems := PackedStringArray(), listed := false) -> int:
	var key := "%s\n%s" % [id, text.sha256_text()]
	if _numbers.has(key):
		if listed:
			recipe(_numbers[key]).listed = true
		return _numbers[key]
	if text.length() > MAX_RECIPE:
		problems.append("the file is too long")
		return -1
	if count() >= MAX_CARS:
		problems.append("there are too many cars already")
		return -1
	var json := JSON.new()
	if json.parse(text) != OK:
		problems.append("line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		return -1
	var car := read(json.data, problems)
	if car.is_empty():
		return -1
	car.merge({"id": id, "text": text, "listed": listed})
	_mods.append(car)
	_numbers[key] = count() - 1
	return count() - 1


# --- Leaving this computer, and coming in --------------------------------------

## A copy of `look` (a player's car, a save's) that makes sense anywhere.
static func pack(look: Dictionary) -> Dictionary:
	var out := look.duplicate()
	var car := recipe(int(look.get("style", 0)))
	if not car.is_empty():
		out.style = 0
		out.car = {"id": car.id, "recipe": car.text}
	if look.has("accessories"):
		out.accessories = AccessoryCatalog.pack(look.accessories)
	if look.has("job"):
		out.job = PaintCatalog.pack(look.job)
	if look.has("horn"):
		out.horn = HornCatalog.pack(look.horn)
	return out


## The number here of a car packed anywhere, from untrusted data. One that
## can't be built becomes a sedan.
static func unpack_style(from: Dictionary) -> int:
	var car = from.get("car")
	if typeof(car) == TYPE_DICTIONARY and typeof(car.get("id")) == TYPE_STRING and typeof(car.get("recipe")) == TYPE_STRING \
			and car.id.length() <= 80 and car.recipe.length() <= MAX_RECIPE:
		return maxi(admit(car.id, car.recipe), 0)
	var style = from.get("style")
	return clampi(int(style), 0, OURS - 1) if typeof(style) in [TYPE_INT, TYPE_FLOAT] and is_finite(style) else 0


static func unpack(from: Dictionary) -> Dictionary:
	var out := from.duplicate()
	out.style = unpack_style(from)
	out.erase("car")
	if from.has("accessories"):
		out.accessories = AccessoryCatalog.unpack(from.accessories)
	if from.has("job"):
		out.job = PaintCatalog.unpack(from.job)
	if from.has("horn"):
		out.horn = HornCatalog.unpack(from.horn)
	return out


# --- Reading a recipe -----------------------------------------------------------

## A car from parsed JSON, or {} with the reasons in `problems`.
static func read(raw, problems: PackedStringArray) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		problems.append("the file must hold one { ... }")
		return {}
	_known(raw, KEYS, "", problems)
	var ours := Array(CarBodyBuilder.STYLE_NAMES).map(func(n): return n.to_lower())
	var base := ours.find(str(raw.get("base", "sedan")).to_lower())
	if base < 0:
		problems.append("\"base\" must be one of: %s" % ", ".join(ours))
		return {}
	var was := CarBodyBuilder.profile(base)
	var p := was.duplicate(true)
	var size := _numbers_in(raw, "size", SIZES, problems)
	resize(p, size)
	_overlay(p, _section(raw, "shape", problems), EXTRAS, "shape", problems)
	var decade = raw.get("decade", was.era)
	if typeof(decade) not in [TYPE_INT, TYPE_FLOAT] or decade < 1900 or decade > 2100:
		problems.append("\"decade\" must be a year, like 1970")
	else:
		# The nearest one we know how to build and age.
		p.era = clampi(int(decade) / 10 * 10, DECADES[0], DECADES[-1])
	if typeof(raw.get("shape")) == TYPE_DICTIONARY:
		p.cabin.half_width = minf(p.cabin.half_width, p.half_width - 0.02)
	for lamps in [["lights", "lamp_wrap"], ["tail", "tail_wrap"]]:
		if p.get(lamps[0]) == "wrap" and not p.has(lamps[1]):
			p[lamps[1]] = EXTRAS[lamps[1]].duplicate()
	_check_shape(p, problems)
	var spec: Dictionary = CarSpecs.SPECS[base].duplicate()
	spec.merge(_drive_in(raw, problems), true)
	if spec.redline < 2.0 * spec.idle:
		problems.append("\"drive.redline\" must be at least twice the idle, %.0f" % spec.idle)
	var about = raw.get("about", spec.about)
	spec.about = _text(about, MAX_ABOUT)
	var title := _text(raw.get("name", ""), MAX_NAME)
	if title.is_empty():
		problems.append("the car needs a \"name\"")
	var price = raw.get("price", Career.PRICES[base])
	if typeof(price) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(price) or price < 5 or price > 1e9:
		problems.append("\"price\" must be a number of dollars, 5 or more")
		price = 5
	var engine = raw.get("engine", "")
	if typeof(engine) != TYPE_STRING or (engine != "" and not CarAudio.VOICES.has(engine)):
		problems.append("\"engine\" must be one of: %s" % ", ".join(CarAudio.VOICES.keys()))
	var wheels = raw.get("wheels", null)
	var look: Vector2 = CarBodyBuilder.WHEEL_LOOKS[base]
	if wheels != null:
		if typeof(wheels) != TYPE_STRING or not CarBodyBuilder.WHEEL_KINDS.has(wheels):
			problems.append("\"wheels\" must be one of: %s" % ", ".join(CarBodyBuilder.WHEEL_KINDS))
		else:
			look = Vector2(CarBodyBuilder.WHEEL_KINDS.find(wheels), 0.0)
	# What the recipe doesn't say follows from the length and width.
	var ours_size: Dictionary = CarBodyBuilder.SIZES[base]
	for key in ["wheelbase", "track", "wheel_radius"]:
		if not size.has(key):
			var share: float = {"wheelbase": p.length / was.length, "track": p.half_width / was.half_width}.get(key, 1.0)
			size[key] = clampf(ours_size[key] * share, SIZES[key][0], SIZES[key][1])
	if typeof(raw.get("monster", false)) != TYPE_BOOL:
		problems.append("\"monster\" must be true or false")
	var physics := _physics(_section(raw, "physics", problems), problems)
	if raw.has("model") and ModModels.tidy(raw.model) == "":
		problems.append("\"model\" must be the name of a .glb file beside this one")
	if not problems.is_empty():
		return {}
	return {"name": title, "model": raw.get("model", ""), "about": spec.about, "decade": int(decade) / 10 * 10, "profile": p, "spec": spec, "size": size, "physics": physics,
		"wheels": look, "engine": engine, "price": int(price), "base": base,
		"monster": raw.get("monster", false)}


## Stretches one of our shapes to a new length and width.
static func resize(p: Dictionary, size: Dictionary) -> void:
	if size.has("length"):
		var share: float = size.length / p.length
		p.length = size.length
		for curve in ["top", "bottom"]:
			for point in p[curve]:
				point[0] *= share
		p.cabin.length *= share
		for slope in ["front_rake", "rear_rake"]:  # a longer cab doesn't need flatter glass
			p.cabin[slope] *= minf(share, 1.0)
		p.cabin.z *= share
	if size.has("width"):
		var share: float = size.width * 0.5 / p.half_width
		p.half_width = size.width * 0.5
		p.cabin.half_width *= share


## Lays `over` on `p`. What's there says what kind of value belongs.
static func _overlay(p: Dictionary, over: Dictionary, extras: Dictionary, where: String, problems: PackedStringArray) -> void:
	for key in over:
		var at := "%s.%s" % [where, key]
		if key == "era" or not (p.has(key) or extras.has(key)):
			problems.append("\"%s\" isn't something a car has" % at)
			continue
		var like = p[key] if p.has(key) else extras[key]
		var value = over[key]
		if typeof(like) == TYPE_DICTIONARY:
			if typeof(value) != TYPE_DICTIONARY:
				problems.append("\"%s\" must be { ... }" % at)
				continue
			var inner: Dictionary = p.get(key, {}).duplicate(true)
			_overlay(inner, value, {"cabin": EXTRA_CABIN, "bumper": EXTRA_BUMPER, "front": EXTRAS.front}.get(key, {}), at, problems)
			p[key] = inner
		elif typeof(like) in [TYPE_INT, TYPE_FLOAT]:
			if _is_measure(value):
				p[key] = float(value)
			else:
				problems.append("\"%s\" must be a number" % at)
		elif typeof(like) == TYPE_ARRAY:
			var ok: bool = typeof(value) == TYPE_ARRAY and value.size() <= 64
			if ok and typeof(like[0]) == TYPE_ARRAY:
				ok = value.size() >= 2 and value.all(func(point): return typeof(point) == TYPE_ARRAY and point.size() == 2 and point.all(_is_measure))
				for i in range(1, value.size() if ok else 0):
					ok = ok and value[i][0] > value[i - 1][0]
				if not ok:
					problems.append("\"%s\" must be points [along, up], front to back" % at)
			elif ok:
				ok = value.size() == like.size() and value.all(_is_measure)
				if not ok:
					problems.append("\"%s\" must be %d numbers" % [at, like.size()])
			else:
				problems.append("\"%s\" must be a list" % at)
			if ok:
				p[key] = value.duplicate(true)
		elif typeof(value) == typeof(like):
			p[key] = value
		else:
			problems.append("\"%s\" must be %s" % [at, "true or false" if typeof(like) == TYPE_BOOL else "text"])


static func _is_measure(value) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and absf(value) < 100.0


## What the body builder can't do without.
static func _check_shape(p: Dictionary, problems: PackedStringArray) -> void:
	var c: Dictionary = p.cabin
	for rule: Array in [
			[p.length, SIZES.length, "shape.length"], [p.half_width * 2.0, SIZES.width, "the width"], [p.get("spacing", 0.1), [0.04, 0.5], "shape.spacing"],
			[p.plan_radius, [0.01, 0.6], "shape.plan_radius"], [p.shoulder, [0.005, 0.4], "shape.shoulder"],
			[c.length, [0.8, p.length], "shape.cabin.length"], [c.height, [0.2, 4.0], "shape.cabin.height"],
			[c.half_width, [0.4, p.half_width], "shape.cabin.half_width"], [c.roof_inset, [0.0, c.half_width - 0.2], "shape.cabin.roof_inset"],
			[c.front_rake + c.rear_rake, [0.0, c.length - 0.3], "the cabin's two rakes together"],
			[absf(c.z) + c.length * 0.5, [0.0, p.length * 0.5 + 0.2], "how far the cabin reaches from the middle"]]:
		if rule[0] < rule[1][0] - 0.001 or rule[0] > rule[1][1] + 0.001:
			problems.append("%s is %.2f; it has to be from %.2f to %.2f" % [rule[2], rule[0], rule[1][0], rule[1][1]])
	for i in 9:
		var z := lerpf(-0.5, 0.5, i / 8.0) * float(p.length)
		if CarShape._curve(p.top, z) - CarShape._curve(p.bottom, z) < 0.15:
			problems.append("the top is on the bottom %.1f m from the middle" % z)
			return


static func _physics(from: Dictionary, problems: PackedStringArray) -> Dictionary:
	var out := {}
	if from.is_empty():
		return out
	_known(from, PHYSICS, "physics.", problems)
	var car := DHVehicle.new()
	for key in PHYSICS:
		if not from.has(key):
			continue
		var value = from[key]
		if typeof(car.get(key)) == TYPE_BOOL:
			if typeof(value) != TYPE_BOOL:
				problems.append("\"physics.%s\" must be true or false" % key)
				continue
		elif typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value):
			problems.append("\"physics.%s\" must be a number" % key)
			continue
		else:
			# The car knows what it can work with: one it turns down stays put.
			var before: float = car.get(key)
			car.set(key, value)
			if not is_equal_approx(car.get(key), value) and not is_equal_approx(before, value):
				problems.append("\"physics.%s\" can't be %s" % [key, value])
				continue
		out[key] = value
	car.free()
	return out


static func _section(raw: Dictionary, key: String, problems: PackedStringArray) -> Dictionary:
	var found = raw.get(key, {})
	if typeof(found) == TYPE_DICTIONARY:
		return found
	problems.append("\"%s\" must be { ... }" % key)
	return {}


static func _numbers_in(raw: Dictionary, key: String, ranges: Dictionary, problems: PackedStringArray) -> Dictionary:
	var out := {}
	var from := _section(raw, key, problems)
	_known(from, ranges.keys(), key + ".", problems)
	for part in ranges:
		if not from.has(part):
			continue
		var value = from[part]
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not (value >= ranges[part][0] and value <= ranges[part][1]):
			problems.append("\"%s.%s\" must be a number from %s to %s" % [key, part, ranges[part][0], ranges[part][1]])
		else:
			out[part] = float(value)
	return out


## The numbers of `drive`, and its gears as `ratios` whichever way they're given.
static func _drive_in(raw: Dictionary, problems: PackedStringArray) -> Dictionary:
	var section := _section(raw, "drive", problems).duplicate()
	var ratios = section.get("ratios")
	section.erase("ratios")
	var out := _numbers_in({"drive": section}, "drive", DRIVE, problems)
	if out.has("gears"):
		out.ratios = CarSpecs.GEARS[clampi(int(out.gears), 3, 4)]
		out.erase("gears")
	if ratios == null:
		return out
	var good: bool = typeof(ratios) == TYPE_ARRAY and ratios.size() >= 1 and ratios.size() <= MOST_GEARS
	var last := 20.001
	for ratio in (ratios if good else []):
		good = good and typeof(ratio) in [TYPE_INT, TYPE_FLOAT] and ratio >= 0.2 and ratio < last - 0.001
		last = ratio if good else 0.0
	if good:
		out.ratios = ratios.map(func(ratio): return float(ratio))
	else:
		problems.append("\"drive.ratios\" must be 1 to %d gears, each lower than the last, from 20 to 0.2" % MOST_GEARS)
	return out


static func _known(from: Dictionary, keys: Array, where: String, problems: PackedStringArray) -> void:
	for key in from:
		if not keys.has(key):
			problems.append("\"%s%s\" isn't something a car has" % [where, str(key).left(40)])


static func _text(value, longest: int) -> String:
	return Net.sanitize_chat(str(value)).left(longest).strip_edges() if typeof(value) == TYPE_STRING else ""


# --- On the car -----------------------------------------------------------------

## Fits a car's collision shapes, wheels and metal to its recipe. Call before
## CarSpecs.apply().
static func fit(car: DHVehicle, style: int) -> void:
	var size := size_of(style)
	var p := CarBodyBuilder.profile(style)
	var drawn := CarBodyBuilder.drawn_cabin(base_of(style))
	# The crushable metal starts just inside the paint.
	var width := 2.0 * float(p.half_width) / 0.99
	var length := 5.4 * float(p.length) / 5.44
	car.wheelbase = size.wheelbase
	car.track_width = size.track
	car.wheel_radius = size.wheel_radius
	car.mount_height -= size.get("lift", 0.0)
	if is_ours(style):  # a recipe's are weighed in tune()
		car.wheel_inertia *= pow(car.wheel_radius / 0.36, 3.0)
	car.body_size = Vector2(width, length)
	# Turning a longer or wider body takes more, for the same weight.
	var l2 := length * length / (5.4 * 5.4)
	var w2 := width * width / 4.0
	car.inertia *= Vector3(l2, lerpf(w2, l2, 0.88), w2)
	# The rigid core is what's left inside the crushable metal. At the axles it's
	# as wide as the wheels stand, or against a wall they'd end up inside it.
	# Between them only the doors are in the way.
	var core := maxf(maxf(width - 0.4, minf(car.track_width, width - 0.1)), 0.6)
	var waist := maxf(core - DOORS_GIVE, 0.4) if car.get_node_or_null(^"FrontCollider") != null else core
	var core_length := maxf(length - 1.2, 1.0)
	var doors := clampf(car.wheelbase * 0.5 - car.wheel_radius - 0.08, 0.1, core_length * 0.5 - 0.1)
	for side: float in [-1.0, 1.0]:
		var end := car.get_node_or_null(^"FrontCollider" if side < 0.0 else ^"RearCollider") as CollisionShape3D
		if end != null:
			var box := (end.shape as BoxShape3D).duplicate() as BoxShape3D
			box.size = Vector3(core, box.size.y, core_length * 0.5 - doors)
			end.shape = box
			end.position.z = side * (core_length * 0.5 + doors) * 0.5
	var lower := car.get_node_or_null(^"LowerCollider") as CollisionShape3D
	if lower != null:
		var box := (lower.shape as BoxShape3D).duplicate() as BoxShape3D
		box.size = Vector3(waist, box.size.y, core_length)
		lower.shape = box
	if is_monster(style):
		MonsterTruck.fit(car)
	var upper := car.get_node_or_null(^"CabinCollider") as CollisionShape3D
	if upper != null:
		var box := (upper.shape as BoxShape3D).duplicate() as BoxShape3D
		var taller := maxf(p.cabin.height - drawn.height, 0.15 - box.size.y)
		box.size = Vector3(waist, box.size.y + taller, maxf(box.size.z * p.cabin.length / drawn.length, 0.5))
		upper.shape = box
		upper.position += Vector3(0.0, taller * 0.5, p.cabin.z - drawn.z)
	for wheel in CarBodyBuilder.WHEEL_NAMES:
		var tire := car.get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire != null and tire.mesh is CylinderMesh:
			var round_one := (tire.mesh as CylinderMesh).duplicate() as CylinderMesh
			round_one.top_radius = car.wheel_radius
			round_one.bottom_radius = car.wheel_radius
			round_one.height = size.get("wheel_width", round_one.height * car.wheel_radius / 0.36)
			tire.mesh = round_one


## The last word, after CarSpecs.apply().
static func tune(car: DHVehicle, style: int) -> void:
	var made := recipe(style)
	if made.is_empty():
		return
	if made.monster:
		MonsterTruck.tune(car, made.size)
	for key in made.physics:
		car.set(key, made.physics[key])
	if made.monster:
		return
	# Big wheels under a heavy car are heavy too. Were they not, one tick's
	# worth of grip would spin them the other way, and they'd never pull.
	car.wheel_inertia *= pow(car.wheel_radius / 0.36, 2.0) * maxf(car.mass / 1900.0, 0.5) * maxf(car.grip_scale, 1.0)


## How much higher than the sedan it sits, metres: on bigger wheels, lifted.
static func stands_higher(style: int) -> float:
	var size := size_of(style)
	return size.wheel_radius - 0.36 + size.get("lift", 0.0)


## Bumper to bumper, metres.
static func length_of(style: int) -> float:
	return float(recipe(style).profile.length) if not is_ours(style) else float(size_of(style).length)


## {wheelbase, track, wheel_radius, and perhaps wheel_width, lift}, metres.
static func size_of(style: int) -> Dictionary:
	var made := recipe(style)
	return CarBodyBuilder.SIZES.get(style, CarBodyBuilder.SIZES[CarBodyBuilder.Style.SEDAN]) if made.is_empty() else made.size


## Which of our cars it's made from: itself, if it's one of ours.
static func base_of(style: int) -> int:
	return recipe(style).get("base", style if is_ours(style) and style >= 0 else 0)
