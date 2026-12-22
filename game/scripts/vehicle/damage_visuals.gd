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

## Meshes (relative to the car) that crumple and deform.
@export var crush_nodes: Array[NodePath] = [^"../Body", ^"../Cabin"]
## Bolted-on parts (bumpers, grille, lamps) that bend with the body.
@export var detail_root: NodePath = ^"../Details"
## Hood position for smoke/steam, car local.
@export var hood_point := Vector3(0.0, 0.45, -1.9)
## Half the car's length: the crumple zones at each end give more.
@export var half_length := 2.72
## Vertices one car may crush per frame; a big hit finishes over a few
## frames instead of hitching one (Steam Deck budget).
const VERTEX_BUDGET := 6000

var _car: DHVehicle
var _meshes: Array[Dictionary] = []  # see _make_crushable
var _next_mesh := 0  # round-robin start, so no mesh starves
var _smoke: GPUParticles3D
var _steam: GPUParticles3D
var _smoke_material: ParticleProcessMaterial
var _base_paint := Color.WHITE


func _ready() -> void:
	_car = get_parent() as DHVehicle
	for path in crush_nodes:
		var instance := get_node_or_null(path) as MeshInstance3D
		if instance != null and (instance.mesh is BoxMesh or instance.mesh is ArrayMesh):
			_meshes.append(_make_crushable(instance, false))
	var details := get_node_or_null(detail_root)
	if details != null:
		for node in details.find_children("*", "MeshInstance3D", true, false):
			var instance := node as MeshInstance3D
			if instance.mesh is ArrayMesh:
				_meshes.append(_make_crushable(instance, instance.name == "Lamps"))
	_smoke = _make_particles(Color(0.35, 0.35, 0.35, 0.6), 24, 2.2)
	_smoke_material = _smoke.process_material
	_steam = _make_particles(Color(0.95, 0.95, 0.95, 0.5), 16, 1.0)
	_car.impacted.connect(_on_impacted)
	_car.destroyed.connect(_refresh_effects)


func _process(_delta: float) -> void:
	_refresh_effects()
	_apply_pending()


## Paint colour the grime is blended onto (set by Car).
func set_base_paint(color: Color) -> void:
	_base_paint = color
	_refresh_paint()


func _on_impacted(local_point: Vector3, local_normal: Vector3, impulse: float, damage: float) -> void:
	if damage <= 0.0:
		return
	# The contact normal points into this car; crush along it.
	var push := local_normal.normalized() if local_normal.length_squared() > 0.01 else -local_point.normalized()
	# Seeded from the contact so a network client folds the metal the same way.
	var seed_value := hash(Vector3i(local_point * 100.0))
	var hit := {
		"point": local_point,
		"push": push,
		"depth": clampf(damage * 0.016, 0.04, 0.5),
		"radius": clampf(0.45 + impulse / 30000.0, 0.45, 1.5),
		"seed": seed_value,
	}
	for entry in _meshes:
		(entry.hits as Array).append(hit)


## Crushes meshes by their queued hits, within this frame's vertex budget,
## rebuilding each changed mesh once.
func _apply_pending() -> void:
	var budget := VERTEX_BUDGET
	var changed := false
	for step in _meshes.size():
		if budget <= 0:
			break
		var index := (_next_mesh + step) % _meshes.size()
		var entry: Dictionary = _meshes[index]
		var hits: Array = entry.hits
		if hits.is_empty():
			continue
		var to_mesh: Transform3D = (entry.to_car as Transform3D).affine_inverse()
		var current: PackedVector3Array = entry.current
		var colors: PackedColorArray = entry.colors
		var moved := false
		for hit in hits:
			var point: Vector3 = to_mesh * (hit.point as Vector3)
			var push: Vector3 = (to_mesh.basis * (hit.push as Vector3)).normalized()
			if entry.lamps:
				# Lenses in the thick of it shatter and go dark.
				colors = DHCrush.break_colors(current, colors, point, push, hit.depth, hit.radius, 0.45)
			var crushed := DHCrush.crush(current, entry.original, point, push, hit.depth, hit.radius, hit.seed, half_length)
			if not crushed.is_empty():
				current = crushed
				moved = true
		hits.clear()
		budget -= current.size()
		_next_mesh = (index + 1) % _meshes.size()
		if moved:
			entry.current = current
			entry.colors = colors
			_rebuild(entry)
			changed = true
	if changed:
		_refresh_paint()


func _make_crushable(instance: MeshInstance3D, lamps: bool) -> Dictionary:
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
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	return {
		"instance": instance,
		"mesh": mesh,
		"arrays": arrays,
		"original": vertices.duplicate(),
		"current": vertices,
		"colors": colors,
		"lamps": lamps and not colors.is_empty(),
		"to_car": _to_car(instance),
		"hits": [],
	}


## The instance's transform relative to the car (it may sit under Details).
func _to_car(node: Node3D) -> Transform3D:
	var xf := node.transform
	var parent := node.get_parent() as Node3D
	while parent != null and parent != _car:
		xf = parent.transform * xf
		parent = parent.get_parent() as Node3D
	return xf


func _rebuild(entry: Dictionary) -> void:
	var arrays: Array = entry.arrays
	var current: PackedVector3Array = entry.current
	arrays[Mesh.ARRAY_VERTEX] = current
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	# Light follows the dents: recompute the shading normals.
	var normals := DHCrush.normals(current, indices)
	arrays[Mesh.ARRAY_NORMAL] = normals
	if arrays[Mesh.ARRAY_TANGENT] != null:
		arrays[Mesh.ARRAY_TANGENT] = DHCrush.align_tangents(arrays[Mesh.ARRAY_TANGENT], normals)
	if entry.lamps:
		arrays[Mesh.ARRAY_COLOR] = entry.colors
	var mesh: ArrayMesh = entry.mesh
	var instance := entry.instance as MeshInstance3D
	var material := instance.material_override
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	instance.material_override = material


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
