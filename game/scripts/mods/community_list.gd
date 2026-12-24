# SPDX-License-Identifier: GPL-3.0-or-later
# Makes the list of community mods that ModLibrary reads. For
# scripts/build-community-list.gd; the game itself never runs it.
extends Node


## Packs `folder`/src/* into `folder`. Returns what's wrong, if anything; then
## the list isn't touched.
func build(folder: String) -> PackedStringArray:
	var problems := PackedStringArray()
	var was := Mods.folder
	Mods.folder = folder.path_join("src")
	Mods.refresh([])
	var list := []
	for mod in Mods.found:
		for problem in mod.problems:
			problems.append("%s: %s" % [mod.id, problem])
		if mod.path.get_file() != mod.id or not DirAccess.dir_exists_absolute(mod.path):
			problems.append("%s: it has to be a folder with a name in small letters, digits and dashes" % mod.path.get_file())
		if not FileAccess.file_exists(mod.path.path_join("mod.json")) or mod.author == "" or mod.version == "":
			problems.append("%s: mod.json needs a name, version and author" % mod.id)
		var files := ModParcel.contents(mod.path)
		var zip := folder.path_join(mod.id + ".zip")
		# Packing puts the time in, so one that's still the same stays.
		if not FileAccess.file_exists(zip) or ModParcel.mark(ModParcel.contents(zip)) != ModParcel.mark(files):
			if ModParcel.pack(files, zip) != OK:
				problems.append("%s: couldn't be packed" % mod.id)
				continue
		var sha256 := FileAccess.get_sha256(zip)
		var wrong := ModParcel.check(zip, sha256)
		var offer := ModParcel.clean_offer(mod.merged({"sha256": sha256, "mark": ModParcel.mark(files), "size": FileAccess.get_file_as_bytes(zip).size()}))
		if wrong != "" or offer.is_empty():
			problems.append("%s: %s" % [mod.id, wrong if wrong != "" else "it's bigger than %s" % ModParcel.size_text(ModParcel.MAX_PARCEL)])
			continue
		list.append(offer)
	Mods.folder = was
	if problems.is_empty():
		FileAccess.open(folder.path_join("index.json"), FileAccess.WRITE).store_string(JSON.stringify({"format": ModLibrary.FORMAT, "mods": list}, "\t") + "\n")
	return problems
