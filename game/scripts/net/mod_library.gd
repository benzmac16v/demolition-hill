# SPDX-License-Identifier: GPL-3.0-or-later
# The list of community mods, and getting them from it. The list and the mods
# are files in this game's own public repository (community/), where every
# addition is looked over first. Only that place is ever asked, and only when
# the player opens the page.
class_name ModLibrary
extends Node

signal listed
signal progress(fraction: float)
signal arrived(name: String)
signal failed(reason: String)

const HOME := "https://raw.githubusercontent.com/benzmac16v/demolition-hill/main/community/"
const INDEX := "index.json"
const FORMAT := 1
const MAX_INDEX := 1 << 20
const MAX_LISTED := 1000

## As from ModParcel.clean_offer(), with "file" and "state".
var offers: Array[Dictionary] = []
## Where to look; --mod-list=URL tries out another list.
var home := HOME
var _http: HTTPRequest
var _wanted := {}
var _path := ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mod-list="):
			home = arg.trim_prefix("--mod-list=").trim_suffix("/") + "/"


func _process(_delta: float) -> void:
	if not _wanted.is_empty() and _http != null:
		progress.emit(clampf(float(_http.get_downloaded_bytes()) / _wanted.size, 0.0, 1.0))


func look() -> void:
	if not _wanted.is_empty():
		return
	_new_request(MAX_INDEX, 15.0)
	_http.request_completed.connect(_on_index)
	if _http.request(home + INDEX, ["User-Agent: demo-hill"]) != OK:
		failed.emit("Couldn't get the list. Check your internet connection.")


func _new_request(most: int, seconds: float) -> void:
	if _http != null:
		_http.queue_free()
	_http = HTTPRequest.new()
	_http.body_size_limit = most
	_http.timeout = seconds
	add_child(_http)


func _on_index(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 404:
		failed.emit("There's no list yet. Check back after the next update.")
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		failed.emit("Couldn't get the list. Check your internet connection.")
		return
	offers = read_index(body.get_string_from_utf8())
	compare()
	listed.emit()


static func read_index(text: String) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY or json.data.get("format") != FORMAT or typeof(json.data.get("mods")) != TYPE_ARRAY:
		return list
	for raw in json.data.mods.slice(0, MAX_LISTED):
		var offer := ModParcel.clean_offer(raw)
		# Always <id>.zip beside the list, so it can't send anyone elsewhere.
		if not offer.is_empty() and not list.any(func(other): return other.id == offer.id):
			list.append(offer)
	return list


func compare() -> void:
	for offer in offers:
		offer.state = ModParcel.compare(offer.id, offer.mark)


## The id of the mod on its way, or "".
func fetching() -> String:
	return _wanted.get("id", "")


func fetch(id: String) -> void:
	if not _wanted.is_empty():
		return
	for offer in offers:
		if offer.id == id:
			_wanted = offer
	if _wanted.is_empty():
		return
	_path = ModParcel.temp_path()
	_new_request(ModParcel.MAX_PARCEL, 0.0)
	_http.download_file = _path
	_http.download_chunk_size = 1 << 20
	_http.request_completed.connect(_on_downloaded)
	if _http.request("%s%s.zip" % [home, _wanted.id], ["User-Agent: demo-hill"]) != OK:
		_finish("couldn't start the download")


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish("the download failed; try again")
		return
	var problem := ModParcel.check(_path, _wanted.sha256)
	if problem.is_empty() and ModParcel.install(_path, _wanted.id) != OK:
		problem = "couldn't write to the mods folder"
	_finish(problem)


func _finish(problem: String) -> void:
	var offer := _wanted
	_wanted = {}
	_http.download_file = ""
	DirAccess.remove_absolute(_path)
	if not problem.is_empty():
		failed.emit("%s: %s" % [offer.name, problem])
		return
	Settings.mods_off.erase(offer.id)
	Mods.refresh(Settings.mods_off)
	compare()
	arrived.emit(offer.name)


func _exit_tree() -> void:
	if not _wanted.is_empty():
		_http.cancel_request()
		DirAccess.remove_absolute(_path)
