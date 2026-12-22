# SPDX-License-Identifier: GPL-3.0-or-later
# Cosmetic damage for a Car: crushes the body meshes around each impact,
# grimes the paint as body zones wear down, and adds engine smoke / radiator
# steam. Purely visual and driven by the car's `impacted` signal, so on a
# network client it can run from replicated impact events.
class_name DamageVisuals
extends Node3D

const ZONE_FRONT := 0
const ZONE_REAR := 1
const ZONE_LEFT := 2
const ZONE_RIGHT := 3
const ZONE_ENGINE := 4
const ZONE_RADIATOR := 5

## Meshes (relative to the car) that crumple.
@export var crush_nodes: Array[NodePath] = [^"../Body", ^"../Cabin"]
## Deepest a single vertex can be pushed in from its original spot, metres.
@export var max_crush := 0.35
## Hood position for smoke/steam, car local.
@export var hood_point := Vector3(0.0, 0.45, -1.9)

var _car: DHVehicle
var _meshes: Array[Dictionary] = []  # {instance, mesh, original, current, arrays, to_car}
var _smoke: GPUParticles3D
var _steam: GPUParticles3D
var _smoke_material: ParticleProcessMaterial
var _base_paint := Color.WHITE


func _ready() -> void:
	_car = get_parent() as DHVehicle
	for path in crush_nodes:
		var instance := get_node_or_null(path) as MeshInstance3D
		if instance != null and (instance.mesh is BoxMesh or instance.mesh is ArrayMesh):
			_meshes.append(_make_crushable(instance))
	_smoke = _make_particles(Color(0.35, 0.35, 0.35, 0.6), 24, 2.2)
	_smoke_material = _smoke.process_material
	_steam = _make_particles(Color(0.95, 0.95, 0.95, 0.5), 16, 1.0)
	_car.impacted.connect(_on_impacted)
	_car.destroyed.connect(_refresh_effects)


func _process(_delta: float) -> void:
	_refresh_effects()


## Paint colour the grime is blended onto (set by Car).
func set_base_paint(color: Color) -> void:
	_base_paint = color
	_refresh_paint()


func _on_impacted(local_point: Vector3, local_normal: Vector3, impulse: float, damage: float) -> void:
	if damage <= 0.0:
		return
	var depth := clampf(damage * 0.006, 0.02, 0.25)
	var radius := clampf(0.5 + impulse / 40000.0, 0.5, 1.4)
	# The contact normal points into this car; crush along it.
	var push := local_normal.normalized() if local_normal.length_squared() > 0.01 else -local_point.normalized()
	for entry in _meshes:
		_crush(entry, local_point, push, depth, radius)
	_refresh_paint()


func _make_crushable(instance: MeshInstance3D) -> Dictionary:
	var arrays: Array
	if instance.mesh is ArrayMesh:
		# Already dense (built by CarBodyBuilder); keeps its vertex colours.
		arrays = (instance.mesh as ArrayMesh).surface_get_arrays(0)
	else:
		var box := instance.mesh as BoxMesh
		var dense := BoxMesh.new()
		dense.size = box.size
		dense.subdivide_width = 6
		dense.subdivide_height = 2
		dense.subdivide_depth = 14
		arrays = dense.surface_get_arrays(0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	instance.mesh = mesh
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	return {
		"instance": instance,
		"mesh": mesh,
		"arrays": arrays,
		"original": vertices.duplicate(),
		"current": vertices,
		"to_car": instance.transform,
	}


func _crush(entry: Dictionary, point: Vector3, push: Vector3, depth: float, radius: float) -> void:
	var to_car: Transform3D = entry.to_car
	var to_mesh := to_car.affine_inverse()
	var local_point := to_mesh * point
	var local_push := (to_mesh.basis * push).normalized()
	var original: PackedVector3Array = entry.original
	var current: PackedVector3Array = entry.current
	var changed := false
	for i in current.size():
		var distance := current[i].distance_to(local_point)
		if distance >= radius:
			continue
		var falloff := 1.0 - distance / radius
		var moved := current[i] + local_push * depth * falloff * falloff
		var offset := moved - original[i]
		if offset.length() > max_crush:
			moved = original[i] + offset.normalized() * max_crush
		current[i] = moved
		changed = true
	if not changed:
		return
	entry.current = current  # packed arrays are copied on assignment
	var arrays: Array = entry.arrays
	arrays[Mesh.ARRAY_VERTEX] = current
	var mesh: ArrayMesh = entry.mesh
	var material := (entry.instance as MeshInstance3D).material_override
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	(entry.instance as MeshInstance3D).material_override = material


func _make_particles(color: Color, amount: int, lifetime: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.emitting = false
	particles.local_coords = false
	particles.position = hood_point
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 25.0
	process.initial_velocity_min = 0.8
	process.initial_velocity_max = 1.6
	process.gravity = Vector3(0.0, 0.6, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.4
	process.color = color
	particles.process_material = process
	# Lit, soft puffs that billow as they rise.
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(1.0, 1.6))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	process.angle_min = -180.0
	process.angle_max = 180.0
	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 1.1)
	quad.material = CarEffects.puff_material()
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.draw_pass_1 = quad
	add_child(particles)
	return particles


func _refresh_effects() -> void:
	var engine := _car.get_zone_health(ZONE_ENGINE)
	var alive := _car.is_alive()
	_smoke.emitting = engine < 60.0 or not alive
	if _smoke.emitting:
		var darkness := clampf(1.0 - engine / 60.0, 0.0, 1.0)
		var grey := lerpf(0.45, 0.08, darkness if alive else 1.0)
		_smoke_material.color = Color(grey, grey, grey, 0.55 + 0.3 * darkness)
		_smoke.amount_ratio = 1.0 if not alive else clampf(0.3 + darkness, 0.3, 1.0)
	_steam.emitting = alive and _car.get_zone_health(ZONE_RADIATOR) <= 0.0


func _refresh_paint() -> void:
	var body := get_node_or_null(^"../Body") as MeshInstance3D
	if body == null:
		return
	var wear := 0.0
	for zone in [ZONE_FRONT, ZONE_REAR, ZONE_LEFT, ZONE_RIGHT]:
		wear += 1.0 - _car.get_zone_health(zone) / 100.0
	wear /= 4.0
	if body.material_override is ShaderMaterial:
		# Paint shader: scrapes through to steel as the panels take hits.
		body.set_instance_shader_parameter("wear", wear)
		var cabin := get_node_or_null(^"../Cabin") as MeshInstance3D
		if cabin != null and cabin.material_override == body.material_override:
			cabin.set_instance_shader_parameter("wear", wear * 0.6)
		return
	if not (body.material_override is StandardMaterial3D):
		return
	var rust := Color(0.23, 0.14, 0.09)
	var mat := body.material_override as StandardMaterial3D
	mat.albedo_color = _base_paint.lerp(rust, clampf(wear * 0.8, 0.0, 0.8))
	mat.roughness = lerpf(0.75, 0.95, wear)
