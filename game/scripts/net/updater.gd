# SPDX-License-Identifier: GPL-3.0-or-later
# Finds, downloads and installs new releases from GitHub, so everyone in a
# group can get on the same version from the menu.
#
# The download has to match the SHA-256 GitHub lists for it. Files are swapped
# by renaming: both Linux and Windows let a running program's file be renamed
# out of the way, so no helper process is needed. The old files are removed
# the next time the game starts. Only exported builds update themselves.
# A Mac app is signed as a whole, so there the player fetches it: see by_hand().
class_name Updater
extends Node

## The latest of each channel is known (see `stable` and `beta`).
signal releases_known
## There's something to install for the chosen channel. `newer` is false for
## going back from a beta to the stable version.
signal update_found(version: String, newer: bool)
signal up_to_date
signal progress(fraction: float)
signal failed(reason: String)
## The new version is in place and this copy has to go, but Steam has to start
## the next one (see `from_steam`).
signal installed

const RELEASES_URL := "https://api.github.com/repos/benzmac16v/demo-hill/releases?per_page=50"
const DOWNLOAD_PREFIX := "https://github.com/benzmac16v/demo-hill/releases/download/"
const VERSION_PAGE := "https://github.com/benzmac16v/demo-hill/releases/tag/v%s"
const DOWNLOADS_PAGE := "https://github.com/benzmac16v/demo-hill/releases/latest"
const MAX_DOWNLOAD := 2_000_000_000  # HTTPRequest counts in 32 bits
const OLD_SUFFIX := ".old"
const DOWNLOAD_PATH := "user://update.zip"

## Newest download of each channel, as from pick_asset(); {} if there's none.
## `beta` is only filled in while a beta is ahead of the stable version.
var stable := {}
var beta := {}
var _asset := {}
var _http: HTTPRequest
var _downloading := false
var _install_thread: Thread
## Remembered from the start: once the file is renamed, Linux reports the
## running program under its new name.
var _program := OS.get_executable_path()
## Steam streams, and gives its controller layout to, only a copy it started
## itself. Not one that the game starts.
var from_steam := SteamLaunch.here()
## Starts the new version and quits. The tests put something else here.
var start_again := _restart


static func can_update() -> bool:
	return OS.has_feature("template") and DisplayServer.get_name() != "headless"


## Whether the player has to replace the game on this system: changing files
## inside a Mac app breaks its signature, and then it doesn't start.
static func by_hand(os_name: String) -> bool:
	return os_name == "macOS"


## Where a player gets `version` by hand. The downloads page shows no betas.
static func page_for(version: String) -> String:
	return DOWNLOADS_PAGE if version.is_empty() else VERSION_PAGE % version.uri_encode()


func open_page() -> void:
	OS.shell_open(page_for(_asset.get("version", "")))


func _ready() -> void:
	if can_update() and not by_hand(OS.get_name()):
		_remove_leftovers(OS.get_executable_path().get_base_dir())


func _process(_delta: float) -> void:
	if _downloading and _asset.size > 0:
		progress.emit(clampf(float(_http.get_downloaded_bytes()) / _asset.size, 0.0, 1.0))
	if _install_thread != null and not _install_thread.is_alive():
		var problem: String = _install_thread.wait_to_finish()
		_install_thread = null
		_on_installed(problem)


func _exit_tree() -> void:
	if _install_thread != null:
		_install_thread.wait_to_finish()


func check() -> void:
	_new_request()
	_http.timeout = 10.0
	_http.request_completed.connect(_on_release_info)
	if _http.request(RELEASES_URL, _headers()) != OK:
		failed.emit("couldn't check for updates")


func download_and_install() -> void:
	if _asset.is_empty() or _downloading or _install_thread != null:
		return
	_new_request()
	_http.download_file = DOWNLOAD_PATH
	_http.body_size_limit = MAX_DOWNLOAD
	# One piece is read per frame: the usual 64 KB would cap it at 4 MB/s.
	_http.download_chunk_size = 1 << 20
	_http.request_completed.connect(_on_downloaded)
	_downloading = _http.request(_asset.url, _headers()) == OK
	if not _downloading:
		failed.emit("couldn't start the download")


func _new_request() -> void:
	if _http != null:
		_http.queue_free()
	_http = HTTPRequest.new()
	add_child(_http)


func _headers() -> PackedStringArray:
	return ["User-Agent: demo-hill", "Accept: application/vnd.github+json, application/octet-stream"]


func _on_release_info(result: int, code: int, _response: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		failed.emit("couldn't check for updates")
		return
	var found := pick_channels(JSON.parse_string(body.get_string_from_utf8()), OS.get_name())
	stable = found.stable
	beta = found.beta
	releases_known.emit()
	choose(Settings.wants_betas())


## Offers what the channel has, if that's not what is running.
func choose(betas: bool) -> void:
	if _downloading or _install_thread != null:
		return
	var running := str(ProjectSettings.get_setting("application/config/version", "0"))
	_asset = offer(stable, beta, betas, running)
	if _asset.is_empty():
		up_to_date.emit()
	else:
		update_found.emit(_asset.version, is_newer(_asset.version, running))


## What to install on this channel when `running` this version, or {}. Beta
## players get the stable version whenever it's the newest. Leaving the betas
## goes back to the stable version, even though it's older.
static func offer(stable_asset: Dictionary, beta_asset: Dictionary, betas: bool, running: String) -> Dictionary:
	var target := beta_asset if betas and not beta_asset.is_empty() else stable_asset
	if target.is_empty() or target.version == running:
		return {}
	var going_back := not betas and is_beta(running)
	return target if going_back or is_newer(target.version, running) else {}


static func is_beta(version: String) -> bool:
	return version.contains("-")


## The newest stable and beta downloads in GitHub's list of releases, as
## {stable, beta}. A release is a beta if GitHub or its name says so.
static func pick_channels(releases, os_name: String) -> Dictionary:
	var found := {"stable": {}, "beta": {}}
	if typeof(releases) != TYPE_ARRAY:
		return found
	for release in releases:
		if typeof(release) != TYPE_DICTIONARY or release.get("draft", false) == true:
			continue
		var asset := pick_asset(release, os_name)
		if asset.is_empty():
			continue
		var channel := "beta" if release.get("prerelease", false) == true or is_beta(asset.version) else "stable"
		if found[channel].is_empty() or is_newer(asset.version, found[channel].version):
			found[channel] = asset
	if not found.beta.is_empty() and not found.stable.is_empty() and not is_newer(found.beta.version, found.stable.version):
		found.beta = {}  # finished since
	return found


func _on_downloaded(result: int, code: int, _response: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		failed.emit("the download failed; try again")
		return
	progress.emit(1.0)
	# Checking and unpacking take a few seconds: keep the menu drawing.
	_install_thread = Thread.new()
	_install_thread.start(install.bind(DOWNLOAD_PATH, _asset.sha256, OS.get_executable_path().get_base_dir()))


func _on_installed(problem: String) -> void:
	if not problem.is_empty():
		failed.emit(problem)
	elif from_steam:
		installed.emit()
	else:
		start_again.call()


func _restart() -> void:
	OS.create_process(_program, [])
	get_tree().quit()


## True if version `a` ("1.2.3", with or without a leading v) is after `b`.
## "1.2.3-beta.1" comes before "1.2.3-beta.2", and both before "1.2.3".
static func is_newer(a: String, b: String) -> bool:
	var left := a.trim_prefix("v").get_slice("-", 0).split(".")
	var right := b.trim_prefix("v").get_slice("-", 0).split(".")
	for i in maxi(left.size(), right.size()):
		var l := int(left[i]) if i < left.size() else 0
		var r := int(right[i]) if i < right.size() else 0
		if l != r:
			return l > r
	if is_beta(a) and is_beta(b):
		return int(a.get_slice("-beta.", 1)) > int(b.get_slice("-beta.", 1))
	return is_beta(b) and not is_beta(a)


## The download for this system from GitHub's release description, as
## {version, url, sha256, size}, or {} if there's none we can trust.
static func pick_asset(release, os_name: String) -> Dictionary:
	if typeof(release) != TYPE_DICTIONARY or typeof(release.get("assets")) != TYPE_ARRAY:
		return {}
	var version := str(release.get("tag_name", "")).trim_prefix("v")
	if RegEx.create_from_string("^\\d+(\\.\\d+){1,3}(-beta\\.\\d+)?$").search(version) == null:
		return {}
	var ending := "-%s.zip" % os_name.to_lower()
	for asset in release.assets:
		if typeof(asset) != TYPE_DICTIONARY or not str(asset.get("name", "")).ends_with(ending):
			continue
		var url := str(asset.get("browser_download_url", ""))
		var digest := str(asset.get("digest", ""))
		if not url.begins_with(DOWNLOAD_PREFIX) or not digest.begins_with("sha256:"):
			return {}
		return {"version": version, "url": url, "sha256": digest.trim_prefix("sha256:").to_lower(), "size": int(asset.get("size", 0))}
	return {}


## Unpacks the zip over the game in `folder`. Returns what went wrong, or "".
## Everything is written next to the old files first, so a full disk or a
## damaged download leaves the game as it was.
static func install(zip_path: String, sha256: String, folder: String) -> String:
	if FileAccess.get_sha256(zip_path) != sha256:
		return "the download was damaged; try again"
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "the download can't be opened"
	var names := PackedStringArray()
	for entry in zip.get_files():
		var name := entry.get_file()
		if entry.ends_with("/") or name.is_empty():
			continue
		# Releases hold one flat folder. Only its files' own names are used.
		if name in names or name.contains("\\") or name.contains(":") or entry.count("/") > 1:
			zip.close()
			return "the download has unexpected files in it"
		names.append(name)
		var file := FileAccess.open(folder.path_join(name + ".new"), FileAccess.WRITE)
		if file == null or not file.store_buffer(zip.read_file(entry)):
			zip.close()
			_discard(folder, names)
			return "can't write to the game's folder; download it from %s" % DOWNLOADS_PAGE
		file.close()
	zip.close()
	var swapped := PackedStringArray()
	for name in names:
		var path := folder.path_join(name)
		DirAccess.remove_absolute(path + OLD_SUFFIX)
		if FileAccess.file_exists(path):
			if OS.get_name() != "Windows":
				FileAccess.set_unix_permissions(path + ".new", FileAccess.get_unix_permissions(path))
			if DirAccess.rename_absolute(path, path + OLD_SUFFIX) != OK:
				_put_back(folder, swapped)
				_discard(folder, names)
				return "couldn't replace %s" % name
		swapped.append(name)
		if DirAccess.rename_absolute(path + ".new", path) != OK:
			_put_back(folder, swapped)
			_discard(folder, names)
			return "couldn't replace %s" % name
	DirAccess.remove_absolute(zip_path)
	return ""


static func _discard(folder: String, names: PackedStringArray) -> void:
	for name in names:
		DirAccess.remove_absolute(folder.path_join(name + ".new"))


static func _put_back(folder: String, names: PackedStringArray) -> void:
	for name in names:
		var path := folder.path_join(name)
		if FileAccess.file_exists(path + OLD_SUFFIX):
			DirAccess.remove_absolute(path)
			DirAccess.rename_absolute(path + OLD_SUFFIX, path)


## Only what install() left behind: "x.old" next to an "x".
static func _remove_leftovers(folder: String) -> void:
	for name in DirAccess.get_files_at(folder):
		if name.ends_with(OLD_SUFFIX) and FileAccess.file_exists(folder.path_join(name.trim_suffix(OLD_SUFFIX))):
			DirAccess.remove_absolute(folder.path_join(name))
