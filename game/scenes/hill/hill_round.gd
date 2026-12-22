# SPDX-License-Identifier: GPL-3.0-or-later
# One round of king of the hill: the AI truck tows the trailer around the
# oval, the player and bots try to ride it for a full lap. Scoring is done by
# DHHillRules (C++); this script gathers per-car state each physics tick.
extends Node3D

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const CHASER_DRIVER := preload("res://scripts/vehicle/chaser_driver.gd")
const TRUCK_DRIVER := preload("res://scripts/vehicle/truck_driver.gd")
const BOT_PAINT := [Color(0.15, 0.25, 0.45), Color(0.5, 0.45, 0.2), Color(0.2, 0.35, 0.2), Color(0.45, 0.2, 0.35)]
const PERSONALITY_NAMES := ["calm", "twitchy", "lead-foot"]

@export var bot_count := 3
@export var truck_start_distance := 75.0
@export var round_seed := 0  # 0 = random

var rig: TruckRig
var cars: Array[Car] = []
var player: Car
var rules := DHHillRules.new()
var personality: TruckBehavior.Personality

var _truck_lap := DHLapProgress.new()
var _car_laps: Array[DHLapProgress] = []

@onready var _track: OvalTrack = $Track
@onready var _camera: Camera3D = $ChaseCamera
@onready var _hud: CanvasLayer = $Hud
@onready var _overlay: CanvasLayer = $Overlay


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	if round_seed != 0:
		rng.seed = round_seed
	else:
		rng.randomize()

	rig = TruckRig.spawn(self, _track.transform_at(truck_start_distance))
	personality = TruckBehavior.random_personality(rng)
	var truck_driver := _attach(rig.truck, TRUCK_DRIVER, "TruckDriver")
	truck_driver.setup(_track, rng.randi(), personality, rig)

	var tail := truck_start_distance - 24.0  # just behind the ramp
	player = _spawn_car(_track.transform_at(tail - 10.0, -3.0), Color(0.6, 0.1, 0.07), "Player")
	player.can_sleep = false
	var driver := _attach(player, PLAYER_DRIVER, "PlayerDriver")
	driver.reset_requested.connect(_on_reset_requested)
	for i in bot_count:
		var lateral := 3.0 if i % 2 == 0 else -3.0
		var bot := _spawn_car(_track.transform_at(tail - 18.0 - 8.0 * i, lateral), BOT_PAINT[i % BOT_PAINT.size()], "Bot%d" % (i + 1))
		var chaser := _attach(bot, CHASER_DRIVER, "Chaser")
		chaser.truck = rig.truck
		chaser.trailer = rig.trailer
		chaser.track = _track
		chaser.stuck.connect(respawn_car.bind(bot))

	truck_driver.riders = cars
	# Everyone starts on the lead lap, behind the truck.
	var truck_fraction := _track.lap_fraction(rig.front_bumper())
	_truck_lap.reset(truck_fraction)
	for car in cars:
		var lag := fposmod(truck_fraction - _track.lap_fraction(car.global_position), 1.0)
		var lap := DHLapProgress.new()
		lap.reset(truck_fraction - lag)
		_car_laps.append(lap)

	_camera.target = player
	player.destroyed.connect(_on_player_destroyed)
	_camera.global_position = player.global_position + Vector3(0, 3, 8)
	_hud.car = player
	_hud.track = _track
	_overlay.setup(self)


func _physics_process(_delta: float) -> void:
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
	if event.is_action_pressed("restart_round") and rules.is_finished():
		get_tree().reload_current_scene()


func car_name(id: int) -> String:
	return "You" if id == 0 else cars[id].name


func is_lapped(id: int) -> bool:
	return DHLapProgress.is_lapped(_car_laps[id].get_total(), _truck_lap.get_total())


func personality_name() -> String:
	return PERSONALITY_NAMES[personality]


func _spawn_car(xform: Transform3D, paint: Color, car_name_value: String) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = car_name_value
	car.paint = paint
	car.transform = xform.translated(Vector3.UP * 0.8)
	add_child(car)
	cars.append(car)
	return car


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
	respawn_car(player)


## Puts a car back on the track where it is, or well behind the trailer if
## that spot is taken by the truck rig.
func respawn_car(car: Car) -> void:
	var lap := _track.lap_length()
	var here := _track.lap_fraction(car.global_position) * lap
	var truck_front := _track.lap_fraction(rig.front_bumper()) * lap
	var behind_truck := fposmod(truck_front - here, lap)
	const RIG_LENGTH := 26.0  # truck + tongue + deck + ramp, metres
	if behind_truck < RIG_LENGTH + 6.0:
		here = truck_front - RIG_LENGTH - 14.0
	var lateral := 4.0 if car.get_instance_id() % 2 == 0 else -4.0
	car.respawn(_track.transform_at(here, lateral))
