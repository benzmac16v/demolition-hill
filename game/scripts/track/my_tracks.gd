# SPDX-License-Identifier: GPL-3.0-or-later
# Where the tracks a player draws are kept: a mod of their own in the mods
# folder, so that they're picked, sent and shared like any other. Its name has
# a random end, so that one friend's never takes the place of another's.
class_name MyTracks
extends RefCounted

## What was being drawn, saved or not, for next time.
static var draft_path := "user://track_draft.json"


## The mod's folder, or "" if there's none yet.
static func folder() -> String:
	var path := Mods.folder.path_join(Settings.tracks_folder)
	return path if Settings.tracks_folder != "" and DirAccess.dir_exists_absolute(path) else ""


static func _make_folder() -> String:
	if folder() != "":
		return folder()
	if Settings.tracks_folder == "":
		Settings.tracks_folder = "%s-tracks-%04x" % [Mods.tidy_id(Net.local_name).left(20), randi() & 0xFFFF]
		if DisplayServer.get_name() != "headless":
			Settings.save()
	var path := Mods.folder.path_join(Settings.tracks_folder)
	if DirAccess.make_dir_recursive_absolute(path.path_join("tracks")) != OK:
		return ""
	var file := FileAccess.open(path.path_join("mod.json"), FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify({"name": "Tracks by %s" % Net.local_name, "author": Net.local_name, "version": "1", "format": 1}, "\t") + "\n")
	return path


static func file_of(title: String) -> String:
	return Mods.tidy_id(title) + ".json"


static func exists(title: String) -> bool:
	return folder() != "" and FileAccess.file_exists(folder().path_join("tracks").path_join(file_of(title)))


## Saves a track under its name. Returns its id in the catalog, or "".
static func save(title: String, text: String) -> String:
	var path := _make_folder()
	if path == "" or DirAccess.make_dir_recursive_absolute(path.path_join("tracks")) != OK:
		return ""
	var to := path.path_join("tracks").path_join(file_of(title))
	# In full beside it first: a full disk mustn't cost the last version.
	var file := FileAccess.open(to + ".new", FileAccess.WRITE)
	if file == null or not file.store_string(text):
		return ""
	file.close()
	if DirAccess.rename_absolute(to + ".new", to) != OK:
		return ""
	Mods.refresh(Settings.mods_off)
	return "%s/%s" % [Settings.tracks_folder, Mods.tidy_id(title)]


static func is_mine(id: String) -> bool:
	return Settings.tracks_folder != "" and id.get_slice("/", 0) == Settings.tracks_folder


## "My track", "My track 2", ...: not used yet.
static func new_name() -> String:
	var title := "My track"
	var n := 2
	while exists(title):
		title = "My track %d" % n
		n += 1
	return title
