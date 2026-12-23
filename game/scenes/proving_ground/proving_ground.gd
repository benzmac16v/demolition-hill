# SPDX-License-Identifier: GPL-3.0-or-later
# M1 proving ground: one player car on the dirt oval, plus parked junkers to
# slam into. Used to tune driving feel.
extends Node3D

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const PLAYER_DRIVER := preload("res://scripts/vehicle/player_driver.gd")
const JUNKER_PAINT := [
	Color(0.15, 0.25, 0.45), Color(0.5, 0.45, 0.2), Color(0.2, 0.35, 0.2),
	Color(0.4, 0.4, 0.42), Color(0.45, 0.2, 0.35), Color(0.6, 0.35, 0.1),
]

@export var junker_count := 6

var player: Car

@onready var _track: RaceTrack = $Track
@onready var _camera: Camera3D = $ChaseCamera
@onready var _hud: CanvasLayer = $Hud


func _ready() -> void:
	player = _spawn_car(_track.transform_at(2.0, -3.0), Color(0.6, 0.1, 0.07), "Player")
	player.can_sleep = false
	var driver := Node.new()
	driver.set_script(PLAYER_DRIVER)
	driver.name = "PlayerDriver"
	player.add_child(driver)
	driver.reset_requested.connect(_on_reset_requested)

	var rng := RandomNumberGenerator.new()
	rng.seed = 1975
	var lap := _track.lap_length()
	for i in junker_count:
		var distance := lap * (i + 1) / (junker_count + 1)
		var xform := _track.transform_at(distance, rng.randf_range(-5.0, 5.0))
		xform = xform.rotated_local(Vector3.UP, rng.randf_range(-1.2, 1.2))
		_spawn_car(xform, JUNKER_PAINT[i % JUNKER_PAINT.size()], "Junker%d" % i)

	_camera.target = player
	_camera.global_position = player.global_position + Vector3(0, 3, 8)
	_hud.car = player
	_hud.track = _track


func _spawn_car(xform: Transform3D, paint: Color, car_name: String) -> Car:
	var car: Car = SEDAN.instantiate()
	car.name = car_name
	car.paint = paint
	car.transform = xform.translated(Vector3.UP * 0.8)
	add_child(car)
	return car


func _on_reset_requested() -> void:
	var distance := _track.lap_fraction(player.global_position, player) * _track.lap_length()
	player.respawn(_track.transform_at(distance))
