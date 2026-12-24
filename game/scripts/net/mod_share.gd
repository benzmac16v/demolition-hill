# SPDX-License-Identifier: GPL-3.0-or-later
# Hands the host's mods to friends in the lobby who ask for them. Joining
# never needs this: a friend without a mod still plays, with stand-ins for its
# models. Nothing is sent until the player says which mod they want, and what
# arrives has to match the checksum it was offered with and hold nothing but
# mod files (ModParcel).
#
# Always /root/Net/ModShare, on every computer, for the RPCs to find.
class_name ModShare
extends Node

## What the host offers, or how far along it is, has changed.
signal changed
## A mod came in and the catalogs know it.
signal arrived(name: String)
signal failed(reason: String)

const MAX_OFFERS := 64
const PIECE := 16384
## Pieces on their way at a time, so a slow line isn't flooded.
const AHEAD := 16
const CHANNEL := 3

## Client: the host's mods, as from ModParcel.clean_offer(), with "state" as
## from ModParcel.compare().
var offers: Array[Dictionary] = []
## Host: a round is on, and that needs the line more.
var paused := false

var _shelf: Array[Dictionary] = []  # host: offers, with "file"
var _packer: Thread
var _stop_packing := false
var _going := {}  # host: peer id -> {file, pieces, sent, had}
var _coming := {}  # client: {offer, bytes}


# --- Host -----------------------------------------------------------------------

## Wraps up the mods that are on, in the background, and offers them.
func open() -> void:
	close()
	if not Settings.share_mods:
		return
	var mods := []
	for mod in Mods.found:
		if mod.on and Mods.KINDS.any(func(kind): return not mod[kind].is_empty()):
			mods.append({"id": mod.id, "name": mod.name, "version": mod.version, "author": mod.author, "about": mod.about, "path": mod.path})
	if mods.is_empty():
		return
	_stop_packing = false
	_packer = Thread.new()
	_packer.start(_wrap_up.bind(mods.slice(0, MAX_OFFERS)))


func _wrap_up(mods: Array) -> Array[Dictionary]:
	var shelf: Array[Dictionary] = []
	for mod: Dictionary in mods:
		if _stop_packing:
			break
		var files := ModParcel.contents(mod.path)
		var file := ModParcel.temp_path()
		if ModParcel.pack(files, file) != OK:
			DirAccess.remove_absolute(file)
			continue
		var offer := ModParcel.clean_offer(mod.merged({"sha256": FileAccess.get_sha256(file), "mark": ModParcel.mark(files), "size": FileAccess.get_file_as_bytes(file).size()}))
		if offer.is_empty():
			DirAccess.remove_absolute(file)  # too big, most likely
			continue
		offer.file = file
		shelf.append(offer)
	return shelf


func close() -> void:
	_stop_packing = true
	if _packer != null:
		for offer in _packer.wait_to_finish():
			DirAccess.remove_absolute(offer.file)
		_packer = null
	_going.clear()  # closes the files, or Windows won't delete them
	for offer in _shelf:
		DirAccess.remove_absolute(offer.file)
	_shelf.clear()
	_coming = {}
	offers.clear()
	paused = false
	changed.emit()


## Tells a newcomer what there is.
func greet(id: int) -> void:
	if not _shelf.is_empty():
		_rpc_offers.rpc_id(id, _list())


func forget(id: int) -> void:
	_going.erase(id)


func _list() -> Array:
	return _shelf.map(func(offer):
		var out: Dictionary = offer.duplicate()
		out.erase("file")
		return out)


func _process(_delta: float) -> void:
	if _packer != null and not _packer.is_alive():
		_shelf = _packer.wait_to_finish()
		_packer = null
		if Net.is_host():
			for id in Net._guests():
				greet(id)
	if paused:
		return
	for id: int in _going:
		var job: Dictionary = _going[id]
		while job.sent < job.pieces and job.sent - job.had < AHEAD:
			job.file.seek(job.sent * PIECE)
			_rpc_piece.rpc_id(id, job.sent, job.file.get_buffer(PIECE))
			job.sent += 1


@rpc("any_peer", "reliable")
func _rpc_want(sha256: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not Net.roster.has(id):
		return
	_going.erase(id)
	for offer in _shelf:
		if offer.sha256 == sha256:
			var file := FileAccess.open(offer.file, FileAccess.READ)
			if file != null:
				_going[id] = {"file": file, "pieces": ceili(float(offer.size) / PIECE), "sent": 0, "had": 0}
				return
	_rpc_gone.rpc_id(id)


@rpc("any_peer", "reliable")
func _rpc_had(count: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and _going.has(id):
		var job: Dictionary = _going[id]
		job.had = clampi(count, job.had, job.sent)
		if job.had >= job.pieces:
			_going.erase(id)


# --- Client ---------------------------------------------------------------------

@rpc("authority", "reliable")
func _rpc_offers(list: Array) -> void:
	offers.clear()
	for raw in list.slice(0, MAX_OFFERS):
		var offer := ModParcel.clean_offer(raw)
		if not offer.is_empty() and not offers.any(func(other): return other.id == offer.id):
			offer.state = ModParcel.compare(offer.id, offer.mark)
			offers.append(offer)
	changed.emit()


## The host's mods that aren't here, or not in that version.
func lacking() -> Array:
	return offers.filter(func(offer): return offer.state in ["new", "other"])


func fetch(id: String) -> void:
	if not _coming.is_empty() or not Net.is_client():
		return
	for offer in offers:
		if offer.id == id:
			_coming = {"offer": offer, "bytes": PackedByteArray()}
			_rpc_want.rpc_id(1, offer.sha256)
			changed.emit()


## The id of the mod on its way, or "".
func fetching() -> String:
	return _coming.offer.id if not _coming.is_empty() else ""


func progress() -> float:
	return float(_coming.bytes.size()) / _coming.offer.size if not _coming.is_empty() else 0.0


@rpc("authority", "call_remote", "reliable", CHANNEL)
func _rpc_piece(index: int, bytes: PackedByteArray) -> void:
	# Left over from one that was given up, or not what was agreed.
	if _coming.is_empty() or index * PIECE != _coming.bytes.size():
		return
	var offer: Dictionary = _coming.offer
	if bytes.is_empty() or bytes.size() > PIECE or _coming.bytes.size() + bytes.size() > offer.size:
		_give_up("it arrived damaged; try again")
		return
	_coming.bytes.append_array(bytes)
	_rpc_had.rpc_id(1, index + 1)
	if _coming.bytes.size() == offer.size:
		_take_in.call_deferred()
	changed.emit()


@rpc("authority", "reliable")
func _rpc_gone() -> void:
	_give_up("the host no longer offers it")


func _take_in() -> void:
	if _coming.is_empty() or _coming.bytes.size() != _coming.offer.size:
		return
	var offer: Dictionary = _coming.offer
	var path := ModParcel.temp_path()
	var file := FileAccess.open(path, FileAccess.WRITE)
	var stored := file != null and file.store_buffer(_coming.bytes)
	file = null
	var problem := ModParcel.check(path, offer.sha256) if stored else "the disk is full or can't be written to"
	if problem.is_empty() and ModParcel.install(path, offer.id) != OK:
		problem = "couldn't write to the mods folder"
	DirAccess.remove_absolute(path)
	if not problem.is_empty():
		_give_up(problem)
		return
	_coming = {}
	Settings.mods_off.erase(offer.id)
	Mods.refresh(Settings.mods_off)
	offer.state = "have"
	arrived.emit(offer.name)
	changed.emit()


func _give_up(reason: String) -> void:
	if _coming.is_empty():
		return
	var title: String = _coming.offer.name
	_coming = {}
	failed.emit("%s: %s" % [title, reason])
	changed.emit()


func _exit_tree() -> void:
	close()
