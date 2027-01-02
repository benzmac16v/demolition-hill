# SPDX-License-Identifier: GPL-3.0-or-later
# Cosmetic damage for a Car: crushes the body meshes around each impact,
# wears scrapes and cracked paint into a per-vertex damage mask the paint
# shader reads, and adds engine smoke / radiator steam. Purely visual and driven by the car's `impacted` signal, so on a
# network client it can run from replicated impact events.
class_name DamageVisuals
extends Node3D

## A panel took a new shape.
signal reshaped

## How far from the camera (m) smoke is at full strength.
const CLEAR_OF_SMOKE := 8.0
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
@export var half_width := 1.0
## Time all cars together may spend crushing metal in one frame. A pile-up
## finishes over the next few frames, car by car, instead of hitching one.
const BUDGET_USEC := 1200
## The same in a frame that has moved the cars too, which leaves less room.
const TIGHT_BUDGET_USEC := 700
## Dents shallower than this stay in the bodywork and don't reach the cab.
const CAB_DEPTH := 0.08
## A rub against a wall reports about ten times a second; the paint mask is
## rebuilt at most this often for rubs alone.
const SCRAPE_INTERVAL_MS := 100
## Lighter contacts than this don't mark the paint.
const SCRAPE_MIN_IMPULSE := 1200.0
## How far (radians) a panel must bend for its paint to be fully cracked.
const BEND_SCALE := 0.6
## Seconds after a hit by which the metal has finished folding: the bodywork is
## then drawn to where it ended up, give or take the slack (metres). A hit is
## drawn at once, before anyone knows how deep it will go.
const FOLDED_AFTER := 0.3
const FIT_SLACK := 0.05
const STRIPS := 5
## Furthest any point of a car may be drawn from its undamaged place, as a share
## of the car's length: further than the deepest dent goes.
const FURTHEST := 0.25
## Set on a mesh that debris on the track is using too.
const LENT := &"lent"
const MASK_FORMAT := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT

## Cars with hits still to show, in the order they get their turn.
static var _waiting: Array[DamageVisuals] = []
static var _worked_frame := -1
static var _last_tick := 0
static var _last_ticks := 0

## No engine in it, so nothing to smoke.
var cold := false

var _car: DHVehicle
var _meshes: Array[Dictionary] = []  # see _make_crushable
var _reported := false
var _next_mesh := 0  # round-robin start, so no mesh starves
var _smoke: GPUParticles3D
## New hits since the last frame.
var _hit := false
## Seconds until the drawn dents are fitted to the metal's, or 0 for no need.
var _fit_in := 0.0
## Engine, radiator and front health and alive, as last shown by smoke and steam.
var _shown_health := Vector4(-1.0, -1.0, -1.0, -1.0)
var _steam: GPUParticles3D
var _smoke_material: ParticleProcessMaterial
var _base_paint := Color.WHITE
var _nose: Array[PackedInt32Array] = []  # see _find_nose
## The modelled cars' metal folds like sheet; the plain ones' creases.
var _modelled := Photoreal.on("car")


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
			if not instance.mesh is ArrayMesh or instance is RunningGear or instance.get_parent() is Driver or instance.get_parent() is EngineBay:  # solid
				continue
			var entry := _make_crushable(instance, instance.name == "Lamps")
			if instance is CabInterior:
				entry.give = (instance as CabInterior).give()
			_meshes.append(entry)
	if Photoreal.on("dust"):
		_smoke = PhotoPlume.smoke(hood_point, CLEAR_OF_SMOKE)
		_steam = PhotoPlume.steam(hood_point, CLEAR_OF_SMOKE)
		add_child(_smoke)
		add_child(_steam)
	else:
		_smoke = _make_particles(Color(0.35, 0.35, 0.35, 0.6), 48, 2.6)
		_steam = _make_particles(Color(0.95, 0.95, 0.95, 0.5), 32, 1.2)
	_smoke_material = _smoke.process_material
	_car.impacted.connect(_on_impacted)
	_car.destroyed.connect(_refresh_effects)


func _process(delta: float) -> void:
	_refresh_effects()
	if _fit_in > 0.0:
		_fit_in -= delta
		if _fit_in <= 0.0 and not _fit():
			_fit_in = 0.05  # there's still metal to draw
	if _hit:
		_hit = false
		if not self in _waiting:
			_waiting.append(self)
	if _worked_frame != Engine.get_process_frames():
		_worked_frame = Engine.get_process_frames()
		var tick := Engine.get_physics_frames()
		var ticks := tick - _last_tick
		_work(budget_for(ticks, _last_ticks))
		_last_tick = tick
		_last_ticks = ticks


func _exit_tree() -> void:
	_waiting.erase(self)


## The corners a part was made with; empty if it can't be dented.
func corners_of(instance: MeshInstance3D) -> PackedVector3Array:
	for entry in _meshes:
		if entry.instance == instance:
			return entry.original
	return PackedVector3Array()


## Time for crushing in a frame that ran this many physics ticks, after one that
## ran `before`. A frame that had to fit in an extra tick is late already and
## leaves the metal to the next, except on a computer where they're all like that.
static func budget_for(ticks: int, before: int) -> int:
	if ticks == 1:
		return TIGHT_BUDGET_USEC
	return 0 if ticks > 1 and before < 2 else BUDGET_USEC


## The first car processed each frame does everyone's crushing, one mesh per
## car in turn, until the time is up.
static func _work(budget: int) -> void:
	var until := Time.get_ticks_usec() + budget
	for turn in _waiting.size() * 32:
		if _waiting.is_empty() or Time.get_ticks_usec() >= until:
			return
		var next: DamageVisuals = _waiting.pop_front()
		# A big panel waits for a frame with room for it, unless it's the first.
		if turn > 0 and Time.get_ticks_usec() + next._next_cost() > until:
			_waiting.push_front(next)
			return
		if next._apply_next():
			_waiting.append(next)


## Paint colour the grime is blended onto (set by Car).
func set_base_paint(color: Color) -> void:
	_base_paint = color
	_refresh_paint()


func _on_impacted(local_point: Vector3, local_normal: Vector3, impulse: float, damage: float) -> void:
	if not is_hit(local_point, local_normal, impulse, damage):
		_report("a hit at %s along %s, impulse %s, damage %s" % [local_point, local_normal, impulse, damage])
		return
	# The contact normal points into this car; crush along it.
	var push := local_normal.normalized() if local_normal.length_squared() > 0.01 else -local_point.normalized()
	if damage <= 0.0:
		# Too light to dent: a rub that wears the paint.
		if impulse >= SCRAPE_MIN_IMPULSE:
			var rub := {"point": local_point, "push": push, "scrape": clampf(impulse / 6000.0, 0.35, 1.0)}
			for entry in _meshes:
				if entry.painted:
					(entry.hits as Array).append(rub)
			_hit = true
		return
	# Seeded from the contact so a network client folds the metal the same way.
	var seed_value := hash(Vector3i(local_point * 100.0))
	var hit := {
		"point": local_point,
		"push": push,
		"depth": clampf(damage * 0.016, 0.04, 0.5),
		"radius": clampf(0.45 + impulse / 30000.0, 0.45, 1.5),
		"seed": seed_value,
		"scrape": 1.0,
	}
	for entry in _meshes:
		if hit.depth >= CAB_DEPTH or (entry.give as PackedFloat32Array).is_empty():
			(entry.hits as Array).append(hit)
	_hit = true
	_fit_in = FOLDED_AFTER


## Driven over: everything drawn comes down with the metal underneath, from one
## DHVehicle.get_top_crush() to a later one (see FlatMetal).
func flatten(from: PackedFloat32Array, to: PackedFloat32Array) -> void:
	for entry in _meshes:
		var hits: Array = entry.hits
		if not hits.is_empty() and hits[-1].has("flat_to"):
			hits[-1].flat_to = to  # not drawn yet: in one go
		else:
			hits.append({"flat_from": from, "flat_to": to})
	_hit = true


## Whether these can be a hit on a car at all: real numbers, somewhere on it and no
## harder than things hit each other here.
static func is_hit(point: Vector3, normal: Vector3, impulse: float, damage: float) -> bool:
	return point.is_finite() and normal.is_finite() and is_finite(impulse) and is_finite(damage) \
		and point.length() < 10.0 and normal.length() < 2.0 and impulse >= 0.0 and impulse < 1e7 and damage >= 0.0 and damage < 1000.0


## One line in the log for a shape or hit that can't be, the first time for a car.
func _report(what: String) -> void:
	if _reported:
		return
	_reported = true
	push_warning("Damage on %s (%s): turned down %s" % [_car.name, "following the host" if not _car.damage_enabled else "simulated here", what])


## Has every part follow the metal as the physics crushed it, so that cars touch
## where they look like touching. False if the body still has hits to show.
func _fit() -> bool:
	var body := _meshes.filter(func(entry: Dictionary) -> bool: return entry.instance.name == "Body")
	if body.is_empty() or not _car.crumple_zones:
		return true
	if not (body[0].hits as Array).is_empty():
		return false
	var half := _car.body_size * 0.5
	var dents := PackedFloat32Array()
	for face in 4:
		for strip in STRIPS:
			var along := (strip * 2.0 / (STRIPS - 1) - 1.0) * 0.95 * (half.x if face < 2 else half.y)
			dents.append(_car.get_dent(face, along))
	var fit := DHCrush.fit_outline(body[0].current, body[0].original, body[0].to_car, dents, half, FIT_SLACK)
	var depths := PackedFloat32Array()
	for dent in dents:
		depths.append(maxf(dent, 0.0) + FIT_SLACK)
	for share in fit:
		if absf(share - 1.0) > 0.05:
			for entry in _meshes:
				(entry.hits as Array).append({"fit": fit, "depths": depths, "half": half})
			_hit = true
			break
	return true


## How far the nose has been pushed in on the left, in the middle and on the
## right, metres: as drawn, so it's right for a car that somebody else simulates.
func nose_push() -> Vector3:
	for entry in _meshes:
		if entry.instance.name != "Body":
			continue
		if _nose.is_empty():
			_nose = _find_nose(entry.original)
		var push := Vector3.ZERO
		for third in 3:
			for i: int in _nose[third]:
				push[third] += (entry.current[i].z - entry.original[i].z) / (_nose[third] as PackedInt32Array).size()
		return push.max(Vector3.ZERO)
	return Vector3.ZERO


## The corners of the bodywork round the grille: left, middle and right.
static func _find_nose(points: PackedVector3Array) -> Array[PackedInt32Array]:
	const DEEP := 0.35
	const HIGH := 0.25
	const MIDDLE := 0.25
	var thirds: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	var front := INF
	for point in points:
		front = minf(front, point.z)
	for i in points.size():
		if points[i].z < front + DEEP and absf(points[i].y) < HIGH:
			thirds[0 if points[i].x < -MIDDLE else 2 if points[i].x > MIDDLE else 1].append(i)
	return thirds


## Old damage: dents for the health each side has lost, the same ones every
## time for the same car and damage. All of them show from the first frame:
## unlike a pile-up's, they mustn't be seen to appear.
func batter(health: PackedByteArray) -> void:
	const HARDEST := 30.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(health)
	for zone: int in [ZONE_FRONT, ZONE_REAR, ZONE_LEFT, ZONE_RIGHT]:
		var lost := 100.0 - health[zone]
		while lost > 4.0:
			var damage := minf(lost, rng.randf_range(12.0, HARDEST))
			lost -= damage
			var along := rng.randf_range(-0.8, 0.8)
			var out := Vector3.FORWARD if zone == ZONE_FRONT else Vector3.BACK
			var point := Vector3(along * 0.9 * half_width, 0.0, out.z * half_length)
			if zone == ZONE_LEFT or zone == ZONE_RIGHT:
				out = Vector3.LEFT if zone == ZONE_LEFT else Vector3.RIGHT
				point = Vector3(out.x * 0.95 * half_width, 0.0, along * half_length * 0.75)
			_on_impacted(point, -out, damage * 300.0, damage)
	while _apply_next():
		pass
	_fit()
	while _apply_next():
		pass
	_hit = false
	_fit_in = 0.0


## About how long the next step will take, going by the last time, in usec.
func _next_cost() -> int:
	for step in _meshes.size():
		var entry: Dictionary = _meshes[(_next_mesh + step) % _meshes.size()]
		if not (entry.hits as Array).is_empty():
			return entry.cost
	return 0


## Crushes the next mesh with queued hits, rebuilding it once. Returns
## whether it did; false means there's nothing more to do this frame.
func _apply_next() -> bool:
	for step in _meshes.size():
		var index := (_next_mesh + step) % _meshes.size()
		var entry: Dictionary = _meshes[index]
		var hits: Array = entry.hits
		if hits.is_empty():
			continue
		var instance := entry.instance as MeshInstance3D
		if not instance.is_visible_in_tree():
			# A part that fell off (LooseParts): its debris keeps the shape it had.
			hits.clear()
			continue
		var now := Time.get_ticks_msec()
		var rubs_only := hits.all(func(hit: Dictionary) -> bool: return not (hit.has("depth") or hit.has("fit") or hit.has("flat_to")))
		if rubs_only and now - int(entry.rebuilt_at) < SCRAPE_INTERVAL_MS:
			_hit = true  # not yet: ask again next frame
			continue
		var began := Time.get_ticks_usec()
		var to_mesh: Transform3D = (entry.to_car as Transform3D).affine_inverse()
		var current: PackedVector3Array = entry.current
		var colors: PackedColorArray = entry.colors
		var wear: PackedFloat32Array = entry.wear
		var bent := false
		var moved := false
		for hit in hits:
			if hit.has("flat_to"):
				var flat := _car.flatten(current, entry.to_car, hit.flat_from, hit.flat_to)
				if not flat.is_empty():
					if entry.lamps:
						colors = _broken_under(colors, current, flat)
					current = flat
					bent = true
					moved = true
				continue
			if hit.has("fit"):
				var beam: Dictionary = entry.beam
				if beam.is_empty():
					current = DHCrush.apply_fit(current, entry.original, entry.to_car, hit.fit, hit.depths, hit.half)
				else:
					var line := DHCrush.apply_fit(beam.line, beam.straight, entry.to_car, hit.fit, hit.depths, hit.half)
					current = BumperBeam.moved(current, beam.line, line)
					beam.line = line
				bent = true
				moved = true
				continue
			var point: Vector3 = to_mesh * (hit.point as Vector3)
			var push: Vector3 = (to_mesh.basis * (hit.push as Vector3)).normalized()
			if hit.has("depth"):
				var crushed: PackedVector3Array
				if entry.lamps:
					# Lenses in the thick of it shatter and go dark.
					colors = DHCrush.break_colors(current, colors, point, push, hit.depth, hit.radius, 0.45)
				if not (entry.beam as Dictionary).is_empty():
					var bowed := _bow(entry.beam, current, point, push, hit)
					if not bowed.is_empty():
						current = bowed
						bent = true
						moved = true
					crushed = PackedVector3Array()
				else:
					var bend := DHCrush.fold if _modelled else DHCrush.crush
					crushed = bend.call(current, entry.original, point, push, hit.depth, hit.radius, hit.seed, half_length)
				if not crushed.is_empty():
					current = crushed if (entry.give as PackedFloat32Array).is_empty() else DHCrush.give(current, crushed, entry.give)
					bent = true
					moved = true
			if entry.painted:
				var normals: PackedVector3Array = (entry.arrays as Array)[Mesh.ARRAY_NORMAL]
				var length := 0.9 if not hit.has("radius") else 0.4 + float(hit.radius) * 0.5
				var worn := DHCrush.scrape(wear, current, normals, point, push, length, 0.13, hit.scrape)
				if worn != wear:
					wear = worn
					moved = true
		hits.clear()
		_next_mesh = (index + 1) % _meshes.size()
		if moved:
			if bent:
				current = NumberPlate.stiffen(current, entry.original, entry.plate)
				# Whatever went wrong above, no part may fan out across the track.
				var held := DHCrush.hold_near(current, entry.original, FURTHEST * 2.0 * half_length)
				if not held.is_empty():
					current = held
					_report("the shape of %s" % entry.instance.name)
			entry.current = current
			entry.colors = colors
			entry.wear = wear
			entry.rebuilt_at = now
			_rebuild(entry, bent)
			_refresh_paint()
		entry.cost = Time.get_ticks_usec() - began
		return true
	return false


## Lamps that went down with the metal round them don't shine any more.
static func _broken_under(colors: PackedColorArray, before: PackedVector3Array, after: PackedVector3Array) -> PackedColorArray:
	const SURVIVES := 0.03
	for i in colors.size():
		if before[i].distance_squared_to(after[i]) > SURVIVES * SURVIVES:
			colors[i].a = 0.0
	return colors


func _make_crushable(instance: MeshInstance3D, lamps: bool) -> Dictionary:
	var arrays: Array
	# Coarser versions for a distance, if the mesh was made with any.
	var lods: Dictionary = instance.mesh.get_meta("lods", {})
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
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	instance.mesh = mesh
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	# Bend is measured against normals computed the same way as after a hit,
	# so an undamaged panel reads as unbent wherever the builder's own
	# normals differ.
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var reference_normals := DHCrush.normals(vertices, indices)
	# Body and cabin carry the damage mask for the paint shader.
	var painted := instance.name in ["Body", "Cabin", "Hood", "TrunkLid", "Wing"]
	var beam := _beam_of(instance, vertices)
	if not beam.is_empty() and not lamps:
		painted = true  # a modelled bumper shows creases, scrapes and cracks too
	var wear := PackedFloat32Array()
	if painted:
		wear.resize(vertices.size())
		arrays[Mesh.ARRAY_CUSTOM0] = DHCrush.damage_mask(reference_normals, reference_normals, wear, BEND_SCALE)
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, MASK_FORMAT)
	return {
		"instance": instance,
		"mesh": mesh,
		"lods": lods,
		"arrays": arrays,
		"original": vertices.duplicate(),
		"original_normals": reference_normals,
		"normals": PackedVector3Array(),  # as last computed by _rebuild
		"current": vertices,
		"colors": colors,
		"lamps": lamps and not colors.is_empty(),
		"to_car": _to_car(instance),
		"give": PackedFloat32Array(),  # how far each vertex goes along, if not all the way
		"hits": [],
		"painted": painted,
		"beam": beam,
		"plate": NumberPlate.find(colors) if instance.has_meta("photoreal") else PackedInt32Array(),
		"wear": wear,
		"rebuilt_at": 0,
		"cost": 0,  # usec, the last time
	}


## What a modelled bumper, or the lamps in it, bends along (BumperBeam).
func _beam_of(instance: MeshInstance3D, points: PackedVector3Array) -> Dictionary:
	var holder := instance.get_parent()
	if not (holder.name in ["FrontBumper", "RearBumper"]):
		return {}
	var skin := holder.get_node_or_null(^"PaintTrim") as MeshInstance3D
	if skin == null or not skin.has_meta("photoreal"):
		return {}
	var style: int = skin.get_meta("photoreal")
	var line := BumperBeam.line_of(PhotorealCar.mesh_of(holder.name, style))
	var cover: bool = PhotorealCar.BODIES[style].get("cover", false)
	var straight := BumperBeam.spine(points, line, BumperBeam.PLASTIC if cover else BumperBeam.METAL)
	return {"line": straight, "straight": straight.duplicate(),
		# A cover's ends let go of the wings, and stay out.
		"sprung": BumperBeam.sprung(points, line, hash(str(_car.name) + holder.name) % 2 == 0) if cover else PackedVector3Array(), "loose": 0.0}


## Where a bumper's points are after a hit; empty if it missed them.
func _bow(beam: Dictionary, current: PackedVector3Array, point: Vector3, push: Vector3, hit: Dictionary) -> PackedVector3Array:
	var line := DHCrush.crush(beam.line, beam.straight, point, push, hit.depth * BumperBeam.HOLDS, hit.radius, hit.seed, half_length)
	if line.is_empty():
		return line
	var bowed := BumperBeam.moved(current, beam.line, line)
	beam.line = line
	var sprung: PackedVector3Array = beam.sprung
	if not sprung.is_empty():
		var looser := minf(beam.loose + maxf(hit.depth - 0.12, 0.0) * 2.5, 1.0)
		var so_far := Transform3D(Basis.from_scale(Vector3.ONE * maxf(beam.loose, 1e-6)), Vector3.ZERO)
		var now := Transform3D(Basis.from_scale(Vector3.ONE * maxf(looser, 1e-6)), Vector3.ZERO)
		bowed = BumperBeam.moved(bowed, so_far * sprung, now * sprung)
		beam.loose = looser
	return bowed


## The instance's transform relative to the car (it may sit under Details).
func _to_car(node: Node3D) -> Transform3D:
	var xf := node.transform
	var parent := node.get_parent() as Node3D
	while parent != null and parent != _car:
		xf = parent.transform * xf
		parent = parent.get_parent() as Node3D
	return xf


## `bent`: the metal moved. A rub only wears the paint, so the shading stays.
func _rebuild(entry: Dictionary, bent := true) -> void:
	var arrays: Array = entry.arrays
	var current: PackedVector3Array = entry.current
	arrays[Mesh.ARRAY_VERTEX] = current
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var normals: PackedVector3Array = entry.normals
	if bent or normals.is_empty():
		# Light follows the dents: recompute the shading normals.
		normals = DHCrush.normals(current, indices)
		entry.normals = normals
		arrays[Mesh.ARRAY_NORMAL] = normals
		if arrays[Mesh.ARRAY_TANGENT] != null:
			arrays[Mesh.ARRAY_TANGENT] = DHCrush.align_tangents(arrays[Mesh.ARRAY_TANGENT], normals)
	if entry.lamps:
		arrays[Mesh.ARRAY_COLOR] = entry.colors
	var flags := 0
	if entry.painted:
		arrays[Mesh.ARRAY_CUSTOM0] = DHCrush.damage_mask(normals, entry.original_normals, entry.wear, BEND_SCALE)
		flags = MASK_FORMAT
	var mesh: ArrayMesh = entry.mesh
	var instance := entry.instance as MeshInstance3D
	var material := instance.material_override
	if mesh.has_meta(LENT):  # the piece that fell off keeps the shape it had
		mesh = ArrayMesh.new()
		entry.mesh = mesh
		instance.mesh = mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], entry.lods, flags)
	instance.material_override = material
	if bent:
		reshaped.emit()


func _make_particles(color: Color, amount: int, lifetime: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.emitting = false
	particles.local_coords = false
	particles.position = hood_point
	particles.visibility_aabb = AABB(Vector3(-14, -3, -14), Vector3(28, 12, 28))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 25.0
	process.initial_velocity_min = 0.8
	process.initial_velocity_max = 1.6
	process.gravity = Vector3(0.0, 0.6, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.4
	process.color = color
	# Thins out instead of vanishing, and sets off with the car: puffs left
	# where they came out hang in a row like beads.
	process.color_ramp = CarEffects.fade(Color.WHITE)
	process.inherit_velocity_ratio = 0.2
	process.damping_min = 0.6
	process.damping_max = 1.2
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.2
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
	var puff := CarEffects.puff_material()
	# Thin round the camera, or a driver looking over the hood sees only smoke.
	puff.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	puff.distance_fade_min_distance = 1.0
	puff.distance_fade_max_distance = CLEAR_OF_SMOKE
	quad.material = puff
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.draw_pass_1 = quad
	add_child(particles)
	return particles


func _refresh_effects() -> void:
	var engine := _car.get_zone_health(ZONE_ENGINE)
	var alive := _car.is_alive()
	var radiator := _car.get_zone_health(ZONE_RADIATOR)
	var front := _car.get_zone_health(ZONE_FRONT)
	var now := Vector4(engine, radiator, front, 1.0 if alive else 0.0)
	if now == _shown_health:
		return
	_shown_health = now
	var smokes := (engine < 60.0 or not alive) and not cold
	if not _smoke is PhotoPlume:
		_smoke.emitting = smokes
		_steam.emitting = alive and radiator <= 0.0
	else:
		(_steam as PhotoPlume).flow = PhotoPlume.steam_flow(radiator, front) if alive else 0.0
		(_smoke as PhotoPlume).flow = 0.0
	if smokes:
		var darkness := clampf(1.0 - engine / 60.0, 0.0, 1.0)
		var grey := lerpf(0.45, 0.08, darkness if alive else 1.0)
		_smoke_material.color = Color(grey, grey, grey, 0.55 + 0.3 * darkness)
		var share := 1.0 if not alive else clampf(0.3 + darkness, 0.3, 1.0)
		if _smoke is PhotoPlume:
			(_smoke as PhotoPlume).flow = share
		else:
			_smoke.amount_ratio = share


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
		if cabin != null and cabin.material_override is ShaderMaterial:
			cabin.set_instance_shader_parameter("wear", wear * 0.6)
		for lid in CarBodyBuilder.panels_of(_car):
			lid.set_instance_shader_parameter("wear", wear)
		return
	if not (body.material_override is StandardMaterial3D):
		return
	var rust := Color(0.23, 0.14, 0.09)
	var mat := body.material_override as StandardMaterial3D
	mat.albedo_color = _base_paint.lerp(rust, clampf(wear * 0.8, 0.0, 0.8))
	mat.roughness = lerpf(0.75, 0.95, wear)
