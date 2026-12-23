# SPDX-License-Identifier: GPL-3.0-or-later
# Self-update: choosing a release and swapping the game's files.
extends "res://tests/test_base.gd"

const FOLDER := "user://test_update"


func _release(changes := {}) -> Dictionary:
	var asset := {
		"name": "demo-hill-1.2.0-linux.zip", "size": 10, "digest": "sha256:AB12",
		"browser_download_url": Updater.DOWNLOAD_PREFIX + "v1.2.0/demo-hill-1.2.0-linux.zip",
	}
	asset.merge(changes, true)
	return {"tag_name": "v1.2.0", "assets": [{"name": "demo-hill-1.2.0-windows.zip"}, asset]}


## An installed game with one old file, and a zip of `entries`.
func _installed_game(entries: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	FileAccess.open(FOLDER.path_join("game.bin"), FileAccess.WRITE).store_string("old")
	var zip := ZIPPacker.new()
	zip.open(FOLDER.path_join("update.zip"))
	for entry in entries:
		zip.start_file(entry)
		zip.write_file(str(entries[entry]).to_utf8_buffer())
		zip.close_file()
	zip.close()
	return FOLDER.path_join("update.zip")


func test_versions_compare_as_numbers() -> void:
	# Arrange / Act / Assert
	assert_true(Updater.is_newer("0.10.0", "0.9.9"), "0.10.0 is after 0.9.9")
	assert_true(Updater.is_newer("v1.0.1", "1.0"), "1.0.1 is after 1.0")
	assert_true(not Updater.is_newer("0.2.0", "0.2.0"), "the same version isn't newer")
	assert_true(not Updater.is_newer("0.1.9", "0.2.0"), "0.1.9 is before 0.2.0")


func test_finished_version_is_newer_than_its_beta() -> void:
	assert_true(Updater.is_newer("0.5.0", "0.5.0-beta.1"), "beta players would never get 0.5.0")
	assert_true(not Updater.is_newer("0.4.0", "0.5.0-beta.1"), "0.4.0 offered to a 0.5.0 beta")
	assert_true(not Updater.is_newer("0.5.0-beta.1", "0.5.0"), "a beta offered over the finished version")


func test_release_picks_the_download_for_this_system() -> void:
	# Act
	var asset := Updater.pick_asset(_release(), "Linux")

	# Assert
	assert_true(asset.get("version") == "1.2.0" and asset.get("sha256") == "ab12", "got %s" % asset)


func test_release_without_checksum_or_from_elsewhere_is_refused() -> void:
	# Act / Assert
	assert_true(Updater.pick_asset(_release({"digest": ""}), "Linux").is_empty(), "no checksum accepted")
	assert_true(Updater.pick_asset(_release({"browser_download_url": "https://example.com/x.zip"}), "Linux").is_empty(), "foreign address accepted")
	assert_true(Updater.pick_asset("nonsense", "Linux").is_empty(), "non-dictionary accepted")
	assert_true(Updater.pick_asset({"message": "Not Found"}, "Linux").is_empty(), "error answer accepted")


func test_install_swaps_files_and_keeps_the_old_until_next_start() -> void:
	# Arrange
	var zip := _installed_game({"demo/game.bin": "new", "demo/extra.txt": "hi"})

	# Act
	var problem := Updater.install(zip, FileAccess.get_sha256(zip), FOLDER)

	# Assert
	assert_true(problem.is_empty(), problem)
	assert_true(FileAccess.get_file_as_string(FOLDER.path_join("game.bin")) == "new", "file not replaced")
	assert_true(FileAccess.get_file_as_string(FOLDER.path_join("game.bin.old")) == "old", "running file not set aside")
	Updater._remove_leftovers(FOLDER)
	assert_true(DirAccess.get_files_at(FOLDER) == PackedStringArray(["extra.txt", "game.bin"]), "left %s" % DirAccess.get_files_at(FOLDER))


func test_install_leaves_the_game_alone_when_the_download_is_bad() -> void:
	# Arrange
	var damaged := _installed_game({"demo/game.bin": "new"})

	# Act
	var checksum := Updater.install(damaged, "00", FOLDER)
	var nested := _installed_game({"demo/deep/../../game.bin": "new"})
	var odd_paths := Updater.install(nested, FileAccess.get_sha256(nested), FOLDER)

	# Assert
	assert_true(not checksum.is_empty(), "wrong checksum installed")
	assert_true(not odd_paths.is_empty(), "path outside the folder installed")
	assert_true(FileAccess.get_file_as_string(FOLDER.path_join("game.bin")) == "old", "game was changed")
