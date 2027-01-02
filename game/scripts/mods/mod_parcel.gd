# SPDX-License-Identifier: GPL-3.0-or-later
# A mod wrapped up to be handed on: a .zip of just the files the game has a
# use for. Nothing else that lies in somebody's mod folder is ever sent, and a
# parcel with anything else in it isn't let in.
class_name ModParcel
extends RefCounted

const MAX_PARCEL := 32 << 20
const MAX_UNPACKED := 128 << 20
const MAX_FILES := 600
const ENDINGS := ["json", "glb", "png", "jpg", "jpeg", "wav"]
## Where a mod goes that makes way for another version of itself. Names with a
## dot in front aren't read as mods.
const REPLACED := ".replaced"

static var _parcels := 0


## Everything of the mod at `path` that the game uses: name -> bytes.
static func contents(path: String) -> Dictionary:
	var files := {}
	var texts := Mods._files_of(path, PackedStringArray())
	for name: String in texts:
		files[name] = str(texts[name]).to_utf8_buffer()
	for name: String in texts:
		var kind := name.get_slice("/", 0)
		var json := JSON.new()
		if name == "mod.json" or json.parse(texts[name]) != OK or typeof(json.data) != TYPE_DICTIONARY:
			continue
		for file in _beside(kind, json.data):
			var where := Mods._beside(path, kind, file)
			var bytes := ModModels._bytes(where[0], where[1])
			if not bytes.is_empty():
				files[kind.path_join(file)] = bytes
	return files


## The models, pictures and sounds a recipe names.
static func _beside(kind: String, recipe: Dictionary) -> Array:
	var files := []
	if kind in ["cars", "accessories"]:
		files.append(ModModels.tidy(recipe.get("model")))
	elif kind == "paint" and typeof(recipe.get("parts")) == TYPE_ARRAY:
		for part in recipe.parts:
			if typeof(part) == TYPE_DICTIONARY:
				files.append(ModModels.tidy(part.get("file"), ["png", "jpg", "jpeg"]))
	elif kind == "horns":
		files.append(ModModels.tidy(recipe.get("file"), ["wav"]))
	return files.filter(func(file): return file != "")


## The same for the same contents, however they're packed.
static func mark(files: Dictionary) -> String:
	var names := files.keys()
	names.sort()
	var hash_all := HashingContext.new()
	hash_all.start(HashingContext.HASH_SHA256)
	for name: String in names:
		hash_all.update(("%s\n%d\n" % [name, files[name].size()]).to_utf8_buffer())
		if not files[name].is_empty():
			hash_all.update(files[name])
	return hash_all.finish().hex_encode()


static func pack(files: Dictionary, to: String) -> Error:
	var zip := ZIPPacker.new()
	var error := zip.open(to)
	if error != OK:
		return error
	for name: String in files:
		for step: Callable in [zip.start_file.bind(name), zip.write_file.bind(files[name]), zip.close_file]:
			error = step.call()
			if error != OK:
				zip.close()
				return error
	return zip.close()


## What's wrong with a parcel that came in, or "". `sha256` is what was
## promised.
static func check(path: String, sha256: String) -> String:
	if FileAccess.get_sha256(path) != sha256:
		return "it arrived damaged; try again"
	var sizes := Mods.zip_sizes(path)
	if sizes.is_empty():
		return "it can't be read"
	var total := 0
	for name: String in sizes:
		var kind := name.get_slice("/", 0)
		var fine: bool = name == "mod.json" or (sizes[name] == 0 and name.trim_suffix("/") in Mods.KINDS) or (name.count("/") == 1 and kind in Mods.KINDS and name.get_file().is_valid_filename() and name.get_extension().to_lower() in ENDINGS)
		if not fine:
			return "it has files in it that don't belong in a mod"
		total += sizes[name]
	if total > MAX_UNPACKED or sizes.size() > MAX_FILES:
		return "it's too big"
	return ""


## Puts a checked parcel in the mods folder. A mod there with the same id is
## put aside, not deleted: it may be the player's own work.
static func install(parcel: String, id: String) -> Error:
	if id != Mods.tidy_id(id):
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(Mods.folder)
	# Copied first, so that a full disk leaves everything as it was.
	var fresh := Mods.folder.path_join(".%s.new" % id)
	var error := DirAccess.copy_absolute(parcel, fresh)
	for path in paths_of(id):
		if error == OK:
			error = put_aside(path, REPLACED)
	if error == OK:
		error = DirAccess.rename_absolute(fresh, Mods.folder.path_join(id + ".zip"))
	if error != OK:
		DirAccess.remove_absolute(fresh)
	return error


## The folders and files in the mods folder that go by this id.
static func paths_of(id: String) -> PackedStringArray:
	var paths := PackedStringArray()
	for name in DirAccess.get_directories_at(Mods.folder):
		if not name.begins_with(".") and Mods.tidy_id(name) == id:
			paths.append(Mods.folder.path_join(name))
	for name in DirAccess.get_files_at(Mods.folder):
		if not name.begins_with(".") and name.get_extension().to_lower() in ["zip", "json"] and Mods.tidy_id(name.get_basename()) == id:
			paths.append(Mods.folder.path_join(name))
	return paths


static func put_aside(path: String, where: String) -> Error:
	var to := Mods.folder.path_join(where)
	DirAccess.make_dir_recursive_absolute(to)
	var name := "%d %s" % [int(Time.get_unix_time_from_system()), path.get_file()]
	var n := 2
	while DirAccess.dir_exists_absolute(to.path_join(name)) or FileAccess.file_exists(to.path_join(name)):
		name = "%d-%d %s" % [int(Time.get_unix_time_from_system()), n, path.get_file()]
		n += 1
	return DirAccess.rename_absolute(path, to.path_join(name))


static func temp_path() -> String:
	_parcels += 1
	return "user://parcel_%d_%d.zip" % [OS.get_process_id(), _parcels]


## How an offered mod compares with what's in the mods folder: "new", "have",
## "off" (have it, switched off) or "other" (another version of it).
static func compare(id: String, its_mark: String) -> String:
	for mod in Mods.found:
		if mod.id == id:
			if mark(contents(mod.path)) != its_mark:
				return "other"
			return "have" if mod.on else "off"
	return "new"


## An offer from another computer, cleaned: {id, name, version, author, about,
## size, sha256, mark}, or {} if there's no sense in it.
static func clean_offer(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	for key in ["id", "sha256", "mark"]:
		if typeof(raw.get(key)) != TYPE_STRING or raw[key].length() > 64:
			return {}
	var size = raw.get("size")
	if raw.id == "" or raw.id != Mods.tidy_id(raw.id) or not _is_hash(raw.sha256) or not _is_hash(raw.mark) \
			or not typeof(size) in [TYPE_INT, TYPE_FLOAT] or not is_finite(size) or size < 1 or size > MAX_PARCEL:
		return {}
	var offer := {"id": raw.id, "sha256": raw.sha256, "mark": raw.mark, "size": int(size)}
	for key in ["name", "version", "author", "about"]:
		var said = raw.get(key, "")
		offer[key] = CarCatalog._text(said, 160 if key == "about" else 40) if typeof(said) == TYPE_STRING else ""
	if offer.name == "":
		offer.name = offer.id
	return offer


static func _is_hash(text: String) -> bool:
	return text.length() == 64 and text == text.to_lower() and text.is_valid_hex_number()


static func size_text(bytes: int) -> String:
	return "%.1f MB" % (bytes / 1048576.0) if bytes >= 104858 else "%d KB" % maxi(1, roundi(bytes / 1024.0))
