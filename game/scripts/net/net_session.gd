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

enum Kind { SNAPSHOT = 1, INPUT = 2, EVENT = 3 }

const DEFAULT_PORT := 27015
const MAX_PLAYERS := 16
const MAX_NAME_LENGTH := 20
const CHANNEL_SNAPSHOT := 1
const CHANNEL_INPUT := 2

## Artificial network conditions for testing (milliseconds / percent).
var sim_lag_ms := 0
var sim_loss_percent := 0.0

## peer id -> {"name": String, "paint": Color}
var roster := {}
var local_name := "Driver"
## The local player's car: paint, body style (CarBodyBuilder.Style), number.
var local_look := {"paint": Color(0.6, 0.1, 0.07), "style": 0, "number": 7}

const STYLE_COUNT := 6
const SETTINGS_PATH := "user://settings.cfg"

var _peer: ENetMultiplayerPeer
var _delayed: Array = []  # [release_msec, from, bytes]
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func(): _fail("could not reach the host"))
	multiplayer.server_disconnected.connect(func(): _end("the host left"))
	(multiplayer as SceneMultiplayer).peer_packet.connect(_on_peer_packet)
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
	roster = {1: _entry(local_name, local_look)}
	roster_changed.emit()
	return OK


## Connects to a host. Result arrives as joined_session or join_failed.
func join(address: String, port := DEFAULT_PORT, player_name := local_name) -> Error:
	leave()
	local_name = sanitize_name(player_name)
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address, port)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	return OK


func leave() -> void:
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	roster.clear()
	_delayed.clear()


## Host: tells everyone (including itself) to start a round.
func start_round(config: Dictionary) -> void:
	if not is_host():
		return
	for id in roster:
		if id != 1:
			_rpc_start_round.rpc_id(id, config)
	_rpc_start_round(config)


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


func _process(_delta: float) -> void:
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
	if sim_lag_ms > 0:
		_delayed.append([Time.get_ticks_msec() + sim_lag_ms, from_peer, bytes])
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


func _on_peer_connected(_id: int) -> void:
	pass  # the client registers itself with its name


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and roster.erase(id):
		_broadcast_roster()


func _on_connected_to_server() -> void:
	_rpc_register.rpc_id(1, local_name, local_look)


@rpc("any_peer", "reliable")
func _rpc_register(player_name: String, look: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if roster.size() >= MAX_PLAYERS:
		_peer.disconnect_peer(id)
		return
	roster[id] = _entry(player_name, look)
	_broadcast_roster()


func _broadcast_roster() -> void:
	# Only registered peers; a peer that connected but hasn't sent its name
	# yet gets the roster once it registers.
	for id in roster:
		if id != 1:
			_rpc_roster.rpc_id(id, roster)
	roster_changed.emit()


@rpc("authority", "reliable")
func _rpc_roster(new_roster: Dictionary) -> void:
	var first := roster.is_empty()
	roster.clear()
	for id in new_roster:
		var entry = new_roster[id]
		if typeof(id) != TYPE_INT or typeof(entry) != TYPE_DICTIONARY:
			continue
		roster[id] = _entry(str(entry.get("name", "")), entry)
	roster_changed.emit()
	if first and roster.has(local_id()):
		joined_session.emit()


@rpc("authority", "reliable")
func _rpc_start_round(config: Dictionary) -> void:
	round_start_requested.emit(config)


## A roster entry from untrusted values: name sanitized, paint an opaque
## colour, style and number in range.
static func _entry(player_name: String, look) -> Dictionary:
	var source: Dictionary = look if typeof(look) == TYPE_DICTIONARY else {}
	var paint = source.get("paint", Color.WHITE)
	var color: Color = paint if typeof(paint) == TYPE_COLOR else Color.WHITE
	var style = source.get("style", 0)
	var number = source.get("number", 0)
	return {
		"name": sanitize_name(player_name),
		"paint": Color(clampf(color.r, 0, 1), clampf(color.g, 0, 1), clampf(color.b, 0, 1)),
		"style": clampi(style, 0, STYLE_COUNT - 1) if typeof(style) == TYPE_INT else 0,
		"number": clampi(number, 0, 99) if typeof(number) == TYPE_INT else 0,
	}


## Saves the player's name and car so they're kept between sessions.
func save_settings() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)  # keep the graphics and audio sections
	config.set_value("player", "name", local_name)
	config.set_value("player", "paint", local_look.paint)
	config.set_value("player", "style", local_look.style)
	config.set_value("player", "number", local_look.number)
	config.save(SETTINGS_PATH)


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		local_look.number = _rng.randi_range(1, 99)
		local_look.style = _rng.randi_range(0, STYLE_COUNT - 1)
		return
	local_name = sanitize_name(str(config.get_value("player", "name", local_name)))
	var entry := _entry(local_name, {
		"paint": config.get_value("player", "paint", local_look.paint),
		"style": config.get_value("player", "style", 0),
		"number": config.get_value("player", "number", 7),
	})
	local_look = {"paint": entry.paint, "style": entry.style, "number": entry.number}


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
		elif arg.begins_with("--net-loss="):
			sim_loss_percent = clampf(float(arg.get_slice("=", 1)), 0.0, 90.0)
		elif arg.begins_with("--name="):
			local_name = sanitize_name(arg.get_slice("=", 1))
