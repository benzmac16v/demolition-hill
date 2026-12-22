# SPDX-License-Identifier: GPL-3.0-or-later
# Autoload "Game": moves between the menu and rounds, and turns a network
# round start into the config the round scene reads.
extends Node

const MENU_SCENE := "res://scenes/menu/main_menu.tscn"
const ROUND_SCENE := "res://scenes/hill/hill_round.tscn"
const HILL_ROUND := preload("res://scenes/hill/hill_round.gd")
const NET_SESSION := preload("res://scripts/net/net_session.gd")
const MAX_BOTS := 15
const BOT_NAMES := ["Rusty", "Dent", "Bondo", "Hoss", "Junior", "Scrap", "Tex", "Moose",
	"Gravel", "Lugnut", "Sparky", "Cooter", "Duke", "Patch", "Boomer"]

## Read by the round scene in _ready. Empty = offline with default bots.
var round_config := {}
## Bots added to network rounds (host setting).
var bot_count := 3
## The track's surface for the next round (OvalTrack.Paving; the host's choice).
var paving := 0
## Session points by score key ("p<peer>" for players, "bot<n>" for bots);
## the host is authoritative and sends them with every round start.
var scores := {}
## Points for 1st and 2nd place.
const POINTS := [2, 1]
## Fixed round seed (0 = random each round); set by --seed= for tests.
var seed_override := 0


func _ready() -> void:
	Net.round_start_requested.connect(_on_round_start_requested)
	Net.session_ended.connect(func(_reason): return_to_menu())


func start_offline(bots: int) -> void:
	if Net.is_online():
		scores.clear()
	Net.leave()
	var me := NET_SESSION._entry("You", Net.local_look)
	round_config = {"mode": HILL_ROUND.Mode.OFFLINE, "seed": _next_seed(), "scores": scores.duplicate(),
		"paving": paving, "cars": _cars_for({1: me}, bots)}
	get_tree().change_scene_to_file(ROUND_SCENE)


## Host: start (or restart) a network round with everyone in the roster.
func start_network_round() -> void:
	if not Net.is_host():
		return
	Net.start_round({"paving": paving, "seed": _next_seed(), "scores": scores.duplicate(), "cars": _cars_for(Net.roster, bot_count)})


func restart_round() -> void:
	if Net.is_host():
		start_network_round()
	elif not Net.is_online():
		start_offline(bot_count)


func return_to_menu() -> void:
	Net.leave()
	round_config = {}
	scores.clear()
	get_tree().change_scene_to_file(MENU_SCENE)


## Host/offline: adds this round's points (called once when it finishes).
func record_result(round_node: Node) -> void:
	scores = with_result(scores, round_node)


## Scores plus a finished round's points (also used by clients for display).
static func with_result(base: Dictionary, round_node: Object) -> Dictionary:
	var result := base.duplicate()
	var places: Array = [round_node.winner(), round_node.second()]
	for place in places.size():
		var id: int = places[place]
		if id >= 0 and id < round_node.car_specs.size():
			var key := score_key(round_node.car_specs[id])
			result[key] = int(result.get(key, 0)) + POINTS[place]
	return result


static func score_key(spec: Dictionary) -> String:
	return ("p%d" % spec.peer) if spec.kind == "human" else ("bot:" + str(spec.name))


func _next_seed() -> int:
	return seed_override if seed_override != 0 else (randi() | 1)


func _cars_for(players: Dictionary, bots: int) -> Array:
	var cars: Array = []
	var ids := players.keys()
	ids.sort()
	var taken := {}
	for id in ids:
		var p: Dictionary = players[id]
		cars.append({"kind": "human", "peer": id, "name": p.name, "paint": p.paint,
			"style": p.get("style", 0), "number": p.get("number", 0)})
		taken[p.get("number", 0)] = true
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in clampi(bots, 0, MAX_BOTS):
		if cars.size() >= HILL_ROUND.MAX_CARS:
			break
		var number := rng.randi_range(1, 99)
		while taken.has(number):
			number = rng.randi_range(1, 99)
		taken[number] = true
		cars.append({"kind": "bot", "peer": 0, "name": BOT_NAMES[i % BOT_NAMES.size()],
			"paint": Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.8), rng.randf_range(0.25, 0.7)),
			"style": rng.randi_range(0, NET_SESSION.STYLE_COUNT - 1), "number": number})
	return cars


func _on_round_start_requested(config: Dictionary) -> void:
	var cars := _validated_cars(config.get("cars"))
	if cars.is_empty():
		push_warning("ignoring malformed round start")
		return
	var round_mode := HILL_ROUND.Mode.HOST if Net.is_host() else HILL_ROUND.Mode.CLIENT
	if not cars.any(func(c): return c.kind == "human" and c.peer == Net.local_id()):
		return  # joined after the round was set up: wait for the next one
	round_config = {"mode": round_mode, "seed": int(config.get("seed", 1)), "cars": cars,
		"paving": HILL_ROUND.clean_paving(config.get("paving")), "scores": _validated_scores(config.get("scores"))}
	get_tree().change_scene_to_file(ROUND_SCENE)


static func _validated_scores(raw) -> Dictionary:
	var clean := {}
	if typeof(raw) != TYPE_DICTIONARY or raw.size() > 64:
		return clean
	for key in raw:
		if typeof(key) == TYPE_STRING and key.length() <= 32 and typeof(raw[key]) == TYPE_INT:
			clean[key] = clampi(raw[key], 0, 9999)
	return clean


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
		var look := NET_SESSION._entry(str(entry.get("name", "")), entry)
		look.kind = kind
		look.peer = int(entry.get("peer", 0))
		cars.append(look)
	return cars
