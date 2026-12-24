# SPDX-License-Identifier: GPL-3.0-or-later
# Headlight beam for one car: a single wide spotlight for the pair, with no
# shadows, so sixteen of them stay cheap. It dims as the nose gets smashed
# and goes out when the car dies. Left out on the Low and Deck presets.
class_name CarLights
extends Node3D

const COLOR := Color(1.0, 0.86, 0.66)  # tired old sealed beams
const ENERGY := 3.0
const RANGE := 24.0

var _car: DHVehicle
var _beam: SpotLight3D
var _shown := -1.0


func _ready() -> void:
	_car = get_parent() as DHVehicle
	_beam = SpotLight3D.new()
	_beam.light_color = COLOR
	_beam.light_energy = ENERGY
	_beam.light_volumetric_fog_energy = 0.6
	_beam.light_specular = 0.4
	_beam.spot_range = RANGE
	_beam.spot_angle = 34.0
	_beam.spot_attenuation = 0.7
	_beam.spot_angle_attenuation = 1.6
	_beam.distance_fade_enabled = true
	_beam.distance_fade_begin = 70.0
	_beam.distance_fade_length = 20.0
	_beam.position = Vector3(0.0, 0.05, -2.85)
	_beam.rotation = Vector3(deg_to_rad(-3.5), 0.0, 0.0)
	add_child(_beam)


func _process(_delta: float) -> void:
	var left := strength(_car.get_zone_health(Car.Zone.FRONT), _car.is_alive())
	if left == _shown:
		return
	_shown = left
	_beam.light_energy = ENERGY * left
	var lenses := _car.get_node_or_null(^"Details/Lamps") as MeshInstance3D
	if lenses != null:
		# The lamp that's left is as bright as ever; the shader breaks the other.
		lenses.set_instance_shader_parameter("headlight", 1.0 if left > 0.0 else 0.0)
	_beam.visible = _beam.light_energy > 0.05


## Share of full brightness left for this much nose health (0-100): one lamp
## goes first, then the other.
static func strength(front_health: float, alive: bool) -> float:
	if not alive or front_health < 12.0:
		return 0.0
	return 0.5 if front_health < 45.0 else 1.0
