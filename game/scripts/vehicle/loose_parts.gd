# SPDX-License-Identifier: GPL-3.0-or-later
# Pieces working loose: bumpers, mirrors and the tailpipe let go at one end
# and hang from the other; the hood and trunk lid pop their latches and
# flap on their hinges, the hood blown up by the airflow. Worn far enough,
# each breaks off and lands on the track. Wings and rear quarters
# never hang: a hard hit nearby, or a flattened nose or tail, rips them off
# and bares the wheel and what holds it (RunningGear).
#
# Each stage follows the zone's health, which the host replicates, so every
# player sees the same pieces hanging and gone. The swinging is local and
# cosmetic. What has come off is solid, and the same for everyone: see
# DroppedParts.
class_name LooseParts
extends Node

## A piece came loose, fell off or was put back.
signal changed

## A single hit this hard (damage) tears a wing off if it lands close by;
## harder hits reach further.
const TEAR_DAMAGE := 28.0
## A torn panel holds on this long, so it bends before it flies.
const TEAR_DELAY := 0.07
## Wings go once their end of the car is worn down to about this.
const END_WORN := 24.0

enum State { ATTACHED, DANGLING, GONE }

## Per-car paint uniforms (car_paint.gdshaderinc) a torn-off panel keeps.
const PAINT_PARAMS := ["paint", "rust_amount", "dirt_amount", "snow", "wear", "seed", "tear_zone", "seams", "seams2", "panel", "side_panels", "arches", "style_shape", "art_place", "history"]

## Swing damping, 1/s.
const DAMPING := 2.2
## Sideways kick (rad/s) when a piece first lets go.
const RELEASE_KICK := 3.0
## Free ends drag this close to the ground (metres) at most.
const GROUND_CLEARANCE := 0.03
## Air pushing up under a popped hood, rad/s² per (m/s)² of speed.
const AIR_LIFT := 0.2

var _car: DHVehicle
var _pieces: Array[Dictionary] = []
var _last_velocity := Vector3.ZERO
var _effects: Node
var _clock := 0.0
var _last_healths := PackedFloat32Array()
## Look at every piece again next step (one was knocked off, or added).
var _recheck := true


func _ready() -> void:
	_car = get_parent() as DHVehicle
	_effects = _car.get_node_or_null(^"Effects")
	var details := _car.get_node_or_null(^"Details")
	if details == null:
		return
	for child in details.get_children():
		if child is Node3D and child.has_meta("loose_hinge"):
			_pieces.append(_make_piece(child as Node3D))
	_car.impacted.connect(_on_impacted)
	_last_velocity = _car.linear_velocity
	# A whole field mustn't look on the same tick. By name, so that in a seeded
	# round the same parts fall at the same time.
	_since_look = fposmod(hash(_car.name) * 0.618034, 1.0) * IDLE_LOOK_SECONDS


## The pieces this car has, by name (for tests and tools).
func piece_state(piece_name: String) -> int:
	for piece in _pieces:
		if (piece.node as Node).name == piece_name:
			return piece.state
	return -1


func has_piece(index: int) -> bool:
	return index >= 0 and index < _pieces.size()


## Whether the car still lacks the piece that fell off it.
func is_off(index: int) -> bool:
	return has_piece(index) and _pieces[index].state == State.GONE


## The host has this piece on the ground. `off`: and the car hasn't got
## another by now.
func drop(index: int, off: bool) -> void:
	if not has_piece(index):
		return
	var piece := _pieces[index]
	if off and piece.state != State.GONE:
		piece.drop_at = 101.0
		_enter(piece, State.GONE)
	else:
		_break_off(piece)


func _make_piece(node: Node3D) -> Dictionary:
	var hinge: Vector3 = node.get_meta("loose_hinge")
	var reach: Vector3 = node.get_meta("loose_reach")
	# Which end of a bumper hangs on is down to the car, not the builder.
	var key := "%s/%s" % [_car.name, node.name]
	if absf(reach.x) > 0.5 and hash(key) % 2 == 1:
		hinge.x = -hinge.x
		reach.x = -reach.x
	var axis: Vector3 = (node.get_meta("loose_axis") as Vector3).normalized()
	# Hanging pieces swing their free end down for positive angles; lids
	# (hood, trunk) swing theirs up, open, from shut at zero.
	var lift: bool = node.get_meta("loose_lift", false)
	if (axis.cross(reach).y > 0.0) != lift:
		axis = -axis
	# Each car's pieces give at slightly different points.
	var jitter := float(hash(key + "#") % 1000) / 1000.0 - 0.5
	var dangle_at: float = node.get_meta("loose_dangle_at")
	var drop_at: float = node.get_meta("loose_drop_at")
	return {
		"index": _pieces.size(),
		"box": _box_of(node),
		"node": node,
		"zone": int(node.get_meta("loose_zone")),
		"hinge": hinge,
		"reach": reach,
		"axis": axis,
		"dangle_at": dangle_at + jitter * 16.0,
		"drop_at": maxf(2.0, drop_at + jitter * 12.0),  # over 100: knocked off
		"gives_at": maxf(2.0, drop_at + jitter * 12.0),
		"max_angle": float(node.get_meta("loose_max_angle")),
		"lift": lift,
		"air": float(node.get_meta("loose_air", 0.0)),
		"phase": jitter * 40.0,
		# A popped lid is too bent to shut: it rests this far open.
		"ajar": (0.06 + 0.22 * (jitter + 0.5)) if lift else 0.0,
		"state": State.ATTACHED,
		"angle": 0.0,
		"speed": 0.0,
		"debris": null,
		"spark_in": 0.0,
		"tears": bool(node.get_meta("loose_tears", false)),
		"end_zone": int(node.get_meta("loose_end_zone", -1)),
		"end_at": END_WORN + jitter * 16.0,
		"torn_in": -1.0,
	}


func _physics_process(tick: float) -> void:
	if _pieces.is_empty() or tick <= 0.0:
		return
	# With nothing hanging there's only the damage to watch.
	_since_look += tick
	if not _busy and not _recheck and _since_look < IDLE_LOOK_SECONDS:
		return
	var delta := _since_look
	_since_look = 0.0
	var velocity := _car.linear_velocity
	var accel := ((velocity - _last_velocity) / delta).limit_length(80.0)
	_last_velocity = velocity
	# What a hanging piece feels, in the car's frame: gravity, and the car
	# accelerating out from under it.
	var felt := _car.global_basis.inverse() * (Vector3(0.0, -9.8, 0.0) - accel)
	_clock += delta
	# Pieces only change state with the car's damage, which is rare.
	var healths := _zone_healths()
	var hurt := healths != _last_healths
	if hurt and not _last_healths.is_empty():
		for piece in _pieces:
			if healths[piece.zone] > _last_healths[piece.zone]:
				piece.drop_at = piece.gives_at  # repaired: what was knocked off is back on
	_last_healths = healths
	var ground := INF  # looked up once something hangs near it
	_busy = false
	for piece in _pieces:
		if piece.torn_in > 0.0:
			_busy = true
			piece.torn_in -= delta
			if piece.torn_in <= 0.0:
				piece.drop_at = 101.0
				hurt = true
		if hurt or _recheck:
			var target := _state_for(piece)
			if target != piece.state:
				_enter(piece, target)
		if piece.state == State.DANGLING:
			_busy = true
			if ground == INF:
				ground = _ground_height()
			_swing(piece, felt, ground, delta)
	_recheck = false


const IDLE_LOOK_SECONDS := 0.05
var _since_look := 0.0
## Something is hanging or about to come off: update every tick.
var _busy := true


func _zone_healths() -> PackedFloat32Array:
	var healths := PackedFloat32Array()
	for zone in Car.Zone.size():
		healths.append(_car.get_zone_health(zone))
	return healths


func _state_for(piece: Dictionary) -> int:
	var health := _car.get_zone_health(piece.zone)
	if piece.state == State.GONE and health <= piece.dangle_at:
		return State.GONE  # Broken off stays broken off until repaired.
	if health <= piece.drop_at or (piece.end_zone >= 0 and _car.get_zone_health(piece.end_zone) <= piece.end_at):
		return State.GONE
	if health <= piece.dangle_at:
		return State.DANGLING
	return State.ATTACHED


func _enter(piece: Dictionary, state: int) -> void:
	var node := piece.node as Node3D
	match state:
		State.ATTACHED:
			node.visible = true
			node.transform = Transform3D.IDENTITY
			piece.angle = 0.0
			piece.speed = 0.0
		State.DANGLING:
			node.visible = true
			node.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, -0.001, 0.0))  # no longer in its place
			piece.speed = RELEASE_KICK
		State.GONE:
			_break_off(piece)
			node.visible = false
	piece.state = state
	_tell_accessories(node, state != State.GONE)
	changed.emit()


## For a car that arrives damaged: what it lost earlier isn't lying about here,
## and what came loose has long stopped swinging.
func already_lost() -> void:
	var down := _car.global_basis.inverse() * Vector3(0.0, -9.8, 0.0)
	var ground := _ground_height()
	for piece in _pieces:
		match _state_for(piece):
			State.GONE:
				piece.state = State.GONE
				(piece.node as Node3D).visible = false
				_tell_accessories(piece.node, false)
				changed.emit()
			State.DANGLING:
				_enter(piece, State.DANGLING)
				for step in 180:
					_swing(piece, down, ground, 1.0 / 60.0)


func _tell_accessories(node: Node, there: bool) -> void:
	var fitted := _car.get_node_or_null(^"Accessories") as Accessories
	if fitted != null:
		fitted.piece_there(node, there)


## A big hit near a hanging piece knocks it clean off.
func _on_impacted(local_point: Vector3, _normal: Vector3, _impulse: float, damage: float) -> void:
	if damage < 25.0:
		return
	_busy = true  # look at once
	for piece in _pieces:
		if piece.tears:
			if piece.state == State.ATTACHED and tears_off(local_point, piece.hinge, piece.reach, damage):
				piece.torn_in = TEAR_DELAY
			continue
		var centre: Vector3 = piece.hinge + piece.reach * 0.5
		if piece.state == State.DANGLING and local_point.distance_to(centre) < 1.3:
			piece.drop_at = 101.0
			_enter(piece, State.GONE)


## Whether a hit rips off the panel running from `hinge` along `reach`.
static func tears_off(point: Vector3, hinge: Vector3, reach: Vector3, damage: float) -> bool:
	if damage < TEAR_DAMAGE:
		return false
	var nearest := Geometry3D.get_closest_point_to_segment(point * Vector3(1.0, 0.0, 1.0), hinge, hinge + reach)
	return nearest.distance_to(point * Vector3(1.0, 0.0, 1.0)) < 0.45 + damage / 110.0


func _swing(piece: Dictionary, felt: Vector3, ground: float, delta: float) -> void:
	var axis: Vector3 = piece.axis
	var reach: Vector3 = piece.reach
	var hinge: Vector3 = piece.hinge
	var lever := reach.length() * 0.67
	var limit: float = piece.max_angle
	# The free end can't go through the ground: it drags instead.
	var drop := hinge.y - ground - GROUND_CLEARANCE
	var reach_down := reach.length()
	if reach_down > 0.01 and drop < reach_down:
		limit = minf(limit, asin(clampf(drop / reach_down, 0.0, 1.0)))
	var tangent := Basis(axis, piece.angle) * axis.cross(reach).normalized()
	var accel: float = felt.dot(tangent) / maxf(lever, 0.05) - DAMPING * piece.speed
	if piece.lift:
		# Air rams under the open edge and gusts: popped hoods flap.
		var speed := absf(_car.get_forward_speed())
		var gust := 0.65 + 0.7 * absf(sin(_clock * 6.1 + piece.phase) * sin(_clock * 2.3 + piece.phase * 1.7))
		accel += piece.air * AIR_LIFT * speed * speed * cos(piece.angle) * gust
	piece.speed += accel * delta
	piece.angle += piece.speed * delta
	var dragging := false
	if piece.lift:
		limit = piece.max_angle
		if piece.angle < piece.ajar:
			# Slams down on the bent latch and bounces.
			piece.angle = piece.ajar
			piece.speed = absf(piece.speed) * 0.35
	if piece.angle > limit:
		piece.angle = limit
		piece.speed = -absf(piece.speed) * 0.25
		dragging = limit < piece.max_angle
	elif piece.angle < -0.05 and not piece.lift:
		piece.angle = -0.05
		piece.speed = absf(piece.speed) * 0.3
	var basis := Basis(axis, piece.angle)
	(piece.node as Node3D).transform = Transform3D(basis, hinge - basis * hinge)
	# Steel dragging on the clay at speed throws sparks.
	piece.spark_in -= delta
	if dragging and piece.spark_in <= 0.0 and absf(_car.get_forward_speed()) > 6.0:
		piece.spark_in = 0.12
		if _effects != null and _effects.has_method("drag_sparks"):
			_effects.drag_sparks(hinge + basis * reach)
			var audio := _car.get_node_or_null("Audio") as CarAudio
			if audio != null:
				audio.drag()


## Lowest point the wheels allow, in car space.
func _ground_height() -> float:
	var lowest := INF
	for i in 4:
		lowest = minf(lowest, _car.get_wheel_transform(i).origin.y)
	if lowest == INF:
		return -1.0
	return lowest - _car.wheel_radius


func _break_off(piece: Dictionary) -> void:
	var node := piece.node as Node3D
	var container := _car.get_parent()
	if container == null or not node.is_inside_tree():
		return
	var audio := _car.get_node_or_null("Audio") as CarAudio
	if audio != null:
		audio.piece_lost()
	var body := RigidBody3D.new()
	body.name = "Debris" + node.name
	for child in node.get_children():
		var mesh_instance := child as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null:
			continue
		var copy := MeshInstance3D.new()
		copy.name = mesh_instance.name
		# Lent, not copied: a copy is read back from the graphics card, which holds
		# up the frame. DamageVisuals starts a new one if the car's is dented again.
		copy.mesh = mesh_instance.mesh
		copy.mesh.set_meta(DamageVisuals.LENT, true)
		copy.material_override = mesh_instance.material_override
		copy.transform = mesh_instance.transform
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mesh_instance.has_meta(CarShadow.CASTS_FOR) else mesh_instance.cast_shadow
		if mesh_instance.material_override is ShaderMaterial:
			# Painted panels keep their colour and weathering.
			for param in PAINT_PARAMS:
				var value = mesh_instance.get_instance_shader_parameter(param)
				if value != null:
					copy.set_instance_shader_parameter(param, value)
		body.add_child(copy)
	if body.get_child_count() == 0:
		body.free()
		return
	container.add_child(body, true)
	# The body's origin goes in the middle of the piece, not of the car.
	var box: AABB = piece.box
	for copy: Node3D in body.get_children():
		copy.position -= box.get_center()
	body.global_transform = node.global_transform.translated_local(box.get_center())
	body.reset_physics_interpolation()
	var shape := DroppedParts.shape_of(node.name, box.size)
	var size := box.size if shape != null else DroppedParts.flattened(box.size)
	DroppedParts.beside(container).add(body, size, DroppedParts.mass_of(node.name, box.size, _car as Car), _car, piece.index, shape)
	# Thrown off with the car's speed, a little outward and spinning.
	var out := (piece.hinge as Vector3) * Vector3(1.0, 0.0, 1.0)
	out = _car.global_basis * out.normalized() if out.length_squared() > 0.01 else Vector3.UP
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/%s" % [_car.name, node.name])  # a seeded round replays
	body.linear_velocity = _car.linear_velocity + out * rng.randf_range(1.0, 2.5) + Vector3.UP * rng.randf_range(0.5, 1.5)
	body.angular_velocity = Vector3(rng.randf_range(-4.0, 4.0), rng.randf_range(-4.0, 4.0), rng.randf_range(-4.0, 4.0))
	piece.debris = body


## What a piece takes up, as it was made. DamageVisuals has the corners; asking
## the meshes would fetch them back from the graphics card.
func _box_of(node: Node3D) -> AABB:
	var visuals := _car.get_node_or_null(^"DamageVisuals") as DamageVisuals
	var points := PackedVector3Array()
	for child in node.get_children():
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		if DroppedParts.is_wheel(node.name):  # all of it counts: it has no trim
			return instance.transform * instance.mesh.get_aabb()
		var corners := visuals.corners_of(instance) if visuals != null else PackedVector3Array()
		if corners.is_empty():
			for i in 8:
				corners.append(instance.mesh.get_aabb().get_endpoint(i))
		points.append_array(instance.transform * corners)
	return DroppedParts.extent(points)
