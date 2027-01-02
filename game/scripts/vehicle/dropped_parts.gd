# SPDX-License-Identifier: GPL-3.0-or-later
# What has come off cars and lies on the track: one of these beside the cars,
# made when the first piece lands (LooseParts makes the pieces).
#
# A piece is a flat box with the weight of the real thing. Cars shove it with
# what's under their bodywork, and their wheels climb it if it lies flat, so that
# a hood is a bump and a fender on its edge is a knock. It lands before it's in
# anyone's way: a car it's still inside of passes through it
# until it's clear. The truck shoves parts but never feels them, and the trailer
# passes over them: a stray bumper on the ramp mustn't decide a round.
#
# Pieces stay where they end up for the rest of the round. Lying still they're
# asleep and cost next to nothing. Past SOLID_LIMIT the ones that have lain
# there longest become scenery, which nothing touches.
#
# Online the host decides where parts are. tell() packs them for RoundNet, which
# sends the ones that move a few times a second and every one that comes to rest
# once, and hear() takes that in on a guest. There a part is in nobody's way
# until the host has said where it is. After that the guest's own car pushes it
# at once, as the host's copy will a moment later, and it's led back to the
# host's place if the two differ.
class_name DroppedParts
extends Node

## Physics layer the parts are on. Crumple zones don't look at it: a hood on
## the ground doesn't fold a car's nose.
const LAYER := 1 << 15
## And while they stand taller than a tire climbs (m): a fender on its edge folds
## up in front of one, it isn't a ramp.
const STANDING := 1 << 16
const CLIMBED := 0.3
const NODE_NAME := "DroppedParts"
## Parts that are in the way at once, and that are there to be seen.
const SOLID_LIMIT := 64
const SHOWN_LIMIT := 128
## Lighter than this (kg) nothing notices it: mirrors, the tailpipe.
const LEAST_MASS := 4.0
## Seconds a part falls before it's in the way: it may start inside a wheel.
const FALLING := 0.5
## And it waits until the middle of no tire's foot is this close (m): a tire
## reaches that far round it at the height of a fender.
const WHEEL_ROOM := 0.4
## While it's still sliding, the way it goes in this many seconds as well: a tire
## has no side that would stop it.
const SLIDES_ON := 0.3
## Kilograms on a car of FULL_MASS, by the start of the piece's name.
const MASSES := {"FrontBumper": 22.0, "RearBumper": 22.0, "Hood": 22.0, "Trunk": 15.0, "WingF": 10.0, "WingR": 14.0, "Mirror": 0.8, "Exhaust": 3.0, "Spare": 30.0}
const FULL_MASS := 1900.0
## A plastic bumper weighs this share of a steel one.
const PLASTIC := 0.5
## Sheet metal is flattened by what runs over it. The box is this share of the
## piece's height, between these (m), so that a tire climbs what would be left.
const FLATTENED := 0.5
const THINNEST := 0.05
const THICKEST := 0.1
## Corners round a wheel, enough for it to roll.
const WHEEL_CORNERS := 20
## Share of the places at each end that don't count toward a piece's size: an
## aerial or a bit of trim.
const STRAY := 0.05

## Below this (kg m/s) a knock does nothing, and from there damage is dealt per
## unit, up to the most one can do. A fender at 30 mph is 134, a wheel 320.
const KNOCK_FROM := 80.0
const KNOCK_DAMAGE := 0.012
const KNOCK_MOST := 6.0
## Debris never finishes a car off: below this the zone or the engine is spared.
const SPARED_BELOW := 20.0
const KNOCK_AGAIN := 1.0
## What a knock sounds and shakes like, against a crash between cars.
const KNOCK_LOUD := 9.0
const LOUDEST := 2900.0
## DamageParams in damage_model.hpp: impulse that does no harm, and per damage.
const HARMLESS := 3000.0
const PER_DAMAGE := 300.0

## A part that only trembles is put to sleep after this long.
const TREMBLE_SECONDS := 3.0
const TREMBLE_SPEED := 0.15
## Nothing is thrown much faster than the car that threw it: m/s on top, and how
## fast it can spin, rad/s. A tire's grip is meant for cars, not for ten kilos.
const THROWN := 3.0
const THROWN_SPIN := 20.0
const THROWER_NEAR := 5.0
## Torn edges dig into the clay. Any slipperier and a slow car pushes a hood
## along in front of its tires instead of climbing it.
const GRIP := 0.8
## A tire that rolls off a part flicks it: shares of the car's speed it goes
## along, aside and up at. The box under the tire only gets pressed down, and
## the curled edge that does this to a real panel isn't there.
const FLICK := Vector3(0.1, 0.07, 0.12)
const FLICK_SPEED := 2.0  # m/s; slower it's only stood on
## A monster truck has no bodywork down there, and a tire as tall as it is meant
## to go over things: what stands in front of one is knocked flat and then
## climbed. Share of the truck's speed it goes along at, how fast it tips at
## most (rad/s), and the seconds it has to fall before it's knocked again.
const TOPPLE := 0.5
const TOPPLE_SPIN := 8.0
const TOPPLE_AGAIN := 0.5

## How a part is, as sent: bits of the third extra byte.
const TOLD_RESTING := 1
const TOLD_SCENERY := 2
const TOLD_OFF := 4  # the car still lacks it
const TOLD_ALL := 7
const MOST_PER_MESSAGE := 32
const MOST_PIECES := 32
const TOP_SPEED := 90.0  # m/s; more isn't a car part
## Host: a part that stirs without getting anywhere isn't news (m).
const WORTH_TELLING := 0.02
## Guest: how much of the way to the host's place a part goes per tick, and the
## distance (m) from which it's put there at once.
const LED := 0.12
const TOO_FAR := 3.0
## Guest: seconds the host's word holds against what our own car just did, and
## after which a part our car pushed and the host's didn't goes back.
const LED_FOR := 0.4
const DOUBT_AFTER := 1.0
const OWN_CAR_NEAR := 0.4  # m
## Guest: seconds a part the host told of may be missing here.
const MISSING_FOR := 0.5


class Part:
	extends RefCounted
	var body: RigidBody3D
	var car: DHVehicle  # may be gone
	var piece := -1
	var size := Vector3.ZERO
	var heavy := false
	var solid := false  # in the way of wheels
	var age := 0.0
	var trembling := 0.0
	var clearing: Array[DHVehicle] = []
	var before := Vector3.ZERO  # its velocity a tick ago, and two
	var earlier := Vector3.ZERO
	var ridden_by: DHVehicle  # a wheel was on it a tick ago
	var flicks := 0
	var toppled := 0.0  # seconds until it can be again
	var knocked := {}  # car id -> seconds until that one feels it again
	var scenery := false
	var untold := false
	var told_at := Vector3.INF
	# Guest: the host's word.
	var heard := false
	var word_tick := -1
	var word := {}
	var unheard := 0.0
	var fresh := false
	var there := false

	## How tall it stands as it lies now.
	func height() -> float:
		var turned := body.global_basis
		return absf(turned.x.y) * size.x + absf(turned.y.y) * size.y + absf(turned.z.y) * size.z

	func box() -> AABB:
		return AABB(size * -0.5, size)


## Guest: our own car, the only one here that's simulated. Everything else
## follows the host, and so do the parts.
var own_car: DHVehicle
## Where parts can be at all, from above; empty: anywhere.
var bounds := Rect2()
## Cars in the order the host counts them.
var cars: Array = []
var _parts: Array[Part] = []  # oldest first
var _awake: Array[Part] = []
var _cores := {}  # car id -> AABB of its rigid core
var _vehicles_here: Array[DHVehicle] = []
var _monsters: Array[DHVehicle] = []  # those of them
var _beside_us := -1
var _missing := {}  # [car, piece] -> word, for what hasn't come off here yet


## The one for cars under `container`.
static func beside(container: Node) -> DroppedParts:
	var found := container.get_node_or_null(NODE_NAME) as DroppedParts
	if found == null or found.is_queued_for_deletion():
		found = DroppedParts.new()
		found.name = NODE_NAME
		container.add_child(found)
	return found


## Weight of a piece called `title` off `car`, kg.
static func mass_of(title: String, size: Vector3, car: Car) -> float:
	for start: String in MASSES:
		if title.begins_with(start):
			var plastic := start.ends_with("Bumper") and car.body_style >= 0 and CarBodyBuilder.is_modern(CarBodyBuilder.profile(car.body_style))
			return MASSES[start] * clampf(car.mass / FULL_MASS, 0.6, 1.2) * (PLASTIC if plastic else 1.0)
	# Something from the shop: mostly air.
	return clampf(size.x * size.y * size.z * 150.0, 0.5, 20.0)


## The box most of `points` are in. Places count, not corners: a fuel door has
## as many of those as the panel it's in.
static func extent(points: PackedVector3Array) -> AABB:
	const CELL := 0.05
	var places := {}
	for i in range(0, points.size(), maxi(1, points.size() / 800)):
		places[Vector3i((points[i] / CELL).round())] = points[i]
	if places.is_empty():
		return AABB()
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	for axis in 3:
		var along := PackedFloat32Array()
		for point: Vector3 in places.values():
			along.append(point[axis])
		along.sort()
		var stray := int(along.size() * STRAY)
		from[axis] = along[stray]
		to[axis] = along[along.size() - 1 - stray]
	return AABB(from, to - from)


static func is_wheel(title: String) -> bool:
	return title.begins_with("Spare")


## The shape of a piece called `title` that no tire flattens, or null: a wheel
## is as round and thick on the ground as it was on the door, its axle along Z.
static func shape_of(title: String, size: Vector3) -> Shape3D:
	if not is_wheel(title):
		return null
	var rim := PackedVector3Array()
	for i in WHEEL_CORNERS:
		var at := Vector2.from_angle(TAU * i / WHEEL_CORNERS) * size.x * 0.5
		rim.append(Vector3(at.x, at.y, size.z * 0.5))
		rim.append(Vector3(at.x, at.y, size.z * -0.5))
	var shape := ConvexPolygonShape3D.new()
	shape.points = rim
	return shape


## As thin as the piece is once it's been run over.
static func flattened(size: Vector3) -> Vector3:
	size = size.max(Vector3.ONE * THINNEST)
	var thin := size.min_axis_index()
	size[thin] = clampf(size[thin] * FLATTENED, THINNEST, THICKEST)
	return size


## Takes on a body that has its looks and is in the tree where it came off, with
## its origin in the middle of a box of `size`.
func add(body: RigidBody3D, size: Vector3, mass: float, car: DHVehicle = null, piece := -1, shape: Shape3D = null) -> Part:
	for old in _parts.filter(func(other: Part) -> bool: return piece >= 0 and other.car == car and other.piece == piece):
		_take_away(old)  # mended since, and off again
	var part := Part.new()
	part.body = body
	part.car = car
	part.piece = piece
	part.size = size
	part.heavy = mass >= LEAST_MASS
	var collider := CollisionShape3D.new()
	if shape == null:
		shape = BoxShape3D.new()
		(shape as BoxShape3D).size = size
	collider.shape = shape
	body.add_child(collider)
	body.mass = mass
	body.collision_layer = 0
	body.collision_mask = 1
	body.linear_damp = 0.2
	body.angular_damp = 0.8
	var rough := PhysicsMaterial.new()
	rough.friction = GRIP
	rough.bounce = 0.1
	body.physics_material_override = rough
	for vehicle in _vehicles():
		if not part.heavy or vehicle is Trailer or own_car != null:
			body.add_collision_exception_with(vehicle)
		elif _inside(part, vehicle):
			part.clearing.append(vehicle)
			body.add_collision_exception_with(vehicle)
	body.contact_monitor = part.heavy and own_car == null
	body.max_contacts_reported = 4 if body.contact_monitor else 0
	if body.contact_monitor:
		body.body_entered.connect(_on_touched.bind(part))
	body.sleeping_state_changed.connect(_on_sleep_changed.bind(part))
	body.tree_exiting.connect(_forget.bind(part))
	_parts.append(part)
	_awake.append(part)
	_take_up_word(part)
	_make_room()
	return part


## Every part there is, oldest first.
func all() -> Array[Part]:
	return _parts


## Test metric: where every part that lies still is, by car and piece.
func places(among: Array) -> Dictionary:
	var found := {}
	for part in _parts:
		if part.body.sleeping or part.scenery:
			var at := part.body.global_position
			found["%d/%d" % [among.find(part.car), part.piece]] = [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]
	return found


func solid_count() -> int:
	return _parts.reduce(func(sum: int, part: Part) -> int: return sum + int(part.heavy and not part.scenery), 0)


func awake_count() -> int:
	return _awake.size()


func _vehicles() -> Array[DHVehicle]:
	# Looked up again only when something came or went beside us.
	var beside_us := get_parent().get_child_count()
	if beside_us != _beside_us or not _vehicles_here.all(is_instance_valid):
		_beside_us = beside_us
		_vehicles_here.clear()
		_monsters.clear()
		for node in get_parent().get_children():
			if node is DHVehicle:
				_vehicles_here.append(node)
				if node is Car and CarCatalog.is_monster((node as Car).body_style):
					_monsters.append(node)
	return _vehicles_here


## The box round what a car can't crumple, car space.
func _core_of(car: DHVehicle) -> AABB:
	var id := car.get_instance_id()
	if not _cores.has(id):
		var core := AABB()
		for node in car.get_children():
			var collider := node as CollisionShape3D
			if collider != null and collider.shape is BoxShape3D:
				var size := (collider.shape as BoxShape3D).size
				var box := collider.transform * AABB(size * -0.5, size)
				core = box if core.size == Vector3.ZERO else core.merge(box)
		_cores[id] = core
	return _cores[id]


func _inside(part: Part, car: DHVehicle, margin := 0.0) -> bool:
	if car.global_position.distance_squared_to(part.body.global_position) > 64.0:
		return false
	return _core_of(car).grow(margin).intersects(car.global_transform.affine_inverse() * part.body.global_transform * part.box())


## A car standing where a part fell would be lifted onto it.
func _under_a_wheel(part: Part) -> bool:
	# One that stands on end may yet fall over, as far as it's high.
	var falls := part.height() - part.size[part.size.min_axis_index()]
	var reach := part.box().grow(WHEEL_ROOM + falls + part.body.linear_velocity.length() * SLIDES_ON)
	for car in _vehicles():
		if car.global_position.distance_squared_to(part.body.global_position) > 36.0:
			continue
		for wheel in 4:
			var foot := car.global_transform * (car.get_wheel_transform(wheel).origin - Vector3(0.0, car.wheel_radius, 0.0))
			if reach.has_point(part.body.to_local(foot)):
				return true
	return false


func _on_sleep_changed(part: Part) -> void:
	if not part.body.sleeping:
		if not part in _awake:
			_awake.append(part)
			part.trembling = 0.0
		return
	if _is_done(part):
		_awake.erase(part)
	part.before = Vector3.ZERO
	part.earlier = Vector3.ZERO
	if part.body.global_position.distance_to(part.told_at) > WORTH_TELLING:
		part.untold = true


func _physics_process(delta: float) -> void:
	for i in range(_awake.size() - 1, -1, -1):
		_tend(_awake[i], delta)
	_topple(delta)
	if own_car != null:
		for part in _parts:
			if part.heard:
				_lead(part, delta)
		_look_for_missing(delta)


## Lying still, in the way of whatever it will be in the way of.
func _is_done(part: Part) -> bool:
	return part.clearing.is_empty() and (part.solid or not part.heavy or part.scenery)


func _tend(part: Part, delta: float) -> void:
	var body := part.body
	part.age += delta
	part.earlier = part.before
	part.before = body.linear_velocity
	for id in part.knocked.keys():
		part.knocked[id] -= delta
		if part.knocked[id] <= 0.0:
			part.knocked.erase(id)
	for i in range(part.clearing.size() - 1, -1, -1):
		var car: DHVehicle = part.clearing[i]
		if not is_instance_valid(car):
			part.clearing.remove_at(i)
		elif not _inside(part, car):
			body.remove_collision_exception_with(car)
			part.clearing.remove_at(i)
	if not part.solid and part.heavy and not part.scenery and part.age >= FALLING and (own_car == null or part.heard) and not _under_a_wheel(part):
		part.solid = true
		if own_car != null:
			part.clearing.append(own_car)  # an exception until it's clear
	if part.solid:
		var layer := LAYER if part.height() < CLIMBED else STANDING
		if layer != body.collision_layer:
			body.collision_layer = layer
	if body.sleeping:
		if _is_done(part):
			_awake.erase(part)
		return
	if part.solid:
		_feel_wheels(part)
	if body.linear_velocity.length() > TREMBLE_SPEED or body.angular_velocity.length() > TREMBLE_SPEED * 3.0:
		part.trembling = 0.0
	else:
		part.trembling += delta
		if part.trembling > TREMBLE_SECONDS:
			part.trembling = 0.0
			body.sleeping = true


## What the cars round a part are doing to it.
func _feel_wheels(part: Part) -> void:
	var body := part.body
	var id := body.get_instance_id()
	var fastest := -1.0
	var rider: DHVehicle = null
	for car in _vehicles():
		if car.global_position.distance_squared_to(body.global_position) > THROWER_NEAR * THROWER_NEAR:
			continue
		fastest = maxf(fastest, car.linear_velocity.length())
		for wheel in 4:
			if car.get_wheel_collider_id(wheel) == id:
				rider = car
	if rider == null and is_instance_valid(part.ridden_by) and own_car == null:
		_flick(part, part.ridden_by)
	part.ridden_by = rider
	var speed := body.linear_velocity.length()
	if fastest >= 0.0 and speed > fastest + THROWN:
		body.linear_velocity *= (fastest + THROWN) / speed
	if body.angular_velocity.length() > THROWN_SPIN:
		body.angular_velocity = body.angular_velocity.limit_length(THROWN_SPIN)


## Online only under our own truck: the host tells of the rest.
func _topple(delta: float) -> void:
	_vehicles()
	for truck in _monsters:
		if own_car != null and truck != own_car or truck.linear_velocity.length_squared() < 0.25:
			continue
		for part in _parts:
			part.toppled = maxf(part.toppled - delta, 0.0)
			if part.body.collision_layer != STANDING or part.toppled > 0.0 or not _tire_at(truck, part):
				continue
			part.toppled = TOPPLE_AGAIN
			var way := truck.linear_velocity * Vector3(1.0, 0.0, 1.0)
			part.body.sleeping = false
			part.body.linear_velocity = way * TOPPLE
			part.body.angular_velocity = Vector3.UP.cross(way / maxf(part.height(), CLIMBED)).limit_length(TOPPLE_SPIN)


## Whether a tire of `truck` is against `part`.
func _tire_at(truck: DHVehicle, part: Part) -> bool:
	if truck.global_position.distance_squared_to(part.body.global_position) > 36.0:
		return false
	for wheel in 4:
		var to_wheel := (truck.global_transform * truck.get_wheel_transform(wheel)).affine_inverse() * part.body.global_transform
		var tire := AABB(Vector3(-truck.tread_width * 0.5, -truck.wheel_radius, -truck.wheel_radius), Vector3(truck.tread_width, truck.wheel_radius * 2.0, truck.wheel_radius * 2.0))
		if tire.intersects(to_wheel * part.box()):
			return true
	return false


func _flick(part: Part, car: DHVehicle) -> void:
	var travel := car.linear_velocity * Vector3(1.0, 0.0, 1.0)
	var speed := travel.length()
	if speed < FLICK_SPEED:
		return
	part.flicks += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([part.piece, part.flicks, str(car.name)])  # a seeded round replays
	var along := travel / speed
	var aside := along.cross(Vector3.UP) * signf(rng.randf() - 0.5)
	part.body.linear_velocity = (along * FLICK.x + aside * FLICK.y + Vector3.UP * FLICK.z) * speed * rng.randf_range(0.5, 1.5)
	part.body.angular_velocity = (Vector3.UP * rng.randf_range(-0.2, 0.2) + aside * rng.randf_range(0.0, 0.12)) * speed


## Host or alone: a car ran into it.
func _on_touched(other: Node, part: Part) -> void:
	var car := other as Car
	if car == null or car.truck_body or part.scenery or part.knocked.has(car.get_instance_id()):
		return
	var at := car.to_local(part.body.global_position)
	var core := _core_of(car)
	var point := at.clamp(core.position, core.end)
	var out := at - point
	# Hit at speed it's already on its way by the time we're told.
	var speed := 0.0
	for was: Vector3 in [part.before, part.earlier]:
		var closing := car.global_basis.inverse() * (car.linear_velocity - was)
		speed = maxf(speed, closing.dot(out.normalized()) if out.length_squared() > 1e-4 else closing.length())
	var knock := speed * part.body.mass
	if knock < KNOCK_FROM:
		return
	part.knocked[car.get_instance_id()] = KNOCK_AGAIN
	var damage := knock_damage(knock)
	var zone := Car.Zone.FRONT
	if absf(point.z) / core.size.z >= absf(point.x) / core.size.x:
		zone = Car.Zone.FRONT if point.z < 0.0 else Car.Zone.REAR
	else:
		zone = Car.Zone.LEFT if point.x < 0.0 else Car.Zone.RIGHT
	if minf(car.get_zone_health(zone), car.get_zone_health(Car.Zone.ENGINE)) > SPARED_BELOW:
		car.apply_impact(point, HARMLESS + damage * PER_DAMAGE * car.body_strength)
	# As a rub: it marks the paint, but it isn't a hit anyone scores.
	car.impacted.emit(point, -out.normalized() if out.length_squared() > 1e-4 else Vector3.UP, minf(knock * KNOCK_LOUD, LOUDEST), 0.0)


## Health a knock of `knock` kg m/s costs the zone that took it.
static func knock_damage(knock: float) -> float:
	return clampf((knock - KNOCK_FROM) * KNOCK_DAMAGE, 0.0, KNOCK_MOST)


## The longest lying go first. One that's still moving is left to land.
func _make_room() -> void:
	while solid_count() > SOLID_LIMIT:
		var at_rest := _parts.filter(func(part: Part) -> bool: return part.heavy and not part.scenery and part.body.sleeping)
		if at_rest.is_empty():
			break
		_retire(at_rest[0])
	while _parts.size() > SHOWN_LIMIT:
		_take_away(_parts[0])


func _retire(part: Part) -> void:
	part.scenery = true
	part.solid = false
	part.untold = own_car == null
	part.clearing.clear()
	part.body.collision_layer = 0
	part.body.collision_mask = 0
	part.body.freeze = true
	_awake.erase(part)


func _take_away(part: Part) -> void:
	_forget(part)
	part.body.queue_free()


func _forget(part: Part) -> void:
	_parts.erase(part)
	_awake.erase(part)


# --- Online -----------------------------------------------------------------

## Host: up to `most` parts that came to rest (or became scenery) since they
## were last asked for.
func take_settled(most: int) -> Array[Part]:
	var news: Array[Part] = []
	for part in _parts:
		if news.size() >= mini(most, MOST_PER_MESSAGE):
			break
		if part.untold and (part.body.sleeping or part.scenery):
			part.untold = false
			part.told_at = part.body.global_position
			news.append(part)
	return news


## Host: somebody new is listening.
func tell_anew() -> void:
	for part in _parts:
		part.untold = true


## Host: the `most` parts on the move nearest to `place`.
func moving_near(place: Vector3, most: int) -> Array[Part]:
	var moving: Array[Part] = []
	for part in _awake:
		if part.heavy and not part.body.sleeping:
			moving.append(part)
	if moving.size() > most:
		moving.sort_custom(func(a: Part, b: Part) -> bool:
			return a.body.global_position.distance_squared_to(place) < b.body.global_position.distance_squared_to(place))
		moving.resize(most)
	for part in moving:
		part.told_at = Vector3.INF  # so its coming to rest is news, wherever that is
	return moving


## Packs how `parts` are at the host's `tick`: the tick, then bodies as in a
## snapshot, 28 bytes each.
func tell(parts: Array[Part], tick: int) -> PackedByteArray:
	var positions := PackedVector3Array()
	var rotations := PackedFloat32Array()
	var linear := PackedVector3Array()
	var angular := PackedVector3Array()
	var extras := PackedByteArray()
	for part in parts:
		var whose := cars.find(part.car) if is_instance_valid(part.car) else -1
		if whose < 0 or part.piece < 0 or part.piece >= MOST_PIECES:
			continue
		var resting := part.scenery or part.body.sleeping
		positions.append(part.body.global_position)
		var turn := part.body.global_basis.get_rotation_quaternion()
		rotations.append_array([turn.x, turn.y, turn.z, turn.w])
		linear.append(Vector3.ZERO if resting else part.body.linear_velocity)
		angular.append(Vector3.ZERO if resting else part.body.angular_velocity)
		var loose := part.car.get_node_or_null(^"LooseParts") as LooseParts
		var how := (TOLD_RESTING if resting else 0) | (TOLD_SCENERY if part.scenery else 0) | (TOLD_OFF if loose != null and loose.is_off(part.piece) else 0)
		extras.append_array([whose, part.piece, how, 0, 0, 0])
	if positions.is_empty():
		return PackedByteArray()
	var out := PackedByteArray([0, 0, 0, 0])
	out.encode_u32(0, tick)
	out.append_array(DHSnapshotCodec.encode(positions, rotations, linear, angular, extras))
	return out


## Guest: the host's word on some parts. False, and nothing is believed, if any
## of it makes no sense.
func hear(data: PackedByteArray) -> bool:
	if data.size() < 5 or data[4] > MOST_PER_MESSAGE:
		return false
	var got := DHSnapshotCodec.decode(data.slice(4))
	if got.is_empty():
		return false
	var tick := data.decode_u32(0)
	var words: Array[Dictionary] = []
	for i in (got.positions as PackedVector3Array).size():
		var r: PackedFloat32Array = got.rotations
		var word := {"at": got.positions[i], "turn": Quaternion(r[i * 4], r[i * 4 + 1], r[i * 4 + 2], r[i * 4 + 3]),
			"linear": got.linear[i], "angular": got.angular[i], "car": got.extras[i * 6], "piece": got.extras[i * 6 + 1], "how": got.extras[i * 6 + 2], "tick": tick, "age": 0.0}
		if not _makes_sense(word):
			return false
		word.turn = (word.turn as Quaternion).normalized()
		words.append(word)
	for word in words:
		var part := _find(cars[word.car], word.piece)
		if part != null:
			_believe(part, word)
		elif int((_missing.get([word.car, word.piece], {}) as Dictionary).get("tick", -1)) < tick:
			if _missing.has([word.car, word.piece]):
				word.age = _missing[[word.car, word.piece]].age
			_missing[[word.car, word.piece]] = word
	return true


func _makes_sense(word: Dictionary) -> bool:
	var at: Vector3 = word.at
	var turn: Quaternion = word.turn
	if not (at.is_finite() and turn.is_finite() and (word.linear as Vector3).is_finite() and (word.angular as Vector3).is_finite()):
		return false
	if word.car >= cars.size() or word.piece >= MOST_PIECES or word.how > TOLD_ALL or turn.length() < 0.5:
		return false
	var loose := (cars[word.car] as Node).get_node_or_null(^"LooseParts") as LooseParts
	if loose == null or not loose.has_piece(word.piece):
		return false
	if (word.linear as Vector3).length() > TOP_SPEED or absf(at.y) > 60.0:
		return false
	return bounds.size == Vector2.ZERO or bounds.has_point(Vector2(at.x, at.z))


func _find(car: DHVehicle, piece: int) -> Part:
	for part in _parts:
		if part.piece == piece and is_instance_valid(part.car) and part.car == car:
			return part
	return null


func _believe(part: Part, word: Dictionary) -> void:
	if word.tick <= part.word_tick:
		return  # overtaken on the way
	part.heard = true
	part.word_tick = word.tick
	part.word = word
	part.unheard = 0.0
	part.fresh = true
	part.there = false
	if part.scenery:
		return
	if not part.solid and not part in _awake:
		_awake.append(part)


func _take_up_word(part: Part) -> void:
	if part.car == null:
		return
	var key := [cars.find(part.car), part.piece]
	if _missing.has(key):
		_believe(part, _missing[key])
		_missing.erase(key)


## The host has parts on the ground that are still on their cars here, or
## that we never saw come off.
func _look_for_missing(delta: float) -> void:
	for key: Array in _missing.keys():
		var word: Dictionary = _missing[key]
		word.age += delta
		if word.age < MISSING_FOR:
			continue
		var car: Node = cars[key[0]] if is_instance_valid(cars[key[0]]) else null
		var loose := car.get_node_or_null(^"LooseParts") as LooseParts if car != null else null
		if loose != null:
			loose.drop(key[1], (word.how & TOLD_OFF) != 0)
		_missing.erase(key)


## Guest: brings a part to where the host has it.
func _lead(part: Part, delta: float) -> void:
	part.unheard += delta
	var body := part.body
	if part.scenery:
		return
	var at: Vector3 = part.word.at
	var turn: Quaternion = part.word.turn
	var off := body.global_position.distance_to(at)
	if part.word.how & TOLD_RESTING:
		if part.there:
			# Our own car moved it. If the host's copy of our car did too, there'll be word.
			if body.sleeping and off < WORTH_TELLING or part.unheard < DOUBT_AFTER or _own_car_near(part):
				return
			part.there = false
		elif part.unheard > LED_FOR and not body.sleeping and _own_car_near(part) and off < TOO_FAR:
			return
		var done := off < 0.004 or off > TOO_FAR
		var place := Transform3D(Basis(turn), at)
		if not done:
			place = Transform3D(Basis(body.global_basis.get_rotation_quaternion().slerp(turn, LED)), body.global_position.lerp(at, LED))
		_put(part, place, Vector3.ZERO, Vector3.ZERO)
		if off > TOO_FAR:
			body.reset_physics_interpolation()
		if done:
			part.there = true
			body.sleeping = true
			if part.word.how & TOLD_SCENERY:
				_retire(part)
	elif part.fresh:
		var far := off > TOO_FAR
		_put(part, Transform3D(Basis(turn if far else body.global_basis.get_rotation_quaternion().slerp(turn, 0.4)), at if far else body.global_position.lerp(at, 0.4)),
			part.word.linear, part.word.angular)
		if far:
			body.reset_physics_interpolation()
	part.fresh = false


## Whether our own car is pushing it, or about to.
func _own_car_near(part: Part) -> bool:
	return is_instance_valid(own_car) and (part.ridden_by == own_car or _inside(part, own_car, OWN_CAR_NEAR))


static func _put(part: Part, place: Transform3D, linear: Vector3, angular: Vector3) -> void:
	part.body.global_transform = place
	part.body.linear_velocity = linear
	part.body.angular_velocity = angular
