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

## Show dents and smoke even when the damage simulation is off (network
## clients, where the host simulates damage and replicates it).
var show_damage := false

var _wheels: Array[Node3D] = []
var _damage_visuals: Node


func _ready() -> void:
	for path in WHEEL_NODES:
		_wheels.append(get_node(path) as Node3D)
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
	mat.roughness = 0.75
	mat.metallic = 0.2
	body.material_override = mat
	if _damage_visuals != null:
		_damage_visuals.set_base_paint(paint)
