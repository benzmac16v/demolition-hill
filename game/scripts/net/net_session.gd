# SPDX-License-Identifier: GPL-3.0-or-later
# Autoload "Net": the network session. A listen server (the host plays too)
# over ENet. Reliable RPCs carry the roster and round starts; snapshots and
# inputs go as raw unreliable packets through SceneMultiplayer.send_bytes.
#
# Everything arriving from the network is validated here or by its consumer:
# names are sanitised, packet kinds are checked, unknown peers are ignored.
extends Node

signal roster_changed
signal joined_session  # client: connected and registered
signal join_failed(reason: String)
signal session_ended(reason: String)
signal packet_received(from_peer: int, kind: int, data: PackedByteArray)
signal round_start_requested(config: Dictionary)
signal lobby_requested  # the host took everyone back to the lobby
signal lobby_info_changed  # what the host has picked for the next round
signal invite_changed  # the code for friends, or how far it is
signal chat_received(from_name: String, text: String)

enum Kind { SNAPSHOT = 1, INPUT = 2, EVENT = 3 }

const DEFAULT_PORT := 27015
const MAX_PLAYERS := 16
const MAX_NAME_LENGTH := 20
const MAX_CHAT_LENGTH := 160
## Messages one player may send in CHAT_WINDOW_MS; the rest are dropped.
const CHAT_BURST := 5
const CHAT_WINDOW_MS := 5000
const CHANNEL_SNAPSHOT := 1
const CHANNEL_INPUT := 2
## Joining gives up after this long, connected or not.
const JOIN_SECONDS := 12.0
## The internet link gives up by itself sooner than this.
const LINK_SECONDS := 40.0
## A silent connection is kept this long: a slow machine can take many
## seconds to load a round, and says nothing while it does.
const SILENCE_MS := 25000

## Artificial network conditions for testing (milliseconds / percent).
var sim_lag_ms := 0
var sim_loss_percent := 0.0
var sim_jitter_ms := 0
## The port of the last game hosted, kept for the lobby between rounds.
var host_port := DEFAULT_PORT

## peer id -> {"name", "paint", "style", "number", "tires", "ready"}
var roster := {}
## The host's picks for the next round, for clients to show. Untrusted: read
## each value through a check.
var lobby_info := {}
var _chat_times := {}  # peer id -> times of recent messages
var local_name := "Driver"
## The local player's car: paint, which one (see CarCatalog), number.
var local_look := {"paint": Color(0.6, 0.1, 0.07), "style": 0, "number": 7, "tires": 0, "accessories": [], "job": -1, "horn": -1}

const SETTINGS_PATH := "user://settings.cfg"

## Hands the host's mods to friends who want them.
var mod_share := ModShare.new()
var _peer: ENetMultiplayerPeer
## The way in for friends on the internet (host) or to the host (client).
var _link: DHInternetLink
var _link_state := DHInternetLink.STARTING
var _invite := ""
var _finding_host := false  # the link is still looking; ENet starts after
var _link_only := false  # client: the link is the only way to the host
var _delayed: Array = []  # [release_msec, from, bytes]
var _joining := 0.0  # seconds left to be let in; 0 = not joining
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func(): _fail("could not reach the host"))
	multiplayer.server_disconnected.connect(func(): _end("the host left"))
	(multiplayer as SceneMultiplayer).peer_packet.connect(_on_peer_packet)
	mod_share.name = "ModShare"
	add_child(mod_share)
	_rng.randomize()
	_load_settings()
	_read_command_line()


func is_online() -> bool:
	return _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func is_client() -> bool:
	return is_online() and not multiplayer.is_server()


func local_id() -> int:
	return multiplayer.get_unique_id() if _peer != null else 1


## Starts hosting. Returns OK or an Error code.
func host(port := DEFAULT_PORT, player_name := local_name) -> Error:
	leave()
	local_name = sanitize_name(player_name)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	host_port = port
	roster = {1: _entry(local_name, local_look)}
	mod_share.open()
	roster_changed.emit()
	return OK


## Connects to a host. Result arrives as joined_session or join_failed.
func join(address: String, port := DEFAULT_PORT, player_name := local_name) -> Error:
	leave()
	local_name = sanitize_name(player_name)
	return _start_client(address, port)


func _start_client(address: String, port: int) -> Error:
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address, port)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	_joining = JOIN_SECONDS
	return OK


## Host: makes a code that friends anywhere can join with. How it goes shows
## in invite_state(), and invite_changed says when that changes.
func open_to_internet() -> void:
	if not is_host():
		return
	_invite = DHInternetLink.new_code()
	_link = DHInternetLink.new()
	_link_state = DHInternetLink.STARTING if _link.host(_invite, host_port) else DHInternetLink.FAILED
	invite_changed.emit()


## The code to read out ("BCDFG-23456"), or "" if this game has none.
func invite_code() -> String:
	return "%s-%s" % [_invite.left(5), _invite.substr(5)] if not _invite.is_empty() else ""


func invite_state() -> DHInternetLink.State:
	return _link_state


## Connects to the host who has this code. Answers like join().
func join_by_code(code: String, player_name := local_name) -> Error:
	leave()
	local_name = sanitize_name(player_name)
	_link = DHInternetLink.new()
	if not _link.join(code):
		_link = null
		return ERR_CANT_CREATE
	_finding_host = true
	_joining = LINK_SECONDS
	return OK


## Client: true if the internet goes through a relay, which adds delay.
func is_relayed() -> bool:
	return is_client() and _link != null and _link.get_route() == DHInternetLink.RELAY


func _follow_link() -> void:
	if _link == null:
		return
	var state := _link.get_state()
	if _finding_host:
		if state == DHInternetLink.FAILED:
			_fail("no lobby answers to that code. Check the letters, and that the host is still in the lobby")
		elif state == DHInternetLink.READY:
			_finding_host = false
			_link_only = true
			if _start_client("127.0.0.1", _link.get_port()) != OK:
				_fail("could not reach the host")
	elif _link_only and state == DHInternetLink.FAILED:
		# The game's own connection only gets to this machine's end of the
		# link, so it would wait out its long silence before noticing.
		if _joining > 0.0:
			_fail("the connection to the host was lost")
		else:
			_end("the connection to the host was lost")
	elif is_host() and state != _link_state:
		_link_state = state as DHInternetLink.State
		invite_changed.emit()


## This build's version. Physics and packets both have to match, so only the
## same version may join.
static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0"))


## Hangs up as the game closes, so nobody waits for a player who's gone.
func say_goodbye() -> void:
	if _peer != null:
		_peer.close()
	if _link != null:
		_link.close()


func leave() -> void:
	mod_share.close()
	if _peer != null:
		_peer.close()
	_peer = null
	if _link != null:
		_link.close()
	_link = null
	_invite = ""
	_finding_host = false
	_link_only = false
	_joining = 0.0
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	roster.clear()
	lobby_info = {}
	_chat_times.clear()
	_delayed.clear()


## Host: tells everyone (including itself) to start a round.
func start_round(config: Dictionary) -> void:
	if not is_host():
		return
	for id in roster:
		roster[id].ready = false  # asked again after the round
	mod_share.paused = true
	var packed := config.duplicate()
	packed.cars = config.cars.map(CarCatalog.pack)
	for id in _guests():
		_rpc_start_round.rpc_id(id, packed)
	_rpc_start_round(config)


## Host: ends the round for everyone but keeps the session.
func return_to_lobby() -> void:
	if not is_host():
		return
	mod_share.paused = false
	for id in _guests():
		_rpc_lobby.rpc_id(id)
	lobby_requested.emit()


## Anyone, in the lobby: sends this player's new name-plate and car round.
func update_look() -> void:
	if is_host():
		_change_entry(1, _entry(roster[1].name, local_look))
	elif is_client():
		_rpc_update_look.rpc_id(1, CarCatalog.pack(local_look))


func set_ready(ready_now: bool) -> void:
	if is_host():
		_set_ready(1, ready_now)
	elif is_client():
		_rpc_ready.rpc_id(1, ready_now)


## How many players other than the host have said they're ready.
func ready_count() -> int:
	return roster.keys().filter(func(id): return id != 1 and roster[id].ready).size()


func send_chat(text: String) -> void:
	var clean := sanitize_chat(text)
	if clean.is_empty():
		return
	if is_host():
		_pass_on_chat(1, clean)
	elif is_client():
		_rpc_say.rpc_id(1, clean)


## Host: shows everyone what's picked for the next round.
func share_lobby_info(info: Dictionary) -> void:
	if not is_host() or info == lobby_info:
		return
	lobby_info = info
	for id in _guests():
		_rpc_lobby_info.rpc_id(id, info)
	lobby_info_changed.emit()


func kick(id: int) -> void:
	if is_host() and id != 1 and roster.has(id):
		_refuse(id, "the host removed you from the game")
		roster.erase(id)
		_broadcast_roster()


func send_packet(to_peer: int, kind: Kind, data: PackedByteArray, reliable := false) -> void:
	if not is_online():
		return
	var bytes := PackedByteArray([kind])
	bytes.append_array(data)
	var mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	var channel := CHANNEL_SNAPSHOT if kind == Kind.SNAPSHOT else CHANNEL_INPUT
	(multiplayer as SceneMultiplayer).send_bytes(bytes, to_peer, mode, channel)


static func sanitize_name(raw: String) -> String:
	var clean := ""
	for c in raw.strip_edges():
		var code := c.unicode_at(0)
		if code >= 32 and code != 127:
			clean += c
	clean = clean.substr(0, MAX_NAME_LENGTH).strip_edges()
	return clean if not clean.is_empty() else "Driver"


## Chat text from anywhere: one line, no control characters, not too long.
static func sanitize_chat(raw: String) -> String:
	var clean := ""
	for c in raw.substr(0, MAX_CHAT_LENGTH * 2):
		var code := c.unicode_at(0)
		# Also drops the marks that flip or hide text (U+200B-F, U+202A-E, U+2066-9).
		if code >= 32 and code != 127 and not (code >= 0x200B and code <= 0x200F) \
				and not (code >= 0x2028 and code <= 0x202E) and not (code >= 0x2060 and code <= 0x2069):
			clean += c
	return clean.strip_edges().substr(0, MAX_CHAT_LENGTH)


func _process(delta: float) -> void:
	_follow_link()
	if _joining > 0.0:
		_joining -= delta
		if _joining <= 0.0:
			_fail("the host didn't let us in; check that you both have version %s" % version() if is_online() \
				else "no answer from that address. Is the host in the lobby, and are you both on the same network or VPN?")
	if _delayed.is_empty():
		return
	var now := Time.get_ticks_msec()
	while not _delayed.is_empty() and _delayed[0][0] <= now:
		var item: Array = _delayed.pop_front()
		_dispatch(item[1], item[2])


func _on_peer_packet(from_peer: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	if sim_loss_percent > 0.0 and _rng.randf() * 100.0 < sim_loss_percent:
		return
	if sim_lag_ms > 0 or sim_jitter_ms > 0:
		var due := Time.get_ticks_msec() + sim_lag_ms + _rng.randi_range(0, sim_jitter_ms)
		if not _delayed.is_empty():
			due = maxi(due, _delayed[-1][0])  # a late packet holds up the rest
		_delayed.append([due, from_peer, bytes])
		return
	_dispatch(from_peer, bytes)


func _dispatch(from_peer: int, bytes: PackedByteArray) -> void:
	var kind := bytes[0]
	if kind < Kind.SNAPSHOT or kind > Kind.EVENT:
		return
	if multiplayer.is_server() and kind == Kind.SNAPSHOT:
		return  # only the host sends snapshots
	if multiplayer.is_server() and not roster.has(from_peer):
		return  # not registered yet
	packet_received.emit(from_peer, kind, bytes.slice(1))


func _on_peer_connected(id: int) -> void:
	# The client registers itself with its name; until then it isn't listed.
	if multiplayer.is_server() or id == 1:
		_be_patient_with(id)


func _be_patient_with(id: int) -> void:
	var link := _peer.get_peer(id)
	if link != null:
		link.set_timeout(0, SILENCE_MS, SILENCE_MS)


func _on_peer_disconnected(id: int) -> void:
	_chat_times.erase(id)
	mod_share.forget(id)
	if multiplayer.is_server() and roster.erase(id):
		_broadcast_roster()


func _on_connected_to_server() -> void:
	_rpc_register.rpc_id(1, {"name": local_name, "look": CarCatalog.pack(local_look), "version": version()})


## `hello` is a dictionary so that its fields can change without breaking the
## call itself: an older game still gets to hear why it can't join.
@rpc("any_peer", "reliable")
func _rpc_register(hello: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var theirs := sanitize_name(str(hello.get("version", "?")))
	if theirs != version():
		_refuse(id, "you have version %s and the host has %s; update to play together" % [theirs, version()])
		return
	if not roster.has(id) and roster.size() >= MAX_PLAYERS:
		_refuse(id, "the game is full")
		return
	roster[id] = _entry(_unique_name(str(hello.get("name", "")), id), _look_from(hello.get("look")))
	_broadcast_roster()
	if not lobby_info.is_empty():
		_rpc_lobby_info.rpc_id(id, lobby_info)
	mod_share.greet(id)


## A client changed cars: its name stays as the host gave it.
@rpc("any_peer", "reliable")
func _rpc_update_look(look: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and roster.has(id):
		_change_entry(id, _entry(roster[id].name, _look_from(look)))


func _change_entry(id: int, entry: Dictionary) -> void:
	entry.ready = roster[id].ready
	if entry != roster[id]:
		roster[id] = entry
		_broadcast_roster()


@rpc("any_peer", "reliable")
func _rpc_ready(ready_now: bool) -> void:
	if multiplayer.is_server():
		_set_ready(multiplayer.get_remote_sender_id(), ready_now)


func _set_ready(id: int, ready_now: bool) -> void:
	if roster.has(id) and roster[id].ready != ready_now:
		roster[id].ready = ready_now
		_broadcast_roster()


@rpc("any_peer", "reliable")
func _rpc_say(text: String) -> void:
	if multiplayer.is_server():
		_pass_on_chat(multiplayer.get_remote_sender_id(), sanitize_chat(text))


func _pass_on_chat(id: int, text: String) -> void:
	if not roster.has(id) or text.is_empty() or not _may_chat(id, Time.get_ticks_msec()):
		return
	for other in _guests():
		_rpc_chat.rpc_id(other, roster[id].name, text)
	chat_received.emit(roster[id].name, text)


func _may_chat(id: int, now: int) -> bool:
	var recent: Array = _chat_times.get(id, []).filter(func(t): return now - t < CHAT_WINDOW_MS)
	if recent.size() < CHAT_BURST:
		recent.append(now)
		_chat_times[id] = recent
		return true
	_chat_times[id] = recent
	return false


@rpc("authority", "reliable")
func _rpc_chat(from_name: String, text: String) -> void:
	chat_received.emit(sanitize_name(from_name), sanitize_chat(text))


@rpc("authority", "reliable")
func _rpc_lobby_info(info: Dictionary) -> void:
	lobby_info = info
	lobby_info_changed.emit()


func _refuse(id: int, reason: String) -> void:
	_rpc_refused.rpc_id(id, reason)
	# Long enough for the reason to arrive first.
	get_tree().create_timer(1.0).timeout.connect(func():
		if _peer != null and multiplayer.is_server() and id in multiplayer.get_peers():
			_peer.disconnect_peer(id))


@rpc("authority", "reliable")
func _rpc_refused(reason: String) -> void:
	_fail.call_deferred(reason.substr(0, 200))


## "Driver", "Driver 2", ...: nobody else in the roster has it.
func _unique_name(wanted: String, id: int) -> String:
	var clean := sanitize_name(wanted)
	var taken := roster.keys().filter(func(k): return k != id).map(func(k): return roster[k].name)
	var candidate := clean
	var n := 2
	while candidate in taken:
		candidate = "%s %d" % [clean.substr(0, MAX_NAME_LENGTH - 3), n]
		n += 1
	return candidate


## Registered players at the other end of a live connection.
func _guests() -> Array:
	var connected := multiplayer.get_peers()
	return roster.keys().filter(func(id): return id != 1 and id in connected)


func _broadcast_roster() -> void:
	# Only registered peers; a peer that connected but hasn't sent its name
	# yet gets the roster once it registers.
	var packed := {}
	for id in roster:
		packed[id] = CarCatalog.pack(roster[id])
	for id in _guests():
		_rpc_roster.rpc_id(id, packed)
	roster_changed.emit()


@rpc("authority", "reliable")
func _rpc_roster(new_roster: Dictionary) -> void:
	var first := roster.is_empty()
	roster.clear()
	for id in new_roster:
		var entry = new_roster[id]
		if typeof(id) != TYPE_INT or typeof(entry) != TYPE_DICTIONARY:
			continue
		roster[id] = _entry(str(entry.get("name", "")), _look_from(entry))
	roster_changed.emit()
	if first and roster.has(local_id()):
		_joining = 0.0
		joined_session.emit()


@rpc("authority", "reliable")
func _rpc_start_round(config: Dictionary) -> void:
	if multiplayer.get_remote_sender_id() != 0 and typeof(config.get("cars")) == TYPE_ARRAY and config.cars.size() <= MAX_PLAYERS * 2:
		config.cars = config.cars.map(func(car): return _look_from(car) if typeof(car) == TYPE_DICTIONARY else car)
	round_start_requested.emit(config)


@rpc("authority", "reliable")
func _rpc_lobby() -> void:
	lobby_requested.emit()


## A look from another computer, with the car's number on this one.
static func _look_from(look) -> Dictionary:
	return CarCatalog.unpack(look) if typeof(look) == TYPE_DICTIONARY else {}


## A roster entry from untrusted values: name sanitized, paint an opaque
## colour, style and number in range.
static func _entry(player_name: String, look) -> Dictionary:
	var source: Dictionary = look if typeof(look) == TYPE_DICTIONARY else {}
	var paint = source.get("paint", Color.WHITE)
	var color: Color = paint if typeof(paint) == TYPE_COLOR else Color.WHITE
	var style = source.get("style", 0)
	var number = source.get("number", 0)
	var tires = source.get("tires", 0)
	return {
		"name": sanitize_name(player_name),
		"paint": Color(clampf(color.r, 0, 1), clampf(color.g, 0, 1), clampf(color.b, 0, 1)),
		"style": clampi(style, 0, CarCatalog.count() - 1) if typeof(style) == TYPE_INT else 0,
		"number": clampi(number, 0, 99) if typeof(number) == TYPE_INT else 0,
		"tires": clampi(tires, 0, Tires.NAMES.size() - 1) if typeof(tires) == TYPE_INT else 0,
		"accessories": AccessoryCatalog.clean(source.get("accessories")),
		"job": PaintCatalog.clean(source.get("job")),
		"horn": HornCatalog.clean(source.get("horn")),
		"ready": typeof(source.get("ready")) == TYPE_BOOL and source.ready,
	}


## Saves the player's name and car so they're kept between sessions.
func save_settings() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)  # keep the graphics and audio sections
	config.set_value("player", "name", local_name)
	config.set_value("player", "paint", local_look.paint)
	var packed := CarCatalog.pack(local_look)
	config.set_value("player", "style", packed.style)
	config.set_value("player", "car", packed.get("car"))
	config.set_value("player", "number", local_look.number)
	config.set_value("player", "tires", local_look.tires)
	config.set_value("player", "accessories", packed.get("accessories", []))
	config.set_value("player", "job", packed.get("job", ""))
	config.set_value("player", "horn", packed.get("horn", ""))
	config.save(SETTINGS_PATH)


## The address last joined, offered again next time.
func last_address() -> String:
	var config := ConfigFile.new()
	return str(config.get_value("network", "address", "")) if config.load(SETTINGS_PATH) == OK else ""


func remember_address(address: String) -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("network", "address", address)
	config.save(SETTINGS_PATH)


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		local_look.number = _rng.randi_range(1, 99)
		local_look.style = _rng.randi_range(0, CarCatalog.OURS - 1)
		return
	local_name = sanitize_name(str(config.get_value("player", "name", local_name)))
	var entry := _entry(local_name, {
		"paint": config.get_value("player", "paint", local_look.paint),
		"style": CarCatalog.unpack_style({"style": config.get_value("player", "style", 0), "car": config.get_value("player", "car", {})}),
		"number": config.get_value("player", "number", 7),
		"tires": config.get_value("player", "tires", 0),
		"accessories": AccessoryCatalog.unpack(config.get_value("player", "accessories", [])),
		"job": PaintCatalog.unpack(config.get_value("player", "job", "")),
		"horn": HornCatalog.unpack(config.get_value("player", "horn", "")),
	})
	local_look = {"paint": entry.paint, "style": entry.style, "number": entry.number, "tires": entry.tires, "accessories": entry.accessories, "job": entry.job, "horn": entry.horn}


func _fail(reason: String) -> void:
	leave()
	join_failed.emit(reason)


func _end(reason: String) -> void:
	leave()
	session_ended.emit(reason)


func _read_command_line() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--net-lag="):
			sim_lag_ms = clampi(int(arg.get_slice("=", 1)), 0, 2000)
		elif arg.begins_with("--net-jitter="):
			sim_jitter_ms = clampi(int(arg.get_slice("=", 1)), 0, 1000)
		elif arg.begins_with("--net-loss="):
			sim_loss_percent = clampf(float(arg.get_slice("=", 1)), 0.0, 90.0)
		elif arg.begins_with("--name="):
			local_name = sanitize_name(arg.get_slice("=", 1))
