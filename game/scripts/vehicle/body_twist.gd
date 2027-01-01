# SPDX-License-Identifier: GPL-3.0-or-later
# Shows the body twisting between its axles: a little on a sound car, plainly
# on a battered one. The simulation says how far (DHVehicle.get_body_twist);
# the bodywork's shaders do the bending (shaders/include/body_twist.gdshaderinc).
class_name BodyTwist
extends Node

## Smaller changes than this, radians per metre, aren't worth showing.
const STEP := 0.0004

var _car: DHVehicle
var _panels: Array[Dictionary] = []  # {mesh, place, painted, zone}, see _add
var _shown := 0.0


func _ready() -> void:
	_car = get_parent() as DHVehicle
	for path: NodePath in [^"Body", ^"Cabin", ^"Details", ^"Shadow"]:
		var node := _car.get_node_or_null(path) as Node3D
		if node == null:
			continue
		var meshes := node.find_children("*", "MeshInstance3D", true, false)
		if node is MeshInstance3D:
			meshes.append(node)
		for mesh: MeshInstance3D in meshes:
			_add(mesh)


func _process(_delta: float) -> void:
	show_twist(_car.get_body_twist() / maxf(_car.wheelbase, 1.0))


## Radians per metre along the car, + with the nose leaning right.
func show_twist(rate: float) -> void:
	if absf(rate - _shown) < STEP:
		return
	_shown = rate
	for panel in _panels:
		var mesh := panel.mesh as MeshInstance3D
		if not is_instance_valid(mesh):
			continue
		if panel.painted:
			var zone: Vector4 = panel.zone
			mesh.set_instance_shader_parameter("tear_zone", Vector4(zone.x, zone.y, rate, panel.place))
		else:
			mesh.set_instance_shader_parameter("body_twist", Vector2(rate, panel.place))


## Where a mesh sits on the car, as the shader reads it.
static func place_of(origin: Vector3) -> float:
	return roundf((origin.y + 10.0) * 100.0) + clampf((origin.z + 10.0) / 20.0, 0.0, 0.999)


func _add(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
		return
	var material := mesh.get_active_material(0) as ShaderMaterial
	if material == null or material.shader == null:
		return
	var path := material.shader.resource_path.get_file()
	var painted := path.begins_with("car_paint") or path.begins_with("car_panel") or path.begins_with("car_art")
	var bends := path in ["car_chrome.gdshader", "car_lamp.gdshader", "car_lamp_photo.gdshader", "car_trim.gdshader", "car_interior.gdshader", "car_interior_photo.gdshader", "car_shadow.gdshader"]
	if not painted and not bends:
		return
	var at := mesh.transform
	var parent := mesh.get_parent() as Node3D
	while parent != null and parent != _car:
		at = parent.transform * at
		parent = parent.get_parent() as Node3D
	var zone: Variant = mesh.get_instance_shader_parameter("tear_zone") if painted else null
	_panels.append({"mesh": mesh, "place": place_of(at.origin), "painted": painted,
		"zone": zone if zone is Vector4 else Vector4(-99.0, 99.0, 0.0, 0.0)})
