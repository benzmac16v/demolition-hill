# SPDX-License-Identifier: GPL-3.0-or-later
# Visual side of a car: places the wheel meshes from the native sim and holds
# the paint colour. Physics lives in DHVehicle (C++), driven by notifications,
# so overriding _ready/_physics_process here is safe.
class_name Car
extends DHVehicle

const WHEEL_NODES := ["Wheels/FL", "Wheels/FR", "Wheels/RL", "Wheels/RR"]
const DAMAGE_VISUALS := preload("res://scripts/vehicle/damage_visuals.gd")

## Damage zones (DHVehicle.get_zone_health).
enum Zone { FRONT, REAR, LEFT, RIGHT, ENGINE, RADIATOR, WHEEL_FL, WHEEL_FR, WHEEL_RL, WHEEL_RR }

@export var paint := Color(0.55, 0.12, 0.08):
	set(value):
		paint = value
		_apply_paint()

## Procedural body style (CarBodyBuilder.Style), or -1 to keep the scene's meshes.
@export var body_style := -1
## Number painted on the doors and roof.
@export var number := 0
## Engine pitch multiplier (the truck sounds deeper).
@export var engine_pitch := 1.0
## Add engine, tyre and crash sounds.
@export var audio_enabled := true

## Show dents and smoke even when the damage simulation is off (network
## clients, where the host simulates damage and replicates it).
var show_damage := false

var _wheels: Array[Node3D] = []
var _damage_visuals: Node


func _ready() -> void:
	for path in WHEEL_NODES:
		_wheels.append(get_node(path) as Node3D)
	if body_style >= 0:
		CarBodyBuilder.build(self, body_style, number, hash(name) ^ number)
	if audio_enabled:
		var audio := CarAudio.new()
		audio.name = "Audio"
		audio.pitch = engine_pitch
		add_child(audio)
	if damage_enabled or show_damage:
		_damage_visuals = DAMAGE_VISUALS.new()
		_damage_visuals.name = "DamageVisuals"
		add_child(_damage_visuals)
	_apply_paint()


func _process(_delta: float) -> void:
	for i in _wheels.size():
		_wheels[i].transform = get_wheel_transform(i)


## Puts the car upright at `xform` (raised slightly) and clears all motion.
func respawn(xform: Transform3D) -> void:
	var target := xform
	target.origin += Vector3.UP * 1.0
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	reset_dynamics()
	reset_physics_interpolation()


func _apply_paint() -> void:
	var body := get_node_or_null("Body") as MeshInstance3D
	if body == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = paint
	mat.vertex_color_use_as_albedo = true  # mismatched panels (CarBodyBuilder)
	mat.roughness = 0.75
	mat.metallic = 0.2
	body.material_override = mat
	# Built bodies have a painted cabin with dark window openings.
	var cabin := get_node_or_null("Cabin") as MeshInstance3D
	if cabin != null and body_style >= 0:
		cabin.material_override = mat
		cabin.set_surface_override_material(0, null)
	if _damage_visuals != null:
		_damage_visuals.set_base_paint(paint)
