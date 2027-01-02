# SPDX-License-Identifier: GPL-3.0-or-later
# One round of any of the events:
#   HILL  - king of the hill: the AI truck tows the trailer around the track,
#           the players and bots try to ride it for a full lap.
#   RACE  - laps of the track, first home wins.
#   DERBY - last car running in the arena wins.
#   ARCADE - a race on a longer track, with crates of things to throw (see
#           ArcadeRace).
#   MONSTER - monster truck freestyle in the arena: ramps, junk cars, points.
#
# Modes:
#   OFFLINE - everything local (single player with bots).
#   HOST    - authoritative simulation; remote players' cars are driven by
#             their network inputs and RoundNet broadcasts snapshots.
#   CLIENT  - no authority: bodies are kinematic and follow snapshots, except
#             the local car, which is predicted (see RoundNet).
# Scoring is DHHillRules (C++), RaceRules or DerbyRules on the host/offline;
# clients read the replicated result through the same accessors (is_holding,
# winner, order, ...).
extends Node3D

enum Contest { HILL, RACE, DERBY, ARCADE, MONSTER }
const CONTEST_NAMES := ["King of the hill", "Race", "Demo derby", "Arcade race", "Monster truck freestyle"]
## Whether a derby takes monster trucks among the cars (Game.trucks).
const TRUCK_RULES := ["Not in the derby", "Allowed in the derby"]
enum Mode { OFFLINE, HOST, CLIENT }
## WAITING: network host waits for every client to load (see RoundNet).
## COUNTDOWN: everything held still. RACING: go.
enum Phase { WAITING, COUNTDOWN, RACING }

const COUNTDOWN_SECONDS := 3.0
const DRIVER_NODES := ["PlayerDriver", "Chaser", "Racer", "Derby", "Freestyle", "NetInputDriver", "TruckDriver"]

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const CHASER_DRIVER := preload("res://scripts/vehicle/chaser_driver.gd")
const RACER_DRIVER := preload("res://scripts/vehicle/racer_driver.gd")
const DERBY_DRIVER := preload("res://scripts/vehicle/derby_driver.gd")
const FREESTYLE_DRIVER := preload("res://scripts/vehicle/freestyle_driver.gd")
const TRUCK_DRIVER := preload("res://scripts/vehicle/truck_driver.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const BOT_PAINT := [Color(0.15, 0.25, 0.45), Color(0.5, 0.45, 0.2), Color(0.2, 0.35, 0.2), Color(0.45, 0.2, 0.35)]
const PERSONALITY_NAMES := ["calm", "twitchy", "lead-foot"]
const MAX_CARS := 16
const LEAVE_CONFIRM_SECONDS := 2.5
const ARCADE_WARNING_SECONDS := 60.0

@export var bot_count := 3
## The truck starts just behind the grid, as if it had already done most of a
## lap: everyone has to go round and catch it.
@export var truck_start_distance := 22.0
const TRUCK_HEAD_START_LAPS := 0.9
## On a long track it's this many metres instead, and a ride this long wins:
## about a lap of the road course.
const LONG_HEAD_START := 350.0
const LONG_RIDE := 500.0
@export var round_seed := 0  # 0 = random

var contest := Contest.HILL
var mode := Mode.OFFLINE
## Car specs, index = car id: {"kind": "human"|"bot", "peer": int, "name": String, "paint": Color}
var car_specs: Array = []
## The truck and trailer: only on the hill, null in the other events.
var rig: TruckRig
var cars: Array[Car] = []
var player: Car
var player_id := 0
var rules := DHHillRules.new()
var race := RaceRules.new()
var derby := DerbyRules.new()
var freestyle := FreestyleRules.new()
## The crates and everything out of them: only in an arcade race.
var arcade: ArcadeRace
var arcade_show: ArcadeShow
var personality: TruckBehavior.Personality
var net: Node  # RoundNet in HOST/CLIENT
var phase := Phase.WAITING
var _engines_started := false
var countdown := COUNTDOWN_SECONDS
## The loading screen is still up: the start waits, and so does the host.
var loading := false
## How far that is, 0 to 1.
var loaded := 0.0
## Seconds since the start, in every mode (see RoundClock).
var elapsed := 0.0
## Which of the session's rounds this is (0-255, wrapping), in every packet.
var round_id := 0
## Seconds left to press Enter again and restart an unfinished round.
var restart_armed := 0.0
## Seconds left to press Esc again and leave; 0 when not armed.
var leave_armed := 0.0
## Session points before this round, by score key (see Game.score_key).
var scores_before := {}
var _controls_locked := false
var _spectate_index := 0
var _spectating := false
var _scored := false
## Career mode: the event being played ({} otherwise), and whether its prize
## and the damage are in the books.
var career_event := {}
var _settled := false
## How good the rivals are, 0-1; below 0 they're a mixed bunch.
var _rival_skill := -1.0
## The host's pick for how good all the bots are (BotPersonality.Level).
var _level := BotPersonality.Level.NORMAL
## What the player's car was like when the officials stopped its engine.
var _stopped_with := PackedByteArray()
var _rays: RayLighting

## Replicated scoring (CLIENT), written by RoundNet.
var replicated := {"finished": false, "winner": -1, "second": -1, "hold": PackedFloat32Array(), "holding": PackedByteArray(), "lapped": PackedByteArray(),
	"done": PackedByteArray(), "order": [], "points": PackedInt32Array()}

var _bot_rng := RandomNumberGenerator.new()
var _truck_lap := DHLapProgress.new()
var _car_laps: Array[DHLapProgress] = []

@onready var _track: RaceTrack = $Track
@onready var _camera: Camera3D = $ChaseCamera
@onready var _hud: CanvasLayer = $Hud
@onready var _overlay: CanvasLayer = $Overlay


func _enter_tree() -> void:
	if Photoreal.on("car"):
		PhotorealCar.prepare(Game.round_config.get("cars", []).map(func(spec: Dictionary): return spec.get("style", 0)) + [PhotorealCar.TRUCK])
		EngineBay.prepare(Game.round_config.get("cars", []))
	# Before the track (a child) builds itself in its _ready.
	var track := $Track as RaceTrack
	contest = clean_choice(Game.round_config.get("contest"), CONTEST_NAMES) as Contest
	track.layout = TrackCatalog.unpack_layout(Game.round_config) as RaceTrack.Layout
	if contest in [Contest.DERBY, Contest.MONSTER]:
		track.layout = RaceTrack.Layout.ARENA
	track.paving = clean_choice(Game.round_config.get("paving"), RaceTrack.PAVING_NAMES) as RaceTrack.Paving
	track.weather = clean_choice(Game.round_config.get("weather"), Conditions.WEATHER_NAMES) as Conditions.Weather
	$FairDressing.daytime = clean_choice(Game.round_config.get("daytime"), Conditions.DAYTIME_NAMES) as Conditions.Daytime


## What the tires have dug, or null on pavement.
func ruts() -> TrackRuts:
	return _track.ruts


## An index into `names` from an untrusted value; the first if it isn't one.
static func clean_choice(raw, names: Array) -> int:
	return raw if typeof(raw) == TYPE_INT and raw >= 0 and raw < names.size() else 0


func _ready() -> void:
	# Children (FairDressing) have set up the sky and light by now.
	Settings.apply_to_environment(($WorldEnvironment as WorldEnvironment).environment)
	SoundBank.preload_all()
	_apply_config(Game.round_config)
	var rng := RandomNumberGenerator.new()
	if round_seed != 0:
		rng.seed = round_seed
	else:
		rng.randomize()

	_bot_rng.seed = rng.randi()
	if contest == Contest.HILL:
		_spawn_rig(rng)

	# The starting order is shuffled by the round seed so nobody always starts
	# at the front.
	if contest == Contest.MONSTER:
		StuntCourse.build(_track)
	var slots := range(_contestants())
	_shuffle(slots, rng)
	for i in car_specs.size():
		var spec: Dictionary = car_specs[i]
		if spec.kind == "junk":
			_spawn_junk(i, spec)
			continue
		_attach_driver(_spawn_car(_start_place(slots[i]), spec), spec, i)
	if rig != null and mode != Mode.CLIENT:
		rig.truck.get_node("TruckDriver").riders = cars
	if mode != Mode.CLIENT:
		BotHorns.install(self)
	PhotorealCar.prepared()
	EngineBay.prepared()
	_start_laps()
	derby.setup(cars.size())
	freestyle.setup(range(_contestants()))
	race.laps = RaceRules.laps_for(_track.lap_length(), ArcadeRace.DISTANCE if contest == Contest.ARCADE else RaceRules.LONG_RACE)
	rules.hold_laps = ride_laps()
	if contest == Contest.ARCADE:
		_set_up_arcade(rng.randi())

	if mode != Mode.OFFLINE:
		net = ROUND_NET.new()
		net.name = "RoundNet"
		add_child(net)
		net.setup(self)
		net.measure_view = Array(OS.get_cmdline_user_args()).any(func(arg): return arg.begins_with("--report-after="))

	var crowd := CrowdAudio.new()
	crowd.name = "Crowd"
	add_child(crowd)
	crowd.setup(self, FairDressing.grandstand_seats(_track))
	_camera.target = player
	if contest in [Contest.DERBY, Contest.MONSTER]:
		_camera.arena = _track
	_camera.global_position = player.global_position + Vector3(0, 3, 0) + player.global_basis.z * 6.0
	_hud.car = player
	_hud.track = _track
	_hud.set_laps({Contest.HILL: 0, Contest.DERBY: -1, Contest.MONSTER: -1}.get(contest, race.laps))
	_overlay.setup(self)
	if Settings.ray_traced():
		_rays = RayLighting.attach(self, $WorldEnvironment)
	if _rays == null and Settings.ultra() and Photoreal.ultra() and Photoreal.on("light"):
		GroundLight.attach(self, _track, ($WorldEnvironment as WorldEnvironment).environment, $Sun)
	add_child(CameraEffects.new($WorldEnvironment))
	var samples: Array[Node3D] = []
	if arcade_show != null:
		samples = arcade_show.samples()
	if DisplayServer.get_name() == "headless":
		FirstLook.begin(self, player, samples)
	else:
		loading = true
		var prep := ShaderPrep.begin(self, player, samples, Game.loading_screen())
		prep.progressed.connect(func(done: float): loaded = done)
		prep.finished.connect(func(): loading = false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--report-after="):
			get_tree().create_timer(clampf(float(arg.get_slice("=", 1)), 1.0, 600.0)).timeout.connect(_report_and_quit)
		elif arg.begins_with("--restart-after=") and mode == Mode.HOST and not Game.test_restarted:
			# Test hook: play a second round, the way a real session does.
			get_tree().create_timer(clampf(float(arg.get_slice("=", 1)), 1.0, 600.0)).timeout.connect(func():
				Game.test_restarted = true
				Game.restart_round())


func _set_up_arcade(seed_value: int) -> void:
	arcade = ArcadeRace.new()
	arcade.name = "Arcade"
	add_child(arcade)
	arcade.setup(self, seed_value)
	arcade_show = ArcadeShow.new()
	arcade_show.name = "ArcadeShow"
	add_child(arcade_show)
	arcade_show.setup(arcade, cars)
	var hud := ArcadeHud.new()
	hud.name = "ArcadeHud"
	add_child(hud)
	hud.setup(arcade, self)
	for i in cars.size():
		var racer := cars[i].get_node_or_null(^"Racer")
		if racer != null:
			racer.arcade = arcade
			racer.id = i


## Test hook: --truck-start=METRES round the lap in place of `usual`. It
## decides where on the straights the chasing cars catch the rig.
static func truck_start_from(args: PackedStringArray, usual: float) -> float:
	for arg in args:
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--truck-start=") and value.is_valid_float():
			return clampf(float(value), 0.0, 200.0)
	return usual


## The truck and trailer, and somebody to drive them.
func _spawn_rig(rng: RandomNumberGenerator) -> void:
	truck_start_distance = truck_start_from(OS.get_cmdline_user_args(), truck_start_distance)
	rig = TruckRig.spawn(self, _track.transform_at(truck_start_distance))
	if _track.paving == RaceTrack.Paving.SNOW:
		ChristmasDressing.dress_truck(rig.truck)
	personality = TruckBehavior.random_personality(rng)
	# Drawn in every mode: a client has to use up the same numbers as the host
	# or its cars end up in other grid slots.
	var truck_seed := rng.randi()
	if mode != Mode.CLIENT:
		_attach(rig.truck, TRUCK_DRIVER, "TruckDriver").setup(_track, truck_seed, personality, rig)
		return
	for body: DHVehicle in [rig.truck, rig.trailer]:
		body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body.freeze = true


## Counts laps from the start line; on the hill everyone starts on the lead
## lap, most of a lap behind the truck.
func _start_laps() -> void:
	var lead := 0.0
	if rig != null:
		lead = _track.lap_fraction(rig.front_bumper(), rig.truck)
		_truck_lap.reset(lead)
	for car in cars:
		var lag := fposmod(lead - _track.lap_fraction(car.global_position, car), 1.0)
		var lap := DHLapProgress.new()
		lap.reset(lead - lag)
		_car_laps.append(lap)


## Test hook: prints a one-line JSON summary of the round and quits.
func _report_and_quit() -> void:
	var report := {
		"mode": Mode.keys()[mode],
		"cars": cars.size(),
		"player_id": player_id,
		"player_pos": [player.global_position.x, player.global_position.y, player.global_position.z],
		"player_speed": player.linear_velocity.length(),
		"contest": CONTEST_NAMES[contest],
		"truck_pos": [rig.truck.global_position.x, rig.truck.global_position.z] if rig != null else [],
		"truck_speed": rig.truck.linear_velocity.length() if rig != null else 0.0,
		"order": order(),
		"snapshots": net.snapshots_received if net != null else 0,
		"inputs": net.inputs_received if net != null else 0,
		"mean_correction_m": (net.correction_error_sum / maxi(net.corrections, 1)) if net != null else 0.0,
		"max_correction_m": net.correction_error_max if net != null else 0.0,
		"hard_snaps": net.hard_snaps if net != null else 0,
		"view_error_m": (net.view_error_sum / maxi(net.view_errors, 1)) if net != null else 0.0,
		"round": round_id,
		"boardings": net.boardings if net != null else 0,
		"best_hold": net.best_hold if net != null else 0.0,
		"finished": is_finished(),
		"winner": winner(),
		"rtt_ms": net.ping_ms() if net != null else 0.0,
		"track": TrackCatalog.id_of(_track.layout),
		"car_ids": cars.map(func(c): return CarCatalog.id_of(c.body_style)),
		"health": cars.map(func(c): return Array(c.get_damage_state())),
		"health_shown": _hud.health_shown(),
		"parts": DroppedParts.beside(self).places(cars),
		"remote_car_speeds": cars.map(func(c): return snappedf(c.linear_velocity.length(), 0.1)),
	}
	print("ROUND_REPORT ", JSON.stringify(report))
	get_tree().quit()


func _apply_config(config: Dictionary) -> void:
	mode = config.get("mode", Mode.OFFLINE)
	phase = Phase.COUNTDOWN if mode == Mode.OFFLINE else Phase.WAITING
	scores_before = config.get("scores", {})
	round_id = int(config.get("round", 0)) & 0xFF
	_level = clean_choice(config.get("level", BotPersonality.Level.NORMAL), BotPersonality.LEVEL_NAMES)
	if mode == Mode.OFFLINE:
		career_event = config.get("career_event", {})
		_rival_skill = config.get("skill", -1.0)
	if config.has("seed"):
		round_seed = int(config.seed)
	var specs: Array = config.get("cars", [])
	if specs.is_empty():
		specs = [{"kind": "human", "peer": 1, "name": "You", "paint": Color(0.6, 0.1, 0.07), "style": 0, "number": 7}]
		for i in bot_count:
			specs.append({"kind": "bot", "peer": 0, "name": "Bot%d" % (i + 1), "paint": BOT_PAINT[i % BOT_PAINT.size()],
				"style": (i + 1) % CarBodyBuilder.STYLE_NAMES.size(), "number": 10 + i})
		if contest == Contest.MONSTER:
			var scrapyard := RandomNumberGenerator.new()
			scrapyard.seed = round_seed
			specs.append_array(Game._junk(mini(MAX_CARS - specs.size(), StuntCourse.MOST_JUNK), scrapyard))
	car_specs = []
	for spec: Dictionary in specs.slice(0, MAX_CARS):
		var style := int(spec.get("style", 0))
		if spec.kind != "junk":
			style = CarCatalog.allowed(style, contest == Contest.MONSTER, _trucks_too(config), car_specs.size())
		car_specs.append(spec.merged({"style": style}, true))
	var local_peer: int = Net.local_id() if mode != Mode.OFFLINE else 1
	player_id = 0
	for i in car_specs.size():
		if car_specs[i].kind == "human" and car_specs[i].peer == local_peer:
			player_id = i


## Whether monster trucks may run among the cars: only in a derby whose host
## wants them. They don't fit on the trailer, or beside anybody on the track.
func _trucks_too(config: Dictionary) -> bool:
	return contest == Contest.DERBY and clean_choice(config.get("trucks"), TRUCK_RULES) == 1


## Those who take part. Junk comes after them in `cars`.
func _contestants() -> int:
	return car_specs.filter(func(spec): return spec.kind != "junk").size()


func _physics_process(delta: float) -> void:
	_update_phase(delta)
	_set_controls_locked(phase != Phase.RACING)
	if phase == Phase.RACING and not is_finished():
		elapsed += delta
	if mode == Mode.CLIENT or phase != Phase.RACING:
		return
	var alive := PackedInt32Array()
	var totals := PackedFloat64Array()
	for i in cars.size():
		if not contest in [Contest.DERBY, Contest.MONSTER]:  # nobody counts laps in there
			_car_laps[i].update(_track.lap_fraction(cars[i].global_position, cars[i]))
		# In an arcade race a wreck is towed back and carries on.
		alive.append(1 if cars[i].is_alive() or contest == Contest.ARCADE else 0)
		totals.append(_car_laps[i].get_total())
	match contest:
		Contest.HILL:
			_truck_lap.update(_track.lap_fraction(rig.front_bumper(), rig.truck))
			var on_trailer := PackedInt32Array()
			for car in cars:
				on_trailer.append(1 if rig.trailer.carries(car) else 0)
			if RoundClock.is_closing(elapsed):
				rules.shorten(RoundClock.ride_needed(elapsed) * ride_laps())
			rules.update(_truck_lap.get_total(), PackedInt32Array(range(cars.size())), alive, totals, on_trailer)
			_feed_bots()
		Contest.RACE, Contest.ARCADE:
			race.update(delta, alive, totals)
			for i in cars.size():
				var racer := cars[i].get_node_or_null("Racer")
				if racer != null:
					racer.finished = race.has_finished(i)
		Contest.DERBY:
			var health := PackedFloat64Array()
			for car in cars:
				health.append(car.get_zone_health(Car.Zone.ENGINE))
			derby.hit_seconds = RoundClock.hit_seconds(elapsed)
			for id in derby.update(delta, alive, health):
				_stop_engine(cars[id])
			if RoundClock.is_over(elapsed):
				derby.call_time(health)
		Contest.MONSTER:
			_score_freestyle(delta)
	if RoundClock.is_over(elapsed) and not is_finished():
		(rules if contest == Contest.HILL else race).call_time()
	if is_finished() and not _scored:
		_scored = true
		Game.record_result(self)
		_settle_career()


func _score_freestyle(delta: float) -> void:
	var grounded := {}
	var upright := {}
	var running := {}
	for id in freestyle.drivers:
		var bits := 0
		for wheel in 4:
			bits |= (1 << wheel) if cars[id].is_wheel_in_contact(wheel) else 0
		grounded[id] = bits
		upright[id] = cars[id].global_basis.y.y
		running[id] = cars[id].is_alive()
	freestyle.update(delta, grounded, upright, running)


## Something drove over car `id`: the truck with a tire nearest to it did.
func _on_flattened(point: Vector3, volume: float, damage: float, id: int) -> void:
	if contest == Contest.DERBY:
		_on_derby_impact(point, Vector3.UP, 0.0, damage, id)
		return
	var at := cars[id].to_global(point)
	var nearest := 4.0
	var who := -1
	for driver in freestyle.drivers:
		for wheel in 4:
			var away := (cars[driver].global_transform * cars[driver].get_wheel_transform(wheel).origin).distance_to(at)
			if driver != id and away < nearest:
				nearest = away
				who = driver
	if phase == Phase.RACING:
		freestyle.crushed(who, volume)


## Career mode: the prize and the damage go in the books, once: when the
## event is over, or when the player leaves it.
func _settle_career() -> void:
	if career_event.is_empty() or _settled:
		return
	_settled = true
	var health := player.get_damage_state() if _stopped_with.is_empty() else _stopped_with
	Game.get_career().settle(career_event, placed().find(player_id) if is_finished() else -1, health, not is_finished())


## Out of time in the derby: the officials wave the car off.
func _stop_engine(car: Car) -> void:
	var state := car.get_damage_state()
	if car == player:
		_stopped_with = state.duplicate()  # stopped, not broken
	state[Car.Zone.ENGINE] = 0
	car.set_damage_state(state)
	car.destroyed.emit()


## A dent counts as a derby hit for everyone in it: nobody has to work out
## whose fault it was.
func _on_derby_impact(_point: Vector3, _normal: Vector3, _impulse: float, damage: float, id: int) -> void:
	const REACH := 7.0  # two car lengths, nearly, centre to centre
	if damage <= 0.0:
		return
	for other in cars.size():
		if other != id and cars[other].global_position.distance_to(cars[id].global_position) < REACH:
			derby.note_hit(id)
			return


## Tells each bot how close someone else is to winning, so it can decide to
## go and knock them off.
func _feed_bots() -> void:
	var held := PackedFloat32Array()
	for i in cars.size():
		held.append(rules.get_hold_progress(i) if rules.is_holding(i) else 0.0)
	for i in cars.size():
		var bot := cars[i].get_node_or_null("Chaser")
		if bot == null:
			continue
		var threat := 0.0
		var threat_car: Car = null
		for j in cars.size():
			if j != i and held[j] > threat:
				threat = held[j]
				threat_car = cars[j]
		bot.threat = threat
		bot.threat_car = threat_car
		bot.lapped = is_lapped(i)


func _update_phase(delta: float) -> void:
	if loading:
		return
	match phase:
		Phase.WAITING:
			if mode == Mode.HOST:
				if net.all_clients_ready():
					phase = Phase.COUNTDOWN
		Phase.COUNTDOWN:
			if mode != Mode.CLIENT:
				countdown -= delta
				if countdown <= 0.0:
					countdown = 0.0
					phase = Phase.RACING


## Holds every locally driven vehicle still (brakes on) before the start.
func _set_controls_locked(locked: bool) -> void:
	if locked == _controls_locked:
		return
	_controls_locked = locked
	var bodies: Array = [rig.truck] if rig != null else []
	bodies.append_array(cars)
	for body: DHVehicle in bodies:
		for node_name in DRIVER_NODES:
			var driver := body.get_node_or_null(node_name)
			if driver != null:
				driver.set_physics_process(not locked)
		if locked:
			# Handbrake only: holding the foot brake at a stop selects reverse.
			body.set_driver_input(0.0, 0.0, 0.0, true)
			body.set(&"horn", false)


## Everyone turns their key as the countdown begins, not quite together.
func _start_engines() -> void:
	_engines_started = true
	for vehicle: DHVehicle in cars + ([rig.truck] if rig != null else []):
		var audio := vehicle.get_node_or_null("Audio") as CarAudio
		if audio != null:
			audio.start_up(randf_range(0.0, 1.1))


func _process(delta: float) -> void:
	if not _engines_started and phase != Phase.WAITING and not loading:
		_start_engines()
	leave_armed = maxf(leave_armed - delta, 0.0)
	restart_armed = maxf(restart_armed - delta, 0.0)
	if not _spectating and not player.is_alive() and contest != Contest.ARCADE:
		_spectating = true
		_cycle_spectate(0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("use_item") and arcade != null:
		_use_item(Input.is_action_pressed("throw_back") or Input.is_action_pressed("look_back"))
		return
	if event.is_action_pressed("restart_round") and not career_event.is_empty():
		# What's done is done: no second go at the same event.
		if is_finished():
			Game.return_to_career()
	elif event.is_action_pressed("restart_round") and mode != Mode.CLIENT:
		# Starting over mid-round (a stalemate, a friend waiting to get in)
		# takes a second press.
		if is_finished() or restart_armed > 0.0:
			Game.restart_round()
		else:
			restart_armed = LEAVE_CONFIRM_SECONDS
	elif not player.is_alive() and not InputSetup.is_tilt(event) and (event.is_action_pressed("steer_left") or event.is_action_pressed("steer_right")):
		_cycle_spectate(-1 if event.is_action_pressed("steer_left") else 1)
	elif not player.is_alive() and InputSetup.tilts_stick and (event.is_action_pressed("look_left") or event.is_action_pressed("look_right")):
		_cycle_spectate(-1 if event.is_action_pressed("look_left") else 1)
	elif event.is_action_pressed("pause"):
		# Rounds can't pause (online), so leaving takes a second press.
		if not career_event.is_empty() and (is_finished() or leave_armed > 0.0):
			_settle_career()
			Game.return_to_career()
		elif leave_armed > 0.0:
			Game.leave_round()
		else:
			leave_armed = LEAVE_CONFIRM_SECONDS


func _use_item(back: bool) -> void:
	if mode == Mode.CLIENT:
		net.request_use(back)
	else:
		arcade.use(player_id, back)


# --- Scoring accessors (work in every mode) -------------------------------

func is_finished() -> bool:
	if mode == Mode.CLIENT:
		return replicated.finished
	return [rules, race, derby, race, freestyle][contest].is_finished()


func winner() -> int:
	if mode == Mode.CLIENT:
		return replicated.winner
	return rules.get_winner() if contest == Contest.HILL else _placed_at(0)


func second() -> int:
	if mode == Mode.CLIENT:
		return replicated.second
	return rules.get_second() if contest == Contest.HILL else _placed_at(1)


func _placed_at(place: int) -> int:
	var ids := placed()
	return ids[place] if place < ids.size() else -1


## Everyone in the running order, best first. On the hill only those who got
## a place are in it.
func order() -> Array:
	if mode == Mode.CLIENT:
		return replicated.order
	match contest:
		Contest.RACE, Contest.ARCADE:
			return race.order()
		Contest.DERBY:
			return derby.order()
		Contest.MONSTER:
			return freestyle.order()
	return [rules.get_winner(), rules.get_second()].filter(func(id): return id >= 0)


## Those with a place to show for it, first place first: home in the race, or
## the last ones running once the derby is over.
func placed() -> Array:
	match contest:
		Contest.RACE, Contest.ARCADE:
			return order().filter(is_done)
		Contest.DERBY, Contest.MONSTER:
			return order() if is_finished() else []
	return [winner(), second()].filter(func(id): return id >= 0)


## Home in the race, or out of the derby.
func is_done(id: int) -> bool:
	if mode == Mode.CLIENT:
		return id < replicated.done.size() and replicated.done[id] != 0
	match contest:
		Contest.RACE, Contest.ARCADE:
			return race.has_finished(id)
		Contest.DERBY:
			return derby.is_out(id)
	return false


func is_holding(id: int) -> bool:
	if mode == Mode.CLIENT:
		return id < replicated.holding.size() and replicated.holding[id] != 0
	return contest == Contest.HILL and rules.is_holding(id)


## 0-1: of the lap on the trailer, of the race, or of the time left to hit
## somebody in the derby.
func hold_progress(id: int) -> float:
	if mode == Mode.CLIENT:
		return replicated.hold[id] if id < replicated.hold.size() else 0.0
	return [rules.get_hold_progress, race.progress, derby.progress, race.progress, freestyle.progress][contest].call(id)


## Freestyle points.
func points(id: int) -> int:
	if mode == Mode.CLIENT:
		return replicated.points[id] if id < replicated.points.size() else 0
	return roundi(freestyle.points.get(id, 0.0))


func is_lapped(id: int) -> bool:
	if mode == Mode.CLIENT:
		return id < replicated.lapped.size() and replicated.lapped[id] != 0
	return contest == Contest.HILL and DHLapProgress.is_lapped(_car_laps[id].get_total(), _truck_lap.get_total())


## The ride on the trailer it takes to win, in laps, before closing time.
func ride_laps() -> float:
	return LONG_RIDE / _track.lap_length() if _is_long() else RoundClock.FULL_RIDE


func _is_long() -> bool:
	return _track.lap_length() >= TrackCatalog.LONG_LAP


func truck_lap_total() -> float:
	return _truck_lap.get_total()


## Officials are hurrying the round along (see RoundClock).
func is_closing() -> bool:
	if phase != Phase.RACING or is_finished():
		return false
	if contest == Contest.ARCADE or (contest == Contest.RACE and _is_long()):  # only the limit matters
		return RoundClock.seconds_left(elapsed) <= ARCADE_WARNING_SECONDS
	return RoundClock.is_closing(elapsed)


func car_name(id: int) -> String:
	return "You" if id == player_id else str(car_specs[id].name)


## The name, and for a bot what sort of driver it is and what it came in.
func car_title(id: int) -> String:
	var spec: Dictionary = car_specs[id]
	var who := BotPersonality.name_of(BotPersonality.clean(spec.get("driver")))
	return car_name(id) if who.is_empty() else "%s (%s, %s)" % [car_name(id), who.to_lower(), CarBodyBuilder.style_name(int(spec.get("style", 0)))]


func personality_name() -> String:
	return PERSONALITY_NAMES[personality]


# --- Spawning ---------------------------------------------------------------

const GRID_COLUMNS := 4
const GRID_LATERAL_SPACING := 3.2
const GRID_ROW_SPACING := 8.0


## Ahead of the truck on the hill, behind the line for a race, round the edge
## facing the middle for a derby.
func _start_place(slot: int) -> Transform3D:
	match contest:
		Contest.RACE, Contest.ARCADE:
			return _grid_transform(_track.lap_length() - 6.0, slot)
		Contest.MONSTER:
			return _track.global_transform * StuntCourse.truck_place(slot, _contestants())
		Contest.DERBY:
			var place := _track.transform_at(_track.lap_length() * (slot + 0.5) / _contestants(), 5.0)
			return Transform3D(Basis.looking_at(-place.basis.x, Vector3.UP), place.origin)
	var head_start := LONG_HEAD_START / _track.lap_length() if _is_long() else TRUCK_HEAD_START_LAPS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--head-start="):  # test hook: 0.1 = just up the road
			head_start = clampf(float(arg.get_slice("=", 1)), 0.05, 0.95)
	# The back row stays clear of the truck, however short the lap.
	var ahead := maxf((1.0 - head_start) * _track.lap_length(), (car_specs.size() - 1) / GRID_COLUMNS * _row_spacing() + 7.0)
	return _grid_transform(_track.lap_fraction(rig.front_bumper(), rig.truck) * _track.lap_length() + ahead, slot)


func _grid_transform(front_row: float, slot: int) -> Transform3D:
	var row := slot / GRID_COLUMNS
	var column := slot % GRID_COLUMNS
	var columns := mini(GRID_COLUMNS, car_specs.size() - row * GRID_COLUMNS)
	var lateral := (column - (columns - 1) * 0.5) * GRID_LATERAL_SPACING
	return _track.transform_at(front_row - row * _row_spacing(), lateral)


## Room for the longest car there.
func _row_spacing() -> float:
	var longest := 0.0
	for spec in car_specs:
		longest = maxf(longest, CarCatalog.length_of(int(spec.get("style", 0))))
	return maxf(GRID_ROW_SPACING, longest + 2.5)


## Fisher-Yates with the round's generator, so host and replays agree.
static func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = items[i]
		items[i] = items[j]
		items[j] = tmp


func _spawn_car(xform: Transform3D, spec: Dictionary) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = "Car%d" % cars.size()
	car.paint = spec.get("paint", Color.WHITE)
	car.body_style = int(spec.get("style", 0))
	car.number = int(spec.get("number", 0))
	car.tires = clampi(int(spec.get("tires", 0)), 0, Tires.NAMES.size() - 1)
	car.accessories = AccessoryCatalog.clean(spec.get("accessories"))
	car.job = PaintCatalog.clean(spec.get("job"))
	car.horn_sound = HornCatalog.clean(spec.get("horn"))
	car.transform = xform.translated(Vector3.UP * Car.drop_height(car.body_style))
	if mode == Mode.CLIENT:
		car.damage_enabled = false  # the host owns damage
		car.show_damage = true
	add_child(car)
	if contest == Contest.ARCADE:
		ArcadeRace.tune(car)
	if mode == Mode.OFFLINE and spec.has("health"):
		car.arrive_damaged(spec.health)
	if contest == Contest.DERBY and mode != Mode.CLIENT:
		car.impacted.connect(_on_derby_impact.bind(cars.size()))
	# Only where trucks run is a car anything but a solid box to them.
	if contest == Contest.MONSTER or _has_trucks():
		if not CarCatalog.is_monster(car.body_style):
			FlatMetal.install(car, spec.kind != "junk")
			if mode != Mode.CLIENT:
				car.flattened.connect(_on_flattened.bind(cars.size()))
	cars.append(car)
	return car


func _has_trucks() -> bool:
	return car_specs.any(func(spec): return CarCatalog.is_monster(int(spec.style)))


## An old car with no engine in it, to be driven over.
func _spawn_junk(id: int, spec: Dictionary) -> void:
	var place := _track.global_transform * StuntCourse.junk_place(id - _contestants())
	var car := _spawn_car(place, spec)
	car.name = "Junk%d" % id
	(car.get_node(^"DamageVisuals") as DamageVisuals).cold = true
	var cab := car.get_node_or_null(^"Details/Cab") as CabInterior
	if cab != null and cab.driver != null:
		cab.driver.visible = false  # nobody's in it
	var state := car.get_damage_state()
	state[Car.Zone.ENGINE] = 0
	state[Car.Zone.RADIATOR] = 0
	car.set_damage_state(state)
	car.set_gear_request(0)
	car.set_driver_input(0.0, 1.0, 0.0, true)  # rusted solid
	if mode == Mode.CLIENT:
		car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		car.freeze = true


func _attach_driver(car: Car, spec: Dictionary, id: int) -> void:
	var is_local: bool = id == player_id and spec.kind == "human"
	if is_local and "--autopilot=chase" in OS.get_cmdline_user_args():
		# Test hook: the local car is driven by a bot (boards and rides).
		player = car
		car.can_sleep = false
		_attach_bot(car)
		return
	if is_local:
		player = car
		car.can_sleep = false
		var driver := _attach(car, PLAYER_DRIVER, "PlayerDriver")
		driver.reset_requested.connect(_on_reset_requested)
		return
	if mode == Mode.CLIENT:
		car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		car.freeze = true
	elif spec.kind == "human":
		car.can_sleep = false
		var remote := _attach(car, NET_INPUT_DRIVER, "NetInputDriver")
		remote.peer = int(spec.peer)
		remote.reset_requested.connect(respawn_car.bind(car))
		remote.item_used.connect(func(back):
			if arcade != null:
				arcade.use(id, back))
	else:
		var bot := _attach_bot(car)
		bot.stuck.connect(respawn_car.bind(car))
		bot.aggression = _bot_rng.randf_range(0.2, 1.0) if _rival_skill < 0.0 else clampf(_rival_skill + _bot_rng.randf_range(-0.2, 0.2), 0.0, 1.0)
		var side := 1.0 if _bot_rng.randf() < 0.5 else -1.0
		# A spread of lines, mostly in and around the packed groove.
		bot.favourite_lane = _bot_rng.randf_range(-5.0, 3.0)
		match contest:
			Contest.HILL:
				bot.charge_side = side
			Contest.RACE, Contest.ARCADE:
				bot.skill = _bot_rng.randf_range(0.88, 1.02) if _rival_skill < 0.0 else lerpf(0.84, 1.0, _rival_skill) + _bot_rng.randf_range(0.0, 0.04)
			Contest.DERBY:
				bot.rng.seed = _bot_rng.randi()
				bot.rules = derby
				bot.id = id
			Contest.MONSTER:
				bot.rng.seed = _bot_rng.randi()
		_take_on(bot, BotPersonality.clean(spec.get("driver")))


## Puts somebody in particular at the wheel, if the field says who.
func _take_on(bot: Node, driver: int) -> void:
	if driver < 0:
		return
	var who := BotPersonality.of_skill(driver, _rival_skill) if _rival_skill >= 0.0 else BotPersonality.of(driver, _level)
	bot.aggression = clampf(who.aggression + _bot_rng.randf_range(-0.08, 0.08), 0.0, 1.0)
	# Not two alike, either.
	var pace := who.pace + _bot_rng.randf_range(-0.015, 0.015)
	if contest == Contest.RACE or contest == Contest.ARCADE:
		bot.skill = pace
	else:
		bot.pace = pace / BotPersonality.TYPICAL_PACE
	bot.take_on(who, _bot_rng.randi())


func _attach_bot(car: Car) -> Node:
	var bot: Node
	match contest:
		Contest.RACE, Contest.ARCADE:
			bot = _attach(car, RACER_DRIVER, "Racer")
		Contest.DERBY:
			bot = _attach(car, DERBY_DRIVER, "Derby")
		Contest.MONSTER:
			bot = _attach(car, FREESTYLE_DRIVER, "Freestyle")
		_:
			bot = _attach(car, CHASER_DRIVER, "Chaser")
			bot.truck = rig.truck
			bot.trailer = rig.trailer
	bot.track = _track
	return bot


func _attach(car: Node, script: Script, node_name: String) -> Node:
	var node := Node.new()
	node.set_script(script)
	node.name = node_name
	car.add_child(node)
	return node


## Spectator targets: the trailer if there is one, then every car still
## running. Left/right cycles through them.
func spectate_targets() -> Array:
	var targets: Array = [rig.trailer] if rig != null else []
	for car in cars:
		if car.is_alive():
			targets.append(car)
	return targets


func spectate_name() -> String:
	var target: Node = _camera.target
	if target == player:
		return ""
	return "the trailer" if rig != null and target == rig.trailer else car_name(cars.find(target))


func _cycle_spectate(step: int) -> void:
	var targets := spectate_targets()
	if targets.is_empty():
		return
	_spectate_index = posmod(_spectate_index + step, targets.size())
	_camera.target = targets[_spectate_index]


func _on_reset_requested() -> void:
	if mode == Mode.CLIENT:
		net.request_reset()
	else:
		respawn_car(player)


## Puts a car back on the track where it is, or well behind the trailer if
## that spot is taken by the truck rig. In the derby it's only put back on its
## wheels.
func respawn_car(car: Car) -> void:
	if not car.is_alive():
		return
	if contest in [Contest.DERBY, Contest.MONSTER]:
		_right_car(car)
		freestyle.righted(cars.find(car))
		return
	var lap := _track.lap_length()
	var here := _track.lap_fraction(car.global_position, car) * lap
	if rig != null:
		var truck_front := _track.lap_fraction(rig.front_bumper(), rig.truck) * lap
		var behind_truck := fposmod(truck_front - here, lap)
		const RIG_LENGTH := 26.0  # truck + tongue + deck + ramp, metres
		if behind_truck < RIG_LENGTH + 6.0:
			here = truck_front - RIG_LENGTH - 14.0
	var lateral := 4.0 if car.get_instance_id() % 2 == 0 else -4.0
	# Step back along the track until the spot is clear of other bodies, so a
	# pile-up doesn't respawn cars on top of each other.
	for attempt in 12:
		var xform := _track.transform_at(here - attempt * 7.0, lateral if attempt % 2 == 0 else -lateral)
		if _spot_is_clear(xform, car):
			_track.place(car, here - attempt * 7.0)
			car.respawn(xform)
			return
	_track.place(car, here)
	car.respawn(_track.transform_at(here, lateral))


## Nobody gets towed out of trouble in a derby, but a car that's on its side,
## on its roof or hung up on something gets tipped back.
func _right_car(car: Car) -> void:
	var grounded := range(4).filter(func(wheel): return car.is_wheel_in_contact(wheel)).size()
	# On its side, the wheels can be touching a wall or another car.
	const UPRIGHT := 0.7  # about 45 degrees
	if car.linear_velocity.length() > 2.0 or (grounded >= 3 and car.global_basis.y.y > UPRIGHT):
		return
	var nose := -car.global_basis.z
	nose.y = 0.0
	if nose.length() < 0.1:
		nose = Vector3.FORWARD
	var at := _track.track_coords(_track.to_local(car.global_position))
	var half := _track.track_width * 0.5 - 2.0
	car.respawn(Transform3D(Basis.looking_at(nose, Vector3.UP), _track.transform_at(at.x, clampf(at.y, -half, half)).origin))


func _spot_is_clear(xform: Transform3D, ignore: Car) -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(4.2, 1.8, 6.4) if CarCatalog.is_monster(ignore.body_style) else Vector3(2.6, 1.4, 5.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = xform.translated(Vector3.UP * 1.0)
	query.exclude = [ignore.get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 8):
		if hit.collider is RigidBody3D:
			return false
	return true
