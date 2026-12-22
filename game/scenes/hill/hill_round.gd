# SPDX-License-Identifier: GPL-3.0-or-later
# One round of king of the hill: the AI truck tows the trailer around the
# oval, the players and bots try to ride it for a full lap.
#
# Modes:
#   OFFLINE - everything local (single player with bots).
#   HOST    - authoritative simulation; remote players' cars are driven by
#             their network inputs and RoundNet broadcasts snapshots.
#   CLIENT  - no authority: bodies are kinematic and follow snapshots, except
#             the local car, which is predicted (see RoundNet).
# Scoring is DHHillRules (C++) on the host/offline; clients read the
# replicated result through the same accessors (is_holding, winner, ...).
extends Node3D

enum Mode { OFFLINE, HOST, CLIENT }

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const CHASER_DRIVER := preload("res://scripts/vehicle/chaser_driver.gd")
const TRUCK_DRIVER := preload("res://scripts/vehicle/truck_driver.gd")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const ROUND_NET := preload("res://scripts/net/round_net.gd")
const BOT_PAINT := [Color(0.15, 0.25, 0.45), Color(0.5, 0.45, 0.2), Color(0.2, 0.35, 0.2), Color(0.45, 0.2, 0.35)]
const PERSONALITY_NAMES := ["calm", "twitchy", "lead-foot"]
const MAX_CARS := 16

@export var bot_count := 3
@export var truck_start_distance := 75.0
@export var round_seed := 0  # 0 = random

var mode := Mode.OFFLINE
## Car specs, index = car id: {"kind": "human"|"bot", "peer": int, "name": String, "paint": Color}
var car_specs: Array = []
var rig: TruckRig
var cars: Array[Car] = []
var player: Car
var player_id := 0
var rules := DHHillRules.new()
var personality: TruckBehavior.Personality
var net: Node  # RoundNet in HOST/CLIENT

## Replicated scoring (CLIENT), written by RoundNet.
var replicated := {"finished": false, "winner": -1, "second": -1, "hold": PackedFloat32Array(), "holding": PackedByteArray(), "lapped": PackedByteArray()}

var _truck_lap := DHLapProgress.new()
var _car_laps: Array[DHLapProgress] = []

@onready var _track: OvalTrack = $Track
@onready var _camera: Camera3D = $ChaseCamera
@onready var _hud: CanvasLayer = $Hud
@onready var _overlay: CanvasLayer = $Overlay


func _ready() -> void:
	_apply_config(Game.round_config)
	var rng := RandomNumberGenerator.new()
	if round_seed != 0:
		rng.seed = round_seed
	else:
		rng.randomize()

	rig = TruckRig.spawn(self, _track.transform_at(truck_start_distance))
	personality = TruckBehavior.random_personality(rng)
	var truck_driver: Node = null
	if mode != Mode.CLIENT:
		truck_driver = _attach(rig.truck, TRUCK_DRIVER, "TruckDriver")
		truck_driver.setup(_track, rng.randi(), personality, rig)

	var tail := truck_start_distance - 24.0  # just behind the ramp
	for i in car_specs.size():
		var spec: Dictionary = car_specs[i]
		var lateral := 3.0 if i % 2 == 0 else -3.0
		var car := _spawn_car(_track.transform_at(tail - 10.0 - 7.0 * i, lateral), spec)
		_attach_driver(car, spec, i)

	if mode == Mode.CLIENT:
		rig.truck.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rig.truck.freeze = true
		rig.trailer.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rig.trailer.freeze = true
	else:
		truck_driver.riders = cars

	# Everyone starts on the lead lap, behind the truck.
	var truck_fraction := _track.lap_fraction(rig.front_bumper())
	_truck_lap.reset(truck_fraction)
	for car in cars:
		var lag := fposmod(truck_fraction - _track.lap_fraction(car.global_position), 1.0)
		var lap := DHLapProgress.new()
		lap.reset(truck_fraction - lag)
		_car_laps.append(lap)

	if mode != Mode.OFFLINE:
		net = ROUND_NET.new()
		net.name = "RoundNet"
		add_child(net)
		net.setup(self)

	_camera.target = player
	player.destroyed.connect(_on_player_destroyed)
	_camera.global_position = player.global_position + Vector3(0, 3, 8)
	_hud.car = player
	_hud.track = _track
	_overlay.setup(self)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--report-after="):
			get_tree().create_timer(clampf(float(arg.get_slice("=", 1)), 1.0, 600.0)).timeout.connect(_report_and_quit)


## Test hook: prints a one-line JSON summary of the round and quits.
func _report_and_quit() -> void:
	var report := {
		"mode": Mode.keys()[mode],
		"cars": cars.size(),
		"player_id": player_id,
		"player_pos": [player.global_position.x, player.global_position.y, player.global_position.z],
		"player_speed": player.linear_velocity.length(),
		"truck_pos": [rig.truck.global_position.x, rig.truck.global_position.z],
		"truck_speed": rig.truck.linear_velocity.length(),
		"snapshots": net.snapshots_received if net != null else 0,
		"inputs": net.inputs_received if net != null else 0,
		"mean_correction_m": (net.correction_error_sum / maxi(net.corrections, 1)) if net != null else 0.0,
		"max_correction_m": net.correction_error_max if net != null else 0.0,
		"hard_snaps": net.hard_snaps if net != null else 0,
		"boardings": net.boardings if net != null else 0,
		"best_hold": net.best_hold if net != null else 0.0,
		"finished": is_finished(),
		"winner": winner(),
		"rtt_ms": net._rtt_ms if net != null else 0.0,
		"remote_car_speeds": cars.map(func(c): return snappedf(c.linear_velocity.length(), 0.1)),
	}
	print("ROUND_REPORT ", JSON.stringify(report))
	get_tree().quit()


func _apply_config(config: Dictionary) -> void:
	mode = config.get("mode", Mode.OFFLINE)
	if config.has("seed"):
		round_seed = int(config.seed)
	var specs: Array = config.get("cars", [])
	if specs.is_empty():
		specs = [{"kind": "human", "peer": 1, "name": "You", "paint": Color(0.6, 0.1, 0.07)}]
		for i in bot_count:
			specs.append({"kind": "bot", "peer": 0, "name": "Bot%d" % (i + 1), "paint": BOT_PAINT[i % BOT_PAINT.size()]})
	car_specs = specs.slice(0, MAX_CARS)
	var local_peer: int = Net.local_id() if mode != Mode.OFFLINE else 1
	player_id = 0
	for i in car_specs.size():
		if car_specs[i].kind == "human" and car_specs[i].peer == local_peer:
			player_id = i


func _physics_process(_delta: float) -> void:
	if mode == Mode.CLIENT:
		return
	_truck_lap.update(_track.lap_fraction(rig.front_bumper()))
	var ids := PackedInt32Array()
	var alive := PackedInt32Array()
	var totals := PackedFloat64Array()
	var on_trailer := PackedInt32Array()
	for i in cars.size():
		_car_laps[i].update(_track.lap_fraction(cars[i].global_position))
		ids.append(i)
		alive.append(1 if cars[i].is_alive() else 0)
		totals.append(_car_laps[i].get_total())
		on_trailer.append(1 if rig.trailer.carries(cars[i]) else 0)
	rules.update(_truck_lap.get_total(), ids, alive, totals, on_trailer)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart_round") and is_finished() and mode != Mode.CLIENT:
		Game.restart_round()
	elif event.is_action_pressed("pause"):
		Game.return_to_menu()


# --- Scoring accessors (work in every mode) -------------------------------

func is_finished() -> bool:
	return replicated.finished if mode == Mode.CLIENT else rules.is_finished()


func winner() -> int:
	return replicated.winner if mode == Mode.CLIENT else rules.get_winner()


func second() -> int:
	return replicated.second if mode == Mode.CLIENT else rules.get_second()


func is_holding(id: int) -> bool:
	if mode == Mode.CLIENT:
		return id < replicated.holding.size() and replicated.holding[id] != 0
	return rules.is_holding(id)


func hold_progress(id: int) -> float:
	if mode == Mode.CLIENT:
		return replicated.hold[id] if id < replicated.hold.size() else 0.0
	return rules.get_hold_progress(id)


func is_lapped(id: int) -> bool:
	if mode == Mode.CLIENT:
		return id < replicated.lapped.size() and replicated.lapped[id] != 0
	return DHLapProgress.is_lapped(_car_laps[id].get_total(), _truck_lap.get_total())


func truck_lap_total() -> float:
	return _truck_lap.get_total()


func car_name(id: int) -> String:
	return "You" if id == player_id else str(car_specs[id].name)


func personality_name() -> String:
	return PERSONALITY_NAMES[personality]


# --- Spawning ---------------------------------------------------------------

func _spawn_car(xform: Transform3D, spec: Dictionary) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = "Car%d" % cars.size()
	car.paint = spec.get("paint", Color.WHITE)
	car.transform = xform.translated(Vector3.UP * 0.8)
	if mode == Mode.CLIENT:
		car.damage_enabled = false  # the host owns damage
		car.show_damage = true
	add_child(car)
	cars.append(car)
	return car


func _attach_driver(car: Car, spec: Dictionary, id: int) -> void:
	var is_local: bool = id == player_id and spec.kind == "human"
	if is_local and "--autopilot=chase" in OS.get_cmdline_user_args():
		# Test hook: the local car is driven by the chaser bot (boards and rides).
		player = car
		car.can_sleep = false
		var bot := _attach(car, CHASER_DRIVER, "Chaser")
		bot.truck = rig.truck
		bot.trailer = rig.trailer
		bot.track = _track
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
	else:
		var chaser := _attach(car, CHASER_DRIVER, "Chaser")
		chaser.truck = rig.truck
		chaser.trailer = rig.trailer
		chaser.track = _track
		chaser.stuck.connect(respawn_car.bind(car))


func _attach(car: Node, script: Script, node_name: String) -> Node:
	var node := Node.new()
	node.set_script(script)
	node.name = node_name
	car.add_child(node)
	return node


func _on_player_destroyed() -> void:
	# Spectate the action on the trailer.
	_camera.target = rig.trailer


func _on_reset_requested() -> void:
	if mode == Mode.CLIENT:
		net.request_reset()
	else:
		respawn_car(player)


## Puts a car back on the track where it is, or well behind the trailer if
## that spot is taken by the truck rig.
func respawn_car(car: Car) -> void:
	if not car.is_alive():
		return
	var lap := _track.lap_length()
	var here := _track.lap_fraction(car.global_position) * lap
	var truck_front := _track.lap_fraction(rig.front_bumper()) * lap
	var behind_truck := fposmod(truck_front - here, lap)
	const RIG_LENGTH := 26.0  # truck + tongue + deck + ramp, metres
	if behind_truck < RIG_LENGTH + 6.0:
		here = truck_front - RIG_LENGTH - 14.0
	var lateral := 4.0 if car.get_instance_id() % 2 == 0 else -4.0
	car.respawn(_track.transform_at(here, lateral))
