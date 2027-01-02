# SPDX-License-Identifier: GPL-3.0-or-later
# Finds the player's mods in user://mods and puts their cars, tracks
# accessories, paint jobs and horns in the catalogs. A mod is a folder or a .zip holding
# cars/*.json, tracks/*.json, accessories/*.json, paint/*.json, horns/*.json and, if it likes, a mod.json with its name; one
# car's or track's .json alone will do too. A .glb beside a car or an accessory
# is its model (ModModels).
#
# Mods are only ever read as data. Nothing here may use load(),
# ResourceLoader or load_resource_pack() on a mod's files: Godot's own
# formats can carry scripts, and there is nothing to hold those back.
class_name Mods
extends RefCounted

const KINDS := ["cars", "tracks", "accessories", "paint", "horns"]
const EXAMPLE := "res://assets/mods/example"
const MAX_MODS := 200
const MAX_FILES := 256
const MAX_ZIP := 64 << 20

static var folder := "user://mods"
## What was found, by name: {id, path, name, version, author, about, on, cars, tracks, accessories, paint, horns, problems}.
static var found: Array[Dictionary] = []


## Reads the mods folder again. `off` lists the ids of mods not to use.
static func refresh(off: Array) -> void:
	found.clear()
	CarCatalog.unlist()
	TrackCatalog.unlist()
	AccessoryCatalog.unlist()
	PaintCatalog.unlist()
	HornCatalog.unlist()
	ModModels.clear()
	PaintSheet.clear()
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	var names := Array(dir.get_directories())
	names.append_array(Array(dir.get_files()).filter(func(n): return n.get_extension().to_lower() in ["zip", "json"]))
	names.sort()
	for name: String in names.slice(0, MAX_MODS):
		if not name.begins_with("."):
			found.append(_read_mod(folder.path_join(name), off))


static func open_folder() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	OS.shell_open(ProjectSettings.globalize_path(folder))


## Puts our example mod in the folder, to try and to learn from. Never writes
## over anything.
static func add_example() -> Error:
	var to := folder.path_join("example")
	if DirAccess.dir_exists_absolute(to):
		return ERR_ALREADY_EXISTS
	var files := ["mod.json"]
	for kind in KINDS:
		var error := DirAccess.make_dir_recursive_absolute(to.path_join(kind))
		if error != OK:
			return error
		# Not ResourceLoader's list: in an exported game that leaves out the models.
		for name in DirAccess.get_files_at(EXAMPLE.path_join(kind)):
			if name.get_extension() in ["json", "glb", "png", "wav"]:
				files.append(kind.path_join(name))
	for file: String in files:
		var out := FileAccess.open(to.path_join(file), FileAccess.WRITE)
		if out == null:
			return FileAccess.get_open_error()
		out.store_buffer(FileAccess.get_file_as_bytes(EXAMPLE.path_join(file)))
	return OK


## Takes a mod out of the folder: to the trash, or put aside if this computer
## has none.
static func remove(mod: Dictionary) -> Error:
	if DisplayServer.get_name() != "headless" and OS.move_to_trash(ProjectSettings.globalize_path(mod.path)) == OK:
		return OK
	return ModParcel.put_aside(mod.path, ".removed")


static func _read_mod(path: String, off: Array) -> Dictionary:
	var id := tidy_id(path.get_file().get_basename() if not DirAccess.dir_exists_absolute(path) else path.get_file())
	var mod := {"id": id, "path": path, "name": id, "version": "", "author": "", "about": "", "on": not off.has(id), "cars": [], "tracks": [], "accessories": [], "paint": [], "horns": [], "problems": PackedStringArray()}
	if found.any(func(other): return other.id == id):
		mod.problems.append("another mod is already called %s" % id)
		return mod
	var files := _files_of(path, mod.problems)
	if files.has("mod.json"):
		var json := JSON.new()
		if json.parse(files["mod.json"]) != OK:
			mod.problems.append("mod.json, line %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
		elif typeof(json.data) == TYPE_DICTIONARY:
			for key in ["name", "version", "author", "about"]:
				var said := CarCatalog._text(str(json.data.get(key, "")), 160 if key == "about" else 40)
				if not said.is_empty():
					mod[key] = said
	var parts := files.keys().filter(func(file): return file != "mod.json")
	parts.sort()
	for file: String in parts:
		var problems := PackedStringArray()
		var name := tidy_id(file.get_file().get_basename())
		var full := id if parts.size() == 1 and name == id else "%s/%s" % [id, name]
		var kind := file.get_slice("/", 0)
		var number := -1
		match kind:
			"tracks":
				number = TrackCatalog.admit(full, files[file], problems, mod.on)
			"accessories":
				number = AccessoryCatalog.admit(full, files[file], problems, mod.on)
			"paint":
				number = PaintCatalog.admit(full, files[file], problems, mod.on)
			"horns":
				number = HornCatalog.admit(full, files[file], problems, mod.on)
			_:
				number = CarCatalog.admit(full, files[file], problems, mod.on)
		if number >= 0:
			mod[kind].append(number)
			var recipe: Dictionary = {"cars": CarCatalog, "tracks": TrackCatalog, "accessories": AccessoryCatalog, "paint": PaintCatalog, "horns": HornCatalog}[kind].recipe(number)
			if mod.on and recipe.get("model", "") != "":
				var beside := _beside(path, kind, recipe.model)
				ModModels.offer(kind, full, recipe, beside[0], beside[1], problems)
			if mod.on and kind == "horns":
				var beside := _beside(path, kind, recipe.file)
				ModModels.offer_sound(full, recipe, beside[0], beside[1], problems)
			if mod.on and kind == "paint":
				for part: Dictionary in recipe.parts:
					if part.is == "picture":
						var beside := _beside(path, kind, part.file)
						ModModels.offer_picture(full, part.file, beside[0], beside[1], problems)
		for problem in problems:
			mod.problems.append("%s: %s" % [file.get_file(), problem])
	if parts.is_empty() and mod.problems.is_empty():
		mod.problems.append("there's nothing in it (looked for .json files in cars, tracks, accessories, paint and horns)")
	return mod


## Where a mod's model is: [file, name inside it if that's a zip].
static func _beside(path: String, kind: String, model: String) -> Array:
	if DirAccess.dir_exists_absolute(path):
		return [path.path_join(kind).path_join(model), ""]
	if path.get_extension().to_lower() == "json":
		return [path.get_base_dir().path_join(model), ""]
	for name: String in zip_sizes(path):
		if name == kind.path_join(model) or name.get_slice("/", 1).path_join(name.get_slice("/", 2)) == kind.path_join(model) and name.count("/") == 2:
			return [path, name]
	return [path, kind.path_join(model)]


static func tidy_id(raw: String) -> String:
	var out := ""
	for c in raw.to_lower().left(36):
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c in ["-", "_"] else "-"
	return out if not out.is_empty() else "mod"


## The JSON files of a mod we have a use for: "mod.json", "cars/x.json",
## "tracks/x.json" and "accessories/x.json", with their text.
static func _files_of(path: String, problems: PackedStringArray) -> Dictionary:
	var files := {}
	if DirAccess.dir_exists_absolute(path):
		if FileAccess.file_exists(path.path_join("mod.json")):
			_take(files, "mod.json", FileAccess.open(path.path_join("mod.json"), FileAccess.READ), problems)
		for kind in KINDS:
			if not DirAccess.dir_exists_absolute(path.path_join(kind)):
				continue
			for name in DirAccess.get_files_at(path.path_join(kind)).slice(0, MAX_FILES):
				if name.get_extension().to_lower() == "json":
					_take(files, kind.path_join(name), FileAccess.open(path.path_join(kind).path_join(name), FileAccess.READ), problems)
	elif path.get_extension().to_lower() == "json":
		_take(files, "cars/" + path.get_file(), FileAccess.open(path, FileAccess.READ), problems)
		# Only a track has corners and only an accessory a mount; a paint job has
		# parts without one, and a horn only a file.
		for file: String in files.keys():
			var data = JSON.parse_string(files[file]) if files[file].contains("\"corners\"") or files[file].contains("\"mount\"") or files[file].contains("\"parts\"") or files[file].contains("\"file\"") else null
			if typeof(data) == TYPE_DICTIONARY and data.has("corners"):
				files = {"tracks/" + path.get_file(): files[file]}
			elif typeof(data) == TYPE_DICTIONARY and data.has("mount"):
				files = {"accessories/" + path.get_file(): files[file]}
			elif typeof(data) == TYPE_DICTIONARY and data.has("parts"):
				files = {"paint/" + path.get_file(): files[file]}
			elif typeof(data) == TYPE_DICTIONARY and data.has("file"):
				files = {"horns/" + path.get_file(): files[file]}
	else:
		_unzip(files, path, problems)
	return files


static func _take(files: Dictionary, name: String, file: FileAccess, problems: PackedStringArray) -> void:
	if file == null:
		problems.append("%s can't be opened" % name)
	elif file.get_length() > CarCatalog.MAX_RECIPE:
		problems.append("%s is too long" % name)
	else:
		files[name] = file.get_buffer(file.get_length()).get_string_from_utf8()


static func _unzip(files: Dictionary, path: String, problems: PackedStringArray) -> void:
	var sizes := zip_sizes(path)
	var zip := ZIPReader.new()
	if sizes.is_empty() or zip.open(path) != OK:
		problems.append("the zip can't be read")
		return
	for name: String in sizes:
		# People zip the folder as often as what's in it.
		var parts := name.split("/")
		if parts.size() > 1 and not parts[0] in KINDS:
			parts.remove_at(0)
		var inside := "/".join(parts)
		var wanted := inside == "mod.json" or (parts.size() == 2 and parts[0] in KINDS and inside.get_extension().to_lower() == "json")
		if not wanted or files.has(inside) or files.size() >= MAX_FILES:
			continue
		if sizes[name] > CarCatalog.MAX_RECIPE:
			problems.append("%s is too long" % inside)
			continue
		files[inside] = zip.read_file(name).get_string_from_utf8()
	zip.close()


## Unpacked size of every file in a zip, from its directory, so that a small
## zip can't unpack into something enormous. Empty if it's no zip.
static func zip_sizes(path: String) -> Dictionary:
	var sizes := {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 22 or file.get_length() > MAX_ZIP:
		return sizes
	var tail_from := maxi(0, file.get_length() - 65557)
	file.seek(tail_from)
	var tail := file.get_buffer(file.get_length() - tail_from)
	var end := tail.size() - 22
	while end >= 0 and tail.decode_u32(end) != 0x06054b50:
		end -= 1
	if end < 0:
		return sizes
	var entries := tail.decode_u16(end + 10)
	file.seek(tail.decode_u32(end + 16))
	for i in mini(entries, 4096):
		var head := file.get_buffer(46)
		if head.size() < 46 or head.decode_u32(0) != 0x02014b50:
			return {}
		sizes[file.get_buffer(head.decode_u16(28)).get_string_from_utf8()] = head.decode_u32(24)
		file.seek(file.get_position() + head.decode_u16(30) + head.decode_u16(32))
	return sizes
