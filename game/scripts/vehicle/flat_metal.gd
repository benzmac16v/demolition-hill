# SPDX-License-Identifier: GPL-3.0-or-later
# A car that a monster truck can climb on and press flat. The physics
# (dh::damage::TopCrush in DHVehicle) folds a grid of columns standing as tall as
# the bodywork; this builds that grid from the car's meshes, has DamageVisuals
# draw the metal as it goes down, and lowers the cabin's collision box with it.
#
# Only put on where trucks run: cars without one are solid boxes to everybody,
# as they always were.
class_name FlatMetal
extends Node

## Something drove over it and there is more to draw (and to tell clients).
signal flatter

## The drawn metal follows this often, seconds, and only once a column has gone
## this much further, metres.
const DRAW_EVERY := 0.1
const WORTH_DRAWING := 0.012
const LOWEST_CABIN := 0.12  # m, the box for the cabin

var _car: Car
var _drawn := PackedFloat32Array()
var _dirty := false
var _wait := 0.0
var _cabin: CollisionShape3D
var _cabin_height := 0.0
var _cabin_at := 0.0


## Call once the car is in the tree. `caged`: with a roll cage in it, as the
## cars that race have; junk has none.
static func install(car: Car, caged: bool) -> FlatMetal:
	var node := FlatMetal.new()
	node.name = "FlatMetal"
	node._car = car
	car.set_top(heights_of(car), caged)
	car.add_child(node)
	return node


static func of(car: Node) -> FlatMetal:
	return car.get_node_or_null(^"FlatMetal") as FlatMetal


## How high the bodywork stands at each of the physics' places.
static func heights_of(car: Car) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	var skins: Array[MeshInstance3D] = []
	for path in [^"Body", ^"Cabin"]:
		var skin := car.get_node_or_null(path) as MeshInstance3D
		if skin != null:
			skins.append(skin)
	skins.append_array(CarBodyBuilder.panels_of(car))
	for skin in skins:
		if skin.mesh == null or skin.mesh.get_surface_count() == 0:
			continue
		var arrays := skin.mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		heights = DHVehicle.top_of(heights, arrays[Mesh.ARRAY_VERTEX], indices, car.global_transform.affine_inverse() * skin.global_transform, car.body_size)
	return heights


func _ready() -> void:
	_drawn = _car.get_top_crush()
	_car.flattened.connect(func(_point: Vector3, _volume: float, _damage: float): _dirty = true)
	_cabin = _car.get_node_or_null(^"CabinCollider") as CollisionShape3D
	if _cabin != null:
		_cabin_height = (_cabin.shape as BoxShape3D).size.y
		_cabin_at = _cabin.position.y


## The host's word on how flat it is. Never makes it taller.
func hear(state: PackedByteArray) -> void:
	_car.set_top_state(state)
	_dirty = true


func _physics_process(delta: float) -> void:
	_wait -= delta
	if not _dirty or _wait > 0.0:
		return
	_wait = DRAW_EVERY
	_dirty = false
	var now := _car.get_top_crush()
	var further := 0.0
	for i in now.size():
		further = maxf(further, now[i] - _drawn[i])
	if further < WORTH_DRAWING:
		return
	var visuals := _car.get_node_or_null(^"DamageVisuals") as DamageVisuals
	if visuals != null:
		visuals.flatten(_drawn, now)
	_drawn = now
	if _cabin != null:
		var box := _cabin.shape as BoxShape3D
		var tall := maxf(_cabin_height - _car.get_roof_drop(), LOWEST_CABIN)
		box.size.y = tall
		_cabin.position.y = _cabin_at - (_cabin_height - tall) * 0.5
	flatter.emit()
