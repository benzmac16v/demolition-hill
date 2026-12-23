# SPDX-License-Identifier: GPL-3.0-or-later
# Finds, downloads and installs new releases from GitHub, so everyone in a
# group can get on the same version from the menu.
#
# The download has to match the SHA-256 GitHub lists for it. Files are swapped
# by renaming: both Linux and Windows let a running program's file be renamed
# out of the way, so no helper process is needed. The old files are removed
# the next time the game starts. Only exported builds update themselves.
class_name Updater
extends Node

signal update_found(version: String)
signal up_to_date
signal progress(fraction: float)
signal failed(reason: String)

const RELEASES_URL := "https://api.github.com/repos/benzmac16v/demo-hill/releases/latest"
const DOWNLOAD_PREFIX := "https://github.com/benzmac16v/demo-hill/releases/download/"
const DOWNLOADS_PAGE := "https://github.com/benzmac16v/demo-hill/releases/latest"
const MAX_DOWNLOAD := 1 << 30
const OLD_SUFFIX := ".old"
const DOWNLOAD_PATH := "user://update.zip"

var _asset := {}
var _http: HTTPRequest
var _downloading := false
var _install_thread: Thread
## Remembered from the start: once the file is renamed, Linux reports the
## running program under its new name.
var _program := OS.get_executable_path()


static func can_update() -> bool:
	return OS.has_feature("template") and DisplayServer.get_name() != "headless"


func _ready() -> void:
	if can_update():
		_remove_leftovers(OS.get_executable_path().get_base_dir())


func _process(_delta: float) -> void:
	if _downloading and _asset.size > 0:
		progress.emit(clampf(float(_http.get_downloaded_bytes()) / _asset.size, 0.0, 1.0))
	if _install_thread != null and not _install_thread.is_alive():
		var problem: String = _install_thread.wait_to_finish()
		_install_thread = null
		if problem.is_empty():
			_restart()
		else:
			failed.emit(problem)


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
	var release = JSON.parse_string(body.get_string_from_utf8())
	_asset = pick_asset(release, OS.get_name())
	if _asset.is_empty() or not is_newer(_asset.version, str(ProjectSettings.get_setting("application/config/version", "0"))):
		_asset = {}
		up_to_date.emit()
		return
	update_found.emit(_asset.version)


func _on_downloaded(result: int, code: int, _response: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		failed.emit("the download failed; try again")
		return
	progress.emit(1.0)
	# Checking and unpacking take a few seconds: keep the menu drawing.
	_install_thread = Thread.new()
	_install_thread.start(install.bind(DOWNLOAD_PATH, _asset.sha256, OS.get_executable_path().get_base_dir()))


func _restart() -> void:
	OS.create_process(_program, [])
	get_tree().quit()


## True if version `a` ("1.2.3", with or without a leading v) is after `b`.
## "1.2.3-beta.1" comes before "1.2.3".
static func is_newer(a: String, b: String) -> bool:
	var left := a.trim_prefix("v").get_slice("-", 0).split(".")
	var right := b.trim_prefix("v").get_slice("-", 0).split(".")
	for i in maxi(left.size(), right.size()):
		var l := int(left[i]) if i < left.size() else 0
		var r := int(right[i]) if i < right.size() else 0
		if l != r:
			return l > r
	return b.contains("-") and not a.contains("-")


## The download for this system from GitHub's release description, as
## {version, url, sha256, size}, or {} if there's none we can trust.
static func pick_asset(release, os_name: String) -> Dictionary:
	if typeof(release) != TYPE_DICTIONARY or typeof(release.get("assets")) != TYPE_ARRAY:
		return {}
	var version := str(release.get("tag_name", "")).trim_prefix("v")
	if RegEx.create_from_string("^\\d+(\\.\\d+){1,3}$").search(version) == null:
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
