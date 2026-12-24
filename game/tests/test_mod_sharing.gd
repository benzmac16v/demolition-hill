# SPDX-License-Identifier: GPL-3.0-or-later
# Handing mods on: what goes in a parcel, what's let in, the lobby's transfer
# and the community list.
extends "res://tests/test_base.gd"

const FOLDER := "user://test_sharing"
const PLAIN := '{"name": "Plain", "base": "coupe"}'
const DOT := '{"name": "Dot", "parts": [{"is": "picture", "file": "dot.png", "at": [2, 0.5], "size": [1, 1]}]}'


func _with_folder() -> void:
	_wipe(FOLDER)
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)


func cleanup() -> void:
	super()
	if Mods.folder == FOLDER:
		_wipe(FOLDER)
		Mods.folder = "user://mods"
		Mods.refresh([])


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	dir.include_hidden = true
	for sub in dir.get_directories():
		_wipe(path.path_join(sub))
	for file in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _write(path: String, what) -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER.path_join(path).get_base_dir())
	FileAccess.open(FOLDER.path_join(path), FileAccess.WRITE).store_buffer(what if what is PackedByteArray else str(what).to_utf8_buffer())


func _county() -> void:
	_write("county/mod.json", '{"name": "County", "version": "1"}')
	_write("county/cars/plain.json", PLAIN)
	_write("county/paint/dot.json", DOT)
	_write("county/paint/dot.png", Image.create(8, 8, false, Image.FORMAT_RGBA8).save_png_to_buffer())
	_write("county/paint/diary.txt", "private")
	_write("county/cars/run.gd", "extends Node")
	_write("county/paint/unused.png", "whatever")


func _zip(files: Dictionary) -> String:
	var path := FOLDER.path_join(".test_parcel.zip")
	DirAccess.remove_absolute(path)
	assert_true(ModParcel.pack(files, path) == OK, "can't pack")
	return path


func test_a_parcel_holds_only_what_the_game_uses() -> void:
	_with_folder()
	_county()
	var files := ModParcel.contents(FOLDER.path_join("county"))
	var names := files.keys()
	names.sort()
	assert_true(names == ["cars/plain.json", "mod.json", "paint/dot.json", "paint/dot.png"], "holds %s" % [names])
	var zip := _zip(files)
	assert_true(ModParcel.mark(ModParcel.contents(zip)) == ModParcel.mark(files), "packing changed it")
	assert_true(ModParcel.check(zip, FileAccess.get_sha256(zip)) == "", "says %s" % ModParcel.check(zip, FileAccess.get_sha256(zip)))


func test_strange_parcels_stay_out() -> void:
	_with_folder()
	for name in ["cars/run.gd", "../evil.json", "cars/../../evil.json", "cars/deep/er.json", "scenes/x.json", "project.godot", "cars/x.tscn"]:
		var zip := _zip({"cars/plain.json": PLAIN.to_utf8_buffer(), name: PLAIN.to_utf8_buffer()})
		assert_true(ModParcel.check(zip, FileAccess.get_sha256(zip)) != "", "let in %s" % name)
	var fine := _zip({"cars/plain.json": PLAIN.to_utf8_buffer()})
	assert_true(ModParcel.check(fine, "0".repeat(64)) != "", "let in with the wrong checksum")
	_write("junk.bin", "not a zip")
	assert_true(ModParcel.check(FOLDER.path_join("junk.bin"), FileAccess.get_sha256(FOLDER.path_join("junk.bin"))) != "", "junk is fine?")


func test_offers_are_cleaned() -> void:
	var good := {"id": "county", "name": "County\n", "size": 5000, "sha256": "a".repeat(64), "mark": "b".repeat(64)}
	assert_true(ModParcel.clean_offer(good).name == "County", "got %s" % ModParcel.clean_offer(good))
	for bad: Dictionary in [{"id": "../up"}, {"id": ""}, {"id": 4}, {"size": -1}, {"size": 1 << 40}, {"size": NAN}, {"size": "x"}, {"sha256": "zz"}, {"mark": null}]:
		assert_true(ModParcel.clean_offer(good.merged(bad, true)).is_empty(), "took %s" % bad)
	assert_true(ModParcel.clean_offer("x").is_empty() and ModParcel.clean_offer({}).is_empty(), "took nonsense")


func test_another_version_is_put_aside_not_lost() -> void:
	_with_folder()
	_county()
	Mods.refresh([])
	var newer := {"mod.json": '{"name": "County", "version": "2"}'.to_utf8_buffer(), "cars/plain.json": PLAIN.to_utf8_buffer()}
	assert_true(ModParcel.compare("county", ModParcel.mark(newer)) == "other" and ModParcel.compare("else", "") == "new", "compared wrong")
	assert_true(ModParcel.compare("county", ModParcel.mark(ModParcel.contents(FOLDER.path_join("county")))) == "have", "doesn't know its own")
	assert_true(ModParcel.install(_zip(newer), "county") == OK, "not installed")
	Mods.refresh([])
	assert_true(Mods.found.size() == 1 and Mods.found[0].version == "2" and Mods.found[0].problems.is_empty(), "found %s" % [Mods.found])
	var aside := DirAccess.get_directories_at(FOLDER.path_join(ModParcel.REPLACED))
	assert_true(aside.size() == 1 and FileAccess.file_exists(FOLDER.path_join(ModParcel.REPLACED).path_join(aside[0]).path_join("paint/diary.txt")), "the old one is gone: %s" % [aside])
	assert_true(ModParcel.install(_zip(newer), "../up") != OK, "installed outside the folder")


func test_the_host_offers_what_is_on() -> void:
	_with_folder()
	_county()
	_write("quiet.json", PLAIN)
	Mods.refresh(["quiet"])
	var share := ModShare.new()
	spawn(share)
	share.open()
	for i in 200:
		if share._packer == null:
			break
		await tree.process_frame
		OS.delay_msec(5)
	var list := share._list()
	assert_true(list.size() == 1 and list[0].id == "county" and not list[0].has("file") and not list[0].has("path"), "offers %s" % [list])
	var file: String = share._shelf[0].file
	assert_true(FileAccess.get_sha256(file) == list[0].sha256, "the checksum is wrong")
	share.close()
	assert_true(not FileAccess.file_exists(file), "left its parcel behind")
	Settings.share_mods = false
	share.open()
	assert_true(share._packer == null, "offers them anyway")
	Settings.share_mods = true


func test_pieces_make_a_mod() -> void:
	_with_folder()
	var files := {"mod.json": '{"name": "Far"}'.to_utf8_buffer(), "cars/plain.json": PLAIN.to_utf8_buffer(), "cars/noise.glb": Crypto.new().generate_random_bytes(50000)}
	var zip := _zip(files)
	var bytes := FileAccess.get_file_as_bytes(zip)
	var share := ModShare.new()
	spawn(share)
	var came := []
	var trouble := []
	share.arrived.connect(func(title): came.append(title))
	share.failed.connect(func(reason): trouble.append(reason))
	share._rpc_offers([{"id": "far", "name": "Far", "size": bytes.size(), "sha256": FileAccess.get_sha256(zip), "mark": ModParcel.mark(files)}, "junk"])
	assert_true(share.lacking().size() == 1, "lacks %s" % [share.offers])

	# Unasked for: nothing happens.
	share._rpc_piece(0, bytes.slice(0, ModShare.PIECE))
	assert_true(share.fetching() == "", "took what nobody asked for")

	for spoil in [true, false]:
		share._coming = {"offer": share.offers[0], "bytes": PackedByteArray()}
		var sent := bytes.duplicate()
		if spoil:
			sent[sent.size() / 2] ^= 255
		share._coming.bytes = sent
		share._take_in()
		assert_true((came.is_empty() and trouble.size() == 1) if spoil else came == ["Far"], "spoiled %s: %s, %s" % [spoil, came, trouble])
	assert_true(share.lacking().is_empty() and Mods.found.size() == 1 and Mods.found[0].cars.size() == 1, "it isn't there")


func test_the_community_list_is_in_order() -> void:
	# What's in the repository now: every mod checks out and matches its entry.
	var home := ProjectSettings.globalize_path("res://").path_join("../community").simplify_path()
	var offers := ModLibrary.read_index(FileAccess.get_file_as_string(home.path_join("index.json")))
	assert_true(offers.size() == DirAccess.get_directories_at(home.path_join("src")).size() and not offers.is_empty(), "%d listed" % offers.size())
	for offer in offers:
		var zip := home.path_join(offer.id + ".zip")
		assert_true(ModParcel.check(zip, offer.sha256) == "", "%s: %s" % [offer.id, ModParcel.check(zip, offer.sha256)])
		assert_true(ModParcel.mark(ModParcel.contents(home.path_join("src").path_join(offer.id))) == offer.mark, "%s has changed: run build-community-list.gd" % offer.id)
	for bad in ["", "[]", "{}", '{"format": 2, "mods": []}', '{"format": 1, "mods": [{"id": "../x"}]}', '{"format": 1, "mods": 5}']:
		assert_true(ModLibrary.read_index(bad).is_empty(), "read %s" % bad)


func test_removing_a_mod_asks_twice() -> void:
	_with_folder()
	_county()
	Mods.refresh([])
	var page := ModsPage.new()
	spawn(page)
	page.show_mods()
	var button: Button = page._list.find_children("*", "Button", true, false).filter(func(b): return b.text == "Remove")[0]
	button.pressed.emit()
	assert_true(Mods.found.size() == 1 and button.text == "Sure?", "gone at once")
	button.pressed.emit()
	assert_true(Mods.found.is_empty() and not DirAccess.dir_exists_absolute(FOLDER.path_join("county")), "still there")
