# SPDX-License-Identifier: GPL-3.0-or-later
# Autoload "Game": moves between the menu and rounds, and turns a network
# round start into the config the round scene reads.
extends Node

const MENU_SCENE := "res://scenes/menu/main_menu.tscn"
const ROUND_SCENE := "res://scenes/hill/hill_round.tscn"
const HILL_ROUND := preload("res://scenes/hill/hill_round.gd")
const NET_SESSION := preload("res://scripts/net/net_session.gd")
const MAX_BOTS := 15
const BOT_PAINT := [Color(0.15, 0.25, 0.45), Color(0.5, 0.45, 0.2), Color(0.2, 0.35, 0.2), Color(0.45, 0.2, 0.35)]

## Read by the round scene in _ready. Empty = offline with default bots.
var round_config := {}
## Bots added to network rounds (host setting).
var bot_count := 3
## Fixed round seed (0 = random each round); set by --seed= for tests.
var seed_override := 0


func _ready() -> void:
	Net.round_start_requested.connect(_on_round_start_requested)
	Net.session_ended.connect(func(_reason): return_to_menu())


func start_offline(bots: int) -> void:
	Net.leave()
	round_config = {"mode": HILL_ROUND.Mode.OFFLINE, "seed": _next_seed(), "cars": _cars_for({1: {"name": "You", "paint": Color(0.6, 0.1, 0.07)}}, bots)}
	get_tree().change_scene_to_file(ROUND_SCENE)


## Host: start (or restart) a network round with everyone in the roster.
func start_network_round() -> void:
	if not Net.is_host():
		return
	Net.start_round({"seed": _next_seed(), "cars": _cars_for(Net.roster, bot_count)})


func restart_round() -> void:
	if Net.is_host():
		start_network_round()
	elif not Net.is_online():
		start_offline(bot_count)


func return_to_menu() -> void:
	Net.leave()
	round_config = {}
	get_tree().change_scene_to_file(MENU_SCENE)


func _next_seed() -> int:
	return seed_override if seed_override != 0 else (randi() | 1)


func _cars_for(players: Dictionary, bots: int) -> Array:
	var cars: Array = []
	var ids := players.keys()
	ids.sort()
	for id in ids:
		cars.append({"kind": "human", "peer": id, "name": players[id].name, "paint": players[id].paint})
	for i in clampi(bots, 0, MAX_BOTS):
		if cars.size() >= HILL_ROUND.MAX_CARS:
			break
		cars.append({"kind": "bot", "peer": 0, "name": "Bot%d" % (i + 1), "paint": BOT_PAINT[i % BOT_PAINT.size()]})
	return cars


func _on_round_start_requested(config: Dictionary) -> void:
	var cars := _validated_cars(config.get("cars"))
	if cars.is_empty():
		push_warning("ignoring malformed round start")
		return
	var round_mode := HILL_ROUND.Mode.HOST if Net.is_host() else HILL_ROUND.Mode.CLIENT
	if not cars.any(func(c): return c.kind == "human" and c.peer == Net.local_id()):
		return  # joined after the round was set up: wait for the next one
	round_config = {"mode": round_mode, "seed": int(config.get("seed", 1)), "cars": cars}
	get_tree().change_scene_to_file(ROUND_SCENE)


## The round start comes from the network: check every field's type and range.
static func _validated_cars(raw) -> Array:
	if typeof(raw) != TYPE_ARRAY or raw.is_empty() or raw.size() > HILL_ROUND.MAX_CARS:
		return []
	var cars: Array = []
	for entry in raw:
		if typeof(entry) != TYPE_DICTIONARY:
			return []
		var kind = entry.get("kind")
		if kind != "human" and kind != "bot":
			return []
		var paint = entry.get("paint", Color.WHITE)
		cars.append({
			"kind": kind,
			"peer": int(entry.get("peer", 0)),
			"name": NET_SESSION.sanitize_name(str(entry.get("name", ""))),
			"paint": paint if typeof(paint) == TYPE_COLOR else Color.WHITE,
		})
	return cars
