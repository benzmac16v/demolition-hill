# SPDX-License-Identifier: GPL-3.0-or-later
# The .glb models that came with this player's own mods. A recipe names its
# model by file ("model": "tub.glb"), which lies beside it. Only the recipe is
# ever sent to others: anyone who hasn't the mod sees the car it's based on, or
# the accessory's own simple parts, and drives just the same.
class_name ModModels
extends RefCounted

## More than this is still fine, but the Mods page says it's heavy.
const HEAVY := {"cars": {"triangles": 40000, "materials": 10}, "accessories": {"triangles": 8000, "materials": 4}}
const HEAVY_BODY := 12000
const HEAVY_IMAGE := 2048
## A model this much longer or wider than its recipe hits things it doesn't
## seem to touch, metres.
const MISFIT := 0.35

static var _where := {}  # "cars/county/tub.glb" -> [file, name inside it if it's a zip]
static var _made := {}


static func clear() -> void:
	_where.clear()
	_made.clear()


static func key_of(kind: String, id: String, file: String) -> String:
	return "%s/%s/%s" % [kind, id.get_slice("/", 0), file]


## A name in the same folder, or "".
static func tidy(value, kinds := ["glb"]) -> String:
	return value if typeof(value) == TYPE_STRING and value.length() <= 64 and value.is_valid_filename() and value.get_extension().to_lower() in kinds else ""


## Takes note of the model of a car or an accessory, after a look at it. False
## if it's no use, and then the recipe does without.
static func offer(kind: String, id: String, recipe: Dictionary, file: String, inside: String, problems: PackedStringArray) -> bool:
	var bytes := _bytes(file, inside)
	if bytes.is_empty():
		problems.append("%s is missing" % recipe.model)
		return false
	var wrong := PackedStringArray()
	var model := Glb.read(bytes, wrong)
	if not model.is_empty() and kind == "cars" and model.body_points == 0:
		wrong.append("no object in it is called Body")
	for problem in wrong:
		problems.append("%s: %s" % [recipe.model, problem])
	if not wrong.is_empty():
		return false
	var limits: Dictionary = HEAVY[kind]
	if model.triangles > limits.triangles or model.materials > limits.materials or model.body_points > HEAVY_BODY or model.widest_image > HEAVY_IMAGE:
		problems.append("%s is heavy (%d triangles, %d materials%s): it may slow the game down" % [recipe.model, model.triangles, model.materials,
			", pictures up to %d pixels" % model.widest_image if model.widest_image > 0 else ""])
	if kind == "cars":
		var length: float = recipe.profile.length
		var width: float = recipe.profile.half_width * 2.0
		var size: Vector3 = model.bounds.size
		if absf(size.z - length) > MISFIT or absf(size.x - width) > MISFIT:
			problems.append("%s is %.1f m long and %.1f m wide, but the recipe's \"size\" makes it %.1f by %.1f" % [recipe.model, size.z, size.x, length, width])
	_where[key_of(kind, id, recipe.model)] = [file, inside]
	return true


## Takes note of the pictures a paint job uses.
static func offer_picture(id: String, name: String, file: String, inside: String, problems: PackedStringArray) -> void:
	var bytes := _bytes(file, inside)
	var size := Glb.image_size(bytes)
	if bytes.is_empty():
		problems.append("%s is missing" % name)
	elif size.x < 1 or size.y < 1 or maxi(size.x, size.y) > Glb.MAX_IMAGE:
		problems.append("%s must be a PNG or JPEG of at most %d pixels" % [name, Glb.MAX_IMAGE])
	else:
		_where[key_of("paint", id, name)] = [file, inside]


## Takes note of a horn's sound, after a look at it.
static func offer_sound(id: String, recipe: Dictionary, file: String, inside: String, problems: PackedStringArray) -> void:
	var bytes := _bytes(file, inside)
	var wrong := PackedStringArray()
	if bytes.is_empty():
		wrong.append("is missing")
	elif HornCatalog.check_sound(recipe, bytes, wrong):
		_where[key_of("horns", id, recipe.file)] = [file, inside]
	for problem in wrong:
		problems.append("%s %s" % [recipe.file, problem])


## The file of a sound that offer_sound() took, or nothing.
static func sound(id: String, file: String) -> PackedByteArray:
	var key := key_of("horns", id, file)
	return _bytes(_where[key][0], _where[key][1]) if _where.has(key) else PackedByteArray()


## A picture that offer_picture() took, or null.
static func picture(key: String) -> Image:
	if not _where.has(key):
		return null
	var bytes := _bytes(_where[key][0], _where[key][1])
	var size := Glb.image_size(bytes)
	if size.x < 1 or size.y < 1 or maxi(size.x, size.y) > Glb.MAX_IMAGE:
		return null
	var image := Image.new()
	var error := image.load_png_from_buffer(bytes) if bytes[0] == 0x89 else image.load_jpg_from_buffer(bytes)
	return image if error == OK else null


## What CarModels.extract() makes of a car's model, or {} without one here.
static func car(style: int) -> Dictionary:
	return _find("cars", CarCatalog.recipe(style))


static func accessory(number: int) -> Dictionary:
	return _find("accessories", AccessoryCatalog.recipe(number))


static func _find(kind: String, recipe: Dictionary) -> Dictionary:
	if recipe.is_empty() or recipe.model == "":
		return {}
	var key := key_of(kind, recipe.id, recipe.model)
	if not _where.has(key):
		return {}
	if not _made.has(key):
		_made[key] = {}
		# The file may have changed since it was looked at.
		var read := Glb.read(_bytes(_where[key][0], _where[key][1]), PackedStringArray())
		var scene := Glb.scene(read) if not read.is_empty() else null
		if scene != null:
			_made[key] = CarModels.extract(scene, kind == "cars")
			scene.free()
	return _made[key]


static func _bytes(file: String, inside: String) -> PackedByteArray:
	if inside == "":
		var open := FileAccess.open(file, FileAccess.READ)
		return open.get_buffer(open.get_length()) if open != null and open.get_length() <= Glb.MAX_BYTES else PackedByteArray()
	if Mods.zip_sizes(file).get(inside, Glb.MAX_BYTES + 1) > Glb.MAX_BYTES:
		return PackedByteArray()
	var zip := ZIPReader.new()
	if zip.open(file) != OK:
		return PackedByteArray()
	var bytes := zip.read_file(inside)
	zip.close()
	return bytes
