# SPDX-License-Identifier: GPL-3.0-or-later
# Autoload "Game": moves between the menu and rounds, and turns a network
# round start into the config the round scene reads.
extends Node

const MENU_SCENE := "res://scenes/menu/main_menu.tscn"
const ROUND_SCENE := "res://scenes/hill/hill_round.tscn"
const HILL_ROUND := preload("res://scenes/hill/hill_round.gd")
const NET_SESSION := preload("res://scripts/net/net_session.gd")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const MAX_BOTS := BotField.MOST

## Read by the round scene in _ready. Empty = offline with default bots.
var round_config := {}
## The host's choices for the bots, and how many there are.
var field := BotField.new()
var bot_count := 3:
	set(value):
		bot_count = clampi(value, 0, MAX_BOTS)
		field.changed.emit()
## The host's choices for the next round: the event (HILL_ROUND.Contest), the
## track's shape (a TrackCatalog number) and surface (RaceTrack.Paving), the time
## of day and the weather (Conditions).
var contest := 0
var layout := 0
var paving := 0
var daytime := 0
var weather := 0
## Monster trucks in the derby, too (HILL_ROUND.TRUCK_RULES).
var trucks := 0
## Session points by score key ("p<peer>" for players, "bot<n>" for bots);
## the host is authoritative and sends them with every round start.
var scores := {}
## Points by place, for each event.
const POINTS := [[2, 1], [3, 2, 1], [3, 2, 1], [3, 2, 1], [3, 2, 1]]
## Counts network rounds so packets of the last one can be told apart.
var round_id := 0
## Shown once by the menu: why the player is back there.
var notice := ""
## Fixed round seed (0 = random each round); set by --seed= for tests.
var seed_override := 0
## Set once --restart-after= (a test hook) has restarted the round.
var test_restarted := false
const CAREER_PATH := "user://career.json"
## The player's career, once somebody asks for it (see get_career()).
var career: Career
## The page the menu opens on, once.
var open_page := ""
## The track being tried out from the editor, or -1.
var testing := -1
var _loading: LoadingScreen
var _entering := false
var _entries := 0
## The first launch is still busy (see _compile_shaders).
var compiling := false
signal compiled
## The window's been closed: this is the last frame.
var closing := false
const SHADERS_READY_PATH := "user://shaders_ready.txt"
const TELL_MS := 250
var _told := 0
const EDITOR_SCENE := "res://scenes/editor/track_editor.tscn"
const TEST_BOTS := 3


func _ready() -> void:
	_load_field()
	Net.round_start_requested.connect(_on_round_start_requested)
	Net.session_ended.connect(func(reason):
		notice = "Disconnected: %s" % reason
		return_to_menu())
	if DisplayServer.get_name() != "headless" and get_tree().get_script() == null:  # not for tools
		_compile_shaders()
	Net.lobby_requested.connect(func(): _go_to(MENU_SCENE))
	get_tree().root.tree_exited.connect(_on_quit)  # only when the game closes


## Every scene has left the tree by now, and nothing's been freed yet.
func _on_quit() -> void:
	Net.say_goodbye()
	DHQuit.finish_tasks()


## Nobody sees the last picture after the window's been closed, and while
## shaders are compiled it can take a second or two. So can the rest of the
## frame, which frees what was drawn before.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		closing = true  # see ShaderPrep
		RenderingServer.render_loop_enabled = false
		if is_instance_valid(_loading):
			_on_quit()


## Compiles most shaders behind the loading screen, unless that's been done
## with this version, graphics card and quality before.
func _compile_shaders() -> void:
	var signature := ShaderPrep.signature()
	if FileAccess.get_file_as_string(SHADERS_READY_PATH) == signature:
		return
	compiling = true
	get_tree().root.disable_3d = true
	var screen := loading_screen()
	await RenderingServer.frame_post_draw
	await ShaderPrep.at_launch(self, func(done: float):
		screen.show_compiling(done)
		if _entering:
			tell_host_loading(done * 0.5))  # the round's own loading is still to come
	if closing:
		return  # not finished, so the next start goes on with it
	var file := FileAccess.open(SHADERS_READY_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(signature)
	get_tree().root.disable_3d = false
	compiling = false
	compiled.emit()
	if not _entering:
		screen.close()


## Building a round stops the picture, so the loading screen goes up first.
## The round takes the screen over from there (see ShaderPrep).
func _enter_round() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().change_scene_to_file(ROUND_SCENE)
		return
	if _entering:
		return  # it reads round_config when it gets there
	_entering = true
	_entries += 1
	var entry := _entries
	if compiling:
		await compiled
	if entry != _entries:
		return  # sent somewhere else meanwhile
	loading_screen().show_building()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	if entry != _entries:
		return
	_entering = false
	get_tree().change_scene_to_file(ROUND_SCENE)


## Anywhere but a round, also when one was still loading.
func _go_to(scene: String) -> void:
	_entries += 1
	if _entering:
		_entering = false
		if not compiling:
			loading_screen().close()
	get_tree().change_scene_to_file(scene)


## Client: tells the host now and then how far loading is, so that it waits.
func tell_host_loading(done: float) -> void:
	if not Net.is_online() or Net.is_host() or Time.get_ticks_msec() - _told < TELL_MS:
		return
	_told = Time.get_ticks_msec()
	Net.send_packet(1, Net.Kind.INPUT, ROUND_NET.loading_news(int(round_config.get("round", 0)) & 0xFF, done))


## The one that's up, or a new one. Whoever is loading closes it.
func loading_screen() -> LoadingScreen:
	if not is_instance_valid(_loading) or _loading.closing:
		_loading = LoadingScreen.new()
		add_child(_loading)
	return _loading


func start_offline(bots: int) -> void:
	if Net.is_online():
		scores.clear()
	Net.leave()
	var me := NET_SESSION._entry("You", Net.local_look)
	round_config = {"mode": HILL_ROUND.Mode.OFFLINE, "seed": _next_seed(), "scores": scores.duplicate(), "cars": _cars_for({1: me}, bots)}
	round_config.merge(picks())
	save_field()
	field.draw_again(seed_override)
	_enter_round()


## A race on a track that's being drawn. Leaving it goes back to the editor.
func test_drive(track: int) -> void:
	Net.leave()
	scores.clear()
	testing = track
	var me := NET_SESSION._entry("You", Net.local_look)
	round_config = {"mode": HILL_ROUND.Mode.OFFLINE, "seed": _next_seed(), "scores": {}, "cars": _cars_for({1: me}, TEST_BOTS)}
	round_config.merge(picks())
	round_config = TrackCatalog.pack(round_config.merged({"contest": HILL_ROUND.Contest.RACE, "layout": track}, true))
	_enter_round()


## The career, loaded the first time. Tests and tools without a screen leave
## the player's own alone.
func get_career() -> Career:
	if career == null:
		career = Career.new("" if DisplayServer.get_name() == "headless" else CAREER_PATH)
	return career


## Enters one of the career's events. False if the car or the money won't do.
func start_career_event(index: int) -> bool:
	var event := get_career().enter(index)
	if event.is_empty():
		return false
	Net.leave()
	scores.clear()
	round_config = career.round_config(event)
	round_config.mode = HILL_ROUND.Mode.OFFLINE
	_enter_round()
	return true


func return_to_career() -> void:
	open_page = "career"
	return_to_menu()


## Host: start (or restart) a network round with everyone in the roster.
func start_network_round() -> void:
	if not Net.is_host():
		return
	round_id = (round_id + 1) & 0xFF
	var config := {"round": round_id, "seed": _next_seed(), "scores": scores.duplicate(), "cars": _cars_for(Net.roster, bot_count)}
	config.merge(picks())
	save_field()
	field.draw_again(seed_override)
	Net.start_round(config)


## The bots there will be, in the seats `players` leave, in what the event
## makes of the cars picked for them: what the lobby shows is what they drive.
func next_bots(bots := bot_count, players := maxi(Net.roster.size(), 1)) -> Array[Dictionary]:
	var found := field.lineup(mini(bots, HILL_ROUND.MAX_CARS - players), Net.local_look.style)
	var only := contest == HILL_ROUND.Contest.MONSTER
	var too := contest == HILL_ROUND.Contest.DERBY and trucks == 1
	for seat in found.size():
		var bot := found[seat]
		if only:
			# Nobody's picks count there: see FreestyleDriver, which drives them all.
			bot.style = 0
			bot.driver = BotField.ANYBODY
		elif too and field.cars == BotField.Cars.RANDOM and field.draw("truck", seat, 100) < BOTS_IN_TRUCKS * 100.0:
			bot.style = MonsterTruck.ours()[field.draw("which truck", seat, MonsterTruck.ours().size())]
		bot.style = CarCatalog.allowed(bot.style, only, too, seat)
	return found


## Keeps the choices about the bots for the next session.
func save_field() -> void:
	if DisplayServer.get_name() == "headless":
		return  # tests and tools leave the player's own alone
	var config := ConfigFile.new()
	config.load(Settings.PATH)  # keep everybody else's sections
	config.set_value(BotField.SECTION, "count", bot_count)
	field.save(config)
	config.save(Settings.PATH)


func _load_field() -> void:
	var config := ConfigFile.new()
	if config.load(Settings.PATH) != OK:
		return
	var count = config.get_value(BotField.SECTION, "count", bot_count)
	if typeof(count) == TYPE_INT:
		bot_count = count
	field.load_from(config)


## The host's choices for the next round, as they go into its config.
func picks() -> Dictionary:
	return TrackCatalog.pack({"contest": contest, "layout": layout, "paving": paving, "daytime": daytime, "weather": weather, "trucks": trucks, "level": field.level})


func restart_round() -> void:
	if testing >= 0:
		test_drive(testing)
	elif Net.is_host():
		start_network_round()
	elif not Net.is_online():
		start_offline(bot_count)


## Out of the round: the host takes everyone back to the lobby, so friends
## stay connected while the track or bots are changed; a client leaves.
func leave_round() -> void:
	if testing >= 0:
		testing = -1
		round_config = {}
		scores.clear()
		_go_to(EDITOR_SCENE)
	elif Net.is_host():
		Net.return_to_lobby()
	else:
		return_to_menu()


func return_to_menu() -> void:
	testing = -1
	Net.leave()
	round_config = {}
	scores.clear()
	_go_to(MENU_SCENE)


## Host/offline: adds this round's points (called once when it finishes).
func record_result(round_node: Node) -> void:
	scores = with_result(scores, round_node)


## Scores plus a finished round's points (also used by clients for display).
static func with_result(base: Dictionary, round_node: Object) -> Dictionary:
	var result := base.duplicate()
	var places: Array = round_node.placed()
	var points: Array = POINTS[round_node.contest]
	for place in mini(places.size(), points.size()):
		var id: int = places[place]
		if id >= 0 and id < round_node.car_specs.size():
			var key := score_key(round_node.car_specs[id])
			result[key] = int(result.get(key, 0)) + points[place]
	return result


static func score_key(spec: Dictionary) -> String:
	# By name, which the host keeps unique, so points survive a reconnect.
	return ("p:" + str(spec.name)) if spec.kind == "human" else ("bot:" + str(spec.name))


func _next_seed() -> int:
	return seed_override if seed_override != 0 else (randi() | 1)


## The rest run all-terrains, so nobody has to change tires to keep up.
const BOTS_ON_THE_RIGHT_TIRES := 0.5
## How many of them bring a monster truck to a derby that takes those.
const BOTS_IN_TRUCKS := 0.25


func _cars_for(players: Dictionary, bots: int) -> Array:
	var cars: Array = []
	var ids := players.keys()
	ids.sort()
	var taken := {}
	for id in ids:
		var p: Dictionary = players[id]
		cars.append({"kind": "human", "peer": id, "name": p.name, "paint": p.paint,
			"style": p.get("style", 0), "number": p.get("number", 0),
			"tires": p.get("tires", 0), "accessories": p.get("accessories", []), "job": p.get("job", -1), "horn": p.get("horn", -1)})
		taken[p.get("number", 0)] = true
	var rng := RandomNumberGenerator.new()
	if seed_override != 0:
		rng.seed = seed_override
	else:
		rng.randomize()
	for bot in next_bots(bots, cars.size()):
		var number := rng.randi_range(1, 99)
		while taken.has(number):
			number = rng.randi_range(1, 99)
		taken[number] = true
		cars.append({"kind": "bot", "peer": 0, "name": bot.name, "driver": bot.driver,
			"paint": CarBodyBuilder.period_paint(bot.style, rng), "style": bot.style, "number": number,
			"tires": Tires.best(paving, weather) if rng.randf() < BOTS_ON_THE_RIGHT_TIRES else 0,
			"accessories": AccessoryCatalog.pick(rng.randi()), "job": PaintCatalog.pick(rng.randi())})
	if contest == HILL_ROUND.Contest.MONSTER:
		cars.append_array(_junk(mini(HILL_ROUND.MAX_CARS - cars.size(), StuntCourse.MOST_JUNK), rng))
	return cars


## Cars to drive over: whatever the scrapyard had.
static func _junk(count: int, rng: RandomNumberGenerator) -> Array:
	var cars: Array = []
	for i in count:
		var style := rng.randi_range(0, CarCatalog.OURS - 1)
		cars.append({"kind": "junk", "peer": 0, "name": "Junk %d" % (i + 1), "paint": CarBodyBuilder.period_paint(style, rng), "style": style,
			"number": 0, "tires": 0, "accessories": [], "job": -1})
	return cars


func _on_round_start_requested(config: Dictionary) -> void:
	var cars := _validated_cars(config.get("cars"))
	if cars.is_empty():
		push_warning("ignoring malformed round start")
		return
	var round_mode := HILL_ROUND.Mode.HOST if Net.is_host() else HILL_ROUND.Mode.CLIENT
	if not cars.any(func(c): return c.kind == "human" and c.peer == Net.local_id()):
		return  # joined after the round was set up: wait for the next one
	round_config = {"mode": round_mode, "seed": int(config.get("seed", 1)), "cars": cars, "round": int(config.get("round", 0)),
		"contest": HILL_ROUND.clean_choice(config.get("contest"), HILL_ROUND.CONTEST_NAMES),
		"layout": TrackCatalog.unpack_layout(config),
		"paving": HILL_ROUND.clean_choice(config.get("paving"), RaceTrack.PAVING_NAMES),
		"daytime": HILL_ROUND.clean_choice(config.get("daytime"), Conditions.DAYTIME_NAMES),
		"weather": HILL_ROUND.clean_choice(config.get("weather"), Conditions.WEATHER_NAMES),
		"trucks": HILL_ROUND.clean_choice(config.get("trucks"), HILL_ROUND.TRUCK_RULES),
		"level": HILL_ROUND.clean_choice(config.get("level"), BotPersonality.LEVEL_NAMES), "scores": _validated_scores(config.get("scores"))}
	round_config = TrackCatalog.pack(round_config)
	_enter_round()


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
		if not kind in ["human", "bot", "junk"]:
			return []
		var look := NET_SESSION._entry(str(entry.get("name", "")), entry)
		look.kind = kind
		look.peer = int(entry.get("peer", 0))
		if kind == "bot":
			look.driver = BotPersonality.clean(entry.get("driver"))
		cars.append(look)
	return cars
