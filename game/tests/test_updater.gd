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


## What happens after an install with this outcome: "installed", "restarted" or
## what went wrong.
func _after_install(from_steam: bool, problem := "") -> Array[String]:
	var updater := Updater.new()
	var said: Array[String] = []
	updater.from_steam = from_steam
	updater.start_again = func(): said.append("restarted")
	updater.installed.connect(func(): said.append("installed"))
	updater.failed.connect(func(reason): said.append(reason))
	updater._on_installed(problem)
	updater.free()
	return said


func test_installed_update_from_steam_leaves_the_start_to_steam() -> void:
	assert_true(_after_install(true) == ["installed"], "a copy Steam can't follow: %s" % [_after_install(true)])


func test_installed_update_without_steam_starts_the_new_version() -> void:
	assert_true(_after_install(false) == ["restarted"], "got %s" % [_after_install(false)])


func test_failed_install_from_steam_says_what_went_wrong() -> void:
	assert_true(_after_install(true, "disk full") == ["disk full"], "got %s" % [_after_install(true, "disk full")])


func _listed(version: String, changes := {}) -> Dictionary:
	var name := "demo-hill-%s-linux.zip" % version
	var release := {"tag_name": "v" + version, "prerelease": version.contains("-"), "draft": false, "assets": [
		{"name": name, "size": 10, "digest": "sha256:ab", "browser_download_url": Updater.DOWNLOAD_PREFIX + "v%s/%s" % [version, name]}]}
	release.merge(changes, true)
	return release


func test_betas_of_one_version_are_in_order() -> void:
	assert_true(Updater.is_newer("0.6.0-beta.10", "0.6.0-beta.9"), "beta.10 is after beta.9")
	assert_true(not Updater.is_newer("0.6.0-beta.2", "0.6.0-beta.2"), "the same beta isn't newer")
	assert_true(Updater.is_newer("0.6.0-beta.1", "0.5.9"), "a beta of the next version is after this one")


func test_channels_hold_the_newest_of_each() -> void:
	var list := [_listed("0.5.0"), _listed("0.6.0-beta.1"), _listed("0.6.0-beta.2"), _listed("0.5.1"), _listed("9.0.0", {"draft": true}), "junk"]

	var found := Updater.pick_channels(list, "Linux")

	assert_true(found.stable.version == "0.5.1", "stable is %s" % found.stable)
	assert_true(found.beta.version == "0.6.0-beta.2", "beta is %s" % found.beta)
	assert_true(Updater.pick_channels({"message": "rate limited"}, "Linux") == {"stable": {}, "beta": {}}, "error answer accepted")


func test_a_beta_that_has_been_finished_is_not_offered() -> void:
	var found := Updater.pick_channels([_listed("0.5.0"), _listed("0.5.0-beta.2")], "Linux")

	assert_true(found.beta.is_empty(), "offered %s" % found.beta)
	assert_true(Updater.offer(found.stable, found.beta, true, "0.5.0-beta.2").version == "0.5.0", "beta players miss the finished version")


func test_a_release_github_calls_a_prerelease_is_a_beta_whatever_its_name() -> void:
	var found := Updater.pick_channels([_listed("0.6.0", {"prerelease": true}), _listed("0.5.0")], "Linux")

	assert_true(found.stable.version == "0.5.0" and found.beta.version == "0.6.0", "got %s" % found)


func test_players_can_go_to_the_betas_and_back() -> void:
	var stable := {"version": "0.5.1"}
	var beta := {"version": "0.6.0-beta.1"}

	assert_true(Updater.offer(stable, beta, false, "0.5.1").is_empty(), "stable player pushed to something")
	assert_true(Updater.offer(stable, beta, true, "0.5.1") == beta, "no way to the beta")
	assert_true(Updater.offer(stable, beta, true, "0.6.0-beta.1").is_empty(), "offered what's running")
	assert_true(Updater.offer(stable, beta, false, "0.6.0-beta.1") == stable, "no way back")
	assert_true(Updater.offer(stable, {}, false, "0.7.0").is_empty(), "an unreleased version is sent back")


func test_by_hand_only_a_mac_app_is_replaced_by_the_player() -> void:
	assert_true(Updater.by_hand("macOS"), "would change files in a signed app")
	assert_true(not Updater.by_hand("Linux") and not Updater.by_hand("Windows"), "these update themselves")


func test_page_for_a_version_is_its_own_release_page() -> void:
	assert_true(Updater.page_for("0.9.0-beta.1").ends_with("/releases/tag/v0.9.0-beta.1"), "a beta isn't on the downloads page")
	assert_true(Updater.page_for("") == Updater.DOWNLOADS_PAGE, "nowhere to go without a version")


func test_release_picks_the_mac_download_only_once_it_is_there() -> void:
	# Arrange
	var with_mac := _release({"name": "demo-hill-1.2.0-macos.zip", "browser_download_url": Updater.DOWNLOAD_PREFIX + "v1.2.0/demo-hill-1.2.0-macos.zip"})

	# Act / Assert
	assert_true(Updater.pick_asset(with_mac, "macOS").get("version") == "1.2.0", "Mac download not found")
	assert_true(Updater.pick_asset(_release(), "macOS").is_empty(), "offered a version with no Mac download")
