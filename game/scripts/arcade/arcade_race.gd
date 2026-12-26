# SPDX-License-Identifier: GPL-3.0-or-later
# The items of an arcade race: crates across the track, what the cars carry,
# and everything thrown, spilled or bolted on.
#
# The host (or a lone player) decides who picks up, throws and gets hit.
# Clients hear about it in reliable events (see _tell) and fly the things and
# spin their own car themselves, so both look right without waiting for
# snapshots. Other cars follow the host as always.
class_name ArcadeRace
extends Node3D

const Kind := ArcadeItems.Kind
## Things on the track.
enum Thing { WRENCH, TIRE, BOMB, OIL }
## What a car can be going through.
enum Effect { SPIN, NITRO, HOOKED, MUDDY, ARMOR, SAFE, GRIP }
## How something ended.
enum End { GONE, HIT, BANG }
enum Event { CRATE = 1, CARRY, THING, END, EFFECT, NOTE }
enum Note { GOT_HIT, BLOCKED, TOWED }

const EVENT_KIND := 2  # first byte of our packets (RoundNet has the others)

## A race is about this long, whatever the lap.
const DISTANCE := 4500.0  # m
## Arcade cars are livelier than the real thing.
const POWER := 1.3
const GRIP := 1.25
const BODY := 1.6

const ROW_SPACING := 150.0
const FIRST_ROW := 90.0
const CRATES_ACROSS := 5
const CRATE_REACH := Vector2(1.9, 2.6)  # sideways, along
const CRATE_BACK_SECONDS := 4.0
## Finding out what's in it.
const OPENING_SECONDS := 1.0

const SECONDS := {Effect.SPIN: 1.4, Effect.NITRO: 2.4, Effect.HOOKED: 2.6, Effect.MUDDY: 5.0, Effect.ARMOR: 12.0, Effect.SAFE: 2.0, Effect.GRIP: 3.9}
const SPIN_GRIP := 0.25
## On nitro, and for 1.5 s after, the car goes where it's steered: the tires
## can't do that alone, and with that much grip they'd roll it over.
const NITRO_GRIP := 1.5
const RAILS_FADE := 0.5  # s, letting go of it gently
const RAILS_SIDE := 9.0  # 1/s, how fast sliding sideways ends
const RAILS_TURN := 10.0  # 1/s, how fast it takes up a turn
const RAILS_RADIUS := 8.0  # m, the tightest turn
const RAILS_CORNERING := 24.0  # m/s²
const NITRO_PUSH := 7.0  # m/s²
const NITRO_TOP := 55.0  # m/s
const HOOK_REACH := 70.0
const HOOK_PUSH := 7.0
const HOOK_DRAG := 3.0
const BANG_REACH := 9.0
const BANG_SPIN := 5.5
const BANG_DAMAGE := 9500.0  # N s
## What a car that was towed in is patched up to.
const TOWED_HEALTH := 75
const TAPE_HEALTH := 55

const LIFE := {Thing.WRENCH: 2.8, Thing.TIRE: 9.0, Thing.BOMB: 1.7, Thing.OIL: 30.0}
const RADIUS := {Thing.WRENCH: 0.45, Thing.TIRE: 0.4, Thing.BOMB: 0.35, Thing.OIL: 1.9}
const HEIGHT := {Thing.WRENCH: 0.75, Thing.TIRE: 0.36, Thing.BOMB: 0.2, Thing.OIL: 0.0}
const MOST_THINGS := 48
const WRENCH_TURN := 1.3  # rad/s it curves after somebody
const WRENCH_SEES := 45.0
const GRAVITY := 16.0
## Yours can't hit you before it's clear of your car.
const OWNER_SAFE := 0.7

signal carrying_changed(id: int)
signal effect_started(id: int, effect: int)
signal noted(kind: int, id: int, by: int, thing: int)
signal thing_ended(at: Vector3, thing: int, how: int)

## Crates: {at (world), along, lateral, back_in (0: it's there)}.
var crates: Array[Dictionary] = []
## Per car: what it carries, how many goes, and seconds until it's open.
var carried := PackedInt32Array()
var goes := PackedInt32Array()
var opening := PackedFloat32Array()
## Number -> {thing, owner, pos, vel, age, along (hint), target, bounces}.
var things := {}

var _round: Node
var _track: RaceTrack
var _cars: Array[Car] = []
var _half_sizes := PackedVector2Array()
## Per car: Effect -> seconds left.
var _effects: Array[Dictionary] = []
## Per car: who's on the other end of the hook.
var _hooked := PackedInt32Array()
var _spin_way := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _next := 1
var _turn := 0
## Where every car is, metres along the lap and across, a step old at most.
var _along := PackedFloat32Array()
var _across := PackedFloat32Array()
## Per bot: seconds it has had something in its hands.
var _bot_holding := PackedFloat32Array()
var _rows := {}  # row number -> [along, crate numbers]


func setup(round_node: Node, seed_value: int) -> void:
	_round = round_node
	_track = round_node._track
	_cars = round_node.cars
	_rng.seed = seed_value
	for car in _cars:
		carried.append(Kind.NONE)
		goes.append(0)
		opening.append(0.0)
		_along.append(0.0)
		_across.append(0.0)
		_effects.append({})
		_hooked.append(-1)
		_spin_way.append(1.0)
		_bot_holding.append(0.0)
		_half_sizes.append(car.body_size * 0.5 if car.body_size.y > 1.0 else Vector2(1.0, 2.7))
		var here := _track.where(car)
		_along[-1] = here.x
		_across[-1] = here.y
	_place_crates()


static func laps_for(lap: float) -> int:
	return clampi(roundi(DISTANCE / lap), 2, RaceRules.LAPS)


## Livelier cars, the same in every mode: a client predicts its own.
static func tune(car: Car) -> void:
	car.engine_torque_scale *= POWER
	car.grip_scale *= GRIP
	car.body_strength = clampf(car.body_strength * BODY, 0.1, 10.0)


# --- Crates -----------------------------------------------------------------

func _place_crates() -> void:
	var lap := _track.lap_length()
	var rows := maxi(int((lap - FIRST_ROW) / ROW_SPACING), 1)
	for row in rows:
		var along := FIRST_ROW + row * (lap - FIRST_ROW) / rows
		if absf(_track.path.bank(along)) > 0.001 or not _track.is_clear(_track.point_at(along), along, _track.track_width * 0.5):
			along = _better_place(along)
			if along < 0.0:
				continue
		var room := _track.track_width - 5.0
		var numbers := []
		for i in CRATES_ACROSS:
			var lateral := (i / (CRATES_ACROSS - 1.0) - 0.5) * room
			numbers.append(crates.size())
			crates.append({"at": _track.to_global(_track.point_at(along, lateral)), "along": along, "lateral": lateral, "back_in": 0.0})
		_rows[row] = [along, numbers]


## Near `along`, on the level and clear of any crossing; -1 if there's no
## such place.
func _better_place(along: float) -> float:
	for step in range(1, 12):
		for way: float in [1.0, -1.0]:
			var there := clampf(along + way * step * 5.0, FIRST_ROW * 0.5, _track.lap_length() - 20.0)
			if absf(_track.path.bank(there)) <= 0.001 and _track.is_clear(_track.point_at(there), there, _track.track_width * 0.5):
				return there
	return -1.0


func _open_crates(delta: float) -> void:
	for number in crates.size():
		var crate := crates[number]
		if crate.back_in > 0.0:
			crate.back_in = maxf(crate.back_in - delta, 0.0)
	if not _decides():
		return
	var lap := _track.lap_length()
	for id in _cars.size():
		if id % 2 != _turn % 2 or not _cars[id].is_alive():
			continue  # half of the cars each step
		var here := Vector2(_along[id], _across[id])
		for row: int in _rows:
			if absf(fposmod(here.x - _rows[row][0] + lap * 0.5, lap) - lap * 0.5) > CRATE_REACH.y:
				continue
			for number: int in _rows[row][1]:
				var crate := crates[number]
				if crate.back_in <= 0.0 and absf(here.y - crate.lateral) < CRATE_REACH.x:
					_open(number, id)
					break


func _open(number: int, id: int) -> void:
	_crate_taken(number)
	_tell(Event.CRATE, func(buf: StreamPeerBuffer): buf.put_u8(number))
	if carried[id] != Kind.NONE or _round.is_done(id):
		return  # hands full: it's only smashed
	var order: Array = _round.order()
	var place := maxi(order.find(id), 0)
	var kind := ArcadeItems.roll(place / maxf(_cars.size() - 1.0, 1.0), 1.0 - _condition(id), _rng)
	give(id, kind)


func _crate_taken(number: int) -> void:
	crates[number].back_in = CRATE_BACK_SECONDS


## 0-1: the state of the worst of what keeps a car going.
func _condition(id: int) -> float:
	var worst := 100.0
	for zone in [Car.Zone.ENGINE, Car.Zone.RADIATOR, Car.Zone.WHEEL_FL, Car.Zone.WHEEL_FR]:
		worst = minf(worst, _cars[id].get_zone_health(zone))
	return clampf(worst / 100.0, 0.0, 1.0)


func give(id: int, kind: int) -> void:
	_carry(id, kind, ArcadeItems.uses(kind), OPENING_SECONDS)


func _carry(id: int, kind: int, count: int, wait: float) -> void:
	_now_carries(id, kind, count, wait)
	_tell(Event.CARRY, func(buf: StreamPeerBuffer):
		buf.put_u8(id)
		buf.put_u8(kind)
		buf.put_u8(count)
		buf.put_u8(roundi(wait * 100.0)))


func _now_carries(id: int, kind: int, count: int, wait: float) -> void:
	carried[id] = kind
	goes[id] = count
	opening[id] = wait
	_bot_holding[id] = 0.0
	carrying_changed.emit(id)


# --- Using them ---------------------------------------------------------------

## Host: car `id` uses what it has. `back`: over the shoulder.
func use(id: int, back := false) -> void:
	if not _decides() or id < 0 or id >= _cars.size() or carried[id] == Kind.NONE or opening[id] > 0.0:
		return
	if _round.phase != _round.Phase.RACING or not _cars[id].is_alive() or has(id, Effect.SPIN):
		return
	match carried[id]:
		Kind.NITRO:
			start(id, Effect.NITRO)
		Kind.OIL:
			_throw(id, Thing.OIL, true)
		Kind.WRENCH, Kind.TOOLBOX:
			_throw(id, Thing.WRENCH, back)
		Kind.BOMB:
			_throw(id, Thing.BOMB, back)
		Kind.TIRE:
			_throw(id, Thing.TIRE, back)
		Kind.HOOK:
			var ahead := next_ahead(id, HOOK_REACH)
			if ahead < 0:
				return  # nobody to hook: keep it
			start(id, Effect.HOOKED, ahead)
			_note(Note.GOT_HIT, ahead, id, Kind.HOOK)
		Kind.MUD:
			_throw_mud(id)
		Kind.ARMOR:
			start(id, Effect.ARMOR)
		Kind.REPAIR:
			_patch_up(id, TAPE_HEALTH)
	var left := goes[id] - 1
	_carry(id, carried[id] if left > 0 else Kind.NONE, maxi(left, 0), 0.0)


## The nearest car up the road within `reach` metres, or -1.
func next_ahead(id: int, reach: float) -> int:
	return _nearest(id, reach, 1.0)


func next_behind(id: int, reach: float) -> int:
	return _nearest(id, reach, -1.0)


func _nearest(id: int, reach: float, way: float) -> int:
	var lap := _track.lap_length()
	var here := _along[id]
	var best := reach
	var found := -1
	for other in _cars.size():
		if other == id or not _cars[other].is_alive() or _round.is_done(other):
			continue
		var gap := (fposmod(_along[other] - here + lap * 0.5, lap) - lap * 0.5) * way
		if gap > 1.5 and gap < best:
			best = gap
			found = other
	return found


func _throw(id: int, thing: int, back: bool) -> void:
	var car := _cars[id]
	var way := car.global_basis.z if back else -car.global_basis.z
	way.y = 0.0
	way = way.normalized()
	var start_at := car.global_position + way * (_half_sizes[id].y + 0.8)
	var going := car.linear_velocity
	going.y = 0.0
	var vel := Vector3.ZERO
	match thing:
		Thing.WRENCH:
			vel = way * (maxf(going.dot(way), 0.0) + 24.0)
		Thing.TIRE:
			vel = way * (maxf(going.dot(way), 0.0) + 14.0)
		Thing.BOMB:
			vel = going + way * (9.0 if back else 15.0) + Vector3.UP * 5.5
		Thing.OIL:
			start_at += way * 1.6
	var target := -1
	if thing == Thing.WRENCH:
		target = next_behind(id, WRENCH_SEES) if back else next_ahead(id, WRENCH_SEES)
	var number := _next
	_next = _next % 65535 + 1
	_appear(number, thing, id, start_at, vel, target)
	_tell(Event.THING, func(buf: StreamPeerBuffer):
		buf.put_u16(number)
		buf.put_u8(thing)
		buf.put_u8(id)
		buf.put_8(target)
		_put_vector(buf, start_at)
		_put_vector(buf, vel))
	if things.size() > MOST_THINGS:
		_end(things.keys()[0], End.GONE)


func _appear(number: int, thing: int, owner_id: int, at: Vector3, vel: Vector3, target: int) -> void:
	var along := _track.where(_cars[owner_id]).x
	var made := {"thing": thing, "owner": owner_id, "pos": at, "vel": vel, "age": 0.0, "along": along, "target": target, "bounces": 0, "was": at}
	things[number] = made
	_keep_on_track(made)
	made.was = made.pos


## Everybody ahead gets an eyeful; from the front, whoever's behind.
func _throw_mud(id: int) -> void:
	var order: Array = _round.order()
	var place := order.find(id)
	var victims: Array = order.slice(0, maxi(place, 0)).filter(func(other): return not _round.is_done(other))
	if victims.is_empty():
		victims = order.slice(place + 1, place + 2)
	for other: int in victims:
		if _cars[other].is_alive() and not _blocked(other, id, Kind.MUD):
			start(other, Effect.MUDDY)
			_note(Note.GOT_HIT, other, id, Kind.MUD)


func _patch_up(id: int, amount: int) -> void:
	var state := _cars[id].get_damage_state()
	for zone in state.size():
		state[zone] = mini(state[zone] + amount, 100)
	_cars[id].set_damage_state(state)


# --- What it does to cars -------------------------------------------------------

func has(id: int, effect: int) -> bool:
	return _effects[id].has(effect)


func seconds_left(id: int, effect: int) -> float:
	return _effects[id].get(effect, 0.0)


func hooked_to(id: int) -> int:
	return _hooked[id] if has(id, Effect.HOOKED) else -1


## Host: something begins for car `id`. `other`: who's on the hook, or for a
## spin which way round (0 left, 1 right).
func start(id: int, effect: int, other := 0) -> void:
	_begin(id, effect, other)
	_tell(Event.EFFECT, func(buf: StreamPeerBuffer):
		buf.put_u8(id)
		buf.put_u8(effect)
		buf.put_u8(other))


func _begin(id: int, effect: int, other: int) -> void:
	var fresh := not has(id, effect)
	_effects[id][effect] = SECONDS[effect]
	var car := _cars[id]
	match effect:
		Effect.SPIN:
			_stop(id, Effect.NITRO)
			_stop(id, Effect.GRIP)
			_stop(id, Effect.HOOKED)
			_spin_way[id] = 1.0 if other == 0 else -1.0
			if fresh:
				car.grip_scale *= SPIN_GRIP
		Effect.NITRO:
			_begin(id, Effect.GRIP, 0)
		Effect.GRIP:
			if fresh:
				car.grip_scale *= NITRO_GRIP
		Effect.HOOKED:
			_hooked[id] = other
		Effect.SAFE:
			_stop(id, Effect.ARMOR)  # it did its job
	effect_started.emit(id, effect)


func _stop(id: int, effect: int) -> void:
	if not has(id, effect):
		return
	_effects[id].erase(effect)
	match effect:
		Effect.SPIN:
			_cars[id].grip_scale /= SPIN_GRIP
		Effect.GRIP:
			_cars[id].grip_scale /= NITRO_GRIP
		Effect.HOOKED:
			_hooked[id] = -1


## Host: car `id` was got by `by`. Spins it out, unless something's in the way.
func spin_out(id: int, by: int, with: int) -> bool:
	if has(id, Effect.SAFE) or has(id, Effect.SPIN) or not _cars[id].is_alive():
		return false
	if _blocked(id, by, with):
		return false
	start(id, Effect.SPIN, _rng.randi_range(0, 1))
	_note(Note.GOT_HIT, id, by, with)
	return true


## Whether armor takes it. That's what it's for, once.
func _blocked(id: int, by: int, with: int) -> bool:
	if has(id, Effect.SAFE):
		return true
	if not has(id, Effect.ARMOR):
		return false
	start(id, Effect.SAFE)
	_note(Note.BLOCKED, id, by, with)
	return true


## Whether this computer runs the physics of car `id`.
func _runs(id: int) -> bool:
	return _decides() or (id == _round.player_id and not _cars[id].freeze)


func _decides() -> bool:
	return _round.mode != _round.Mode.CLIENT


func _go_through_effects(delta: float) -> void:
	for id in _cars.size():
		if _effects[id].is_empty():
			continue
		var car := _cars[id]
		for effect: int in _effects[id].keys():
			if not has(id, effect):
				continue  # another one put a stop to it
			_effects[id][effect] -= delta
			if _runs(id):
				match effect:
					Effect.SPIN:
						_spin(id, car, delta)
					Effect.NITRO:
						_push(car, -car.global_basis.z, NITRO_PUSH * delta, NITRO_TOP)
					Effect.GRIP:
						_on_rails(car, minf(_effects[id][effect] / RAILS_FADE, 1.0), delta)
			if effect == Effect.HOOKED:
				_reel_in(id, delta)
			if has(id, effect) and _effects[id][effect] <= 0.0:
				_stop(id, effect)
				if effect == Effect.SPIN:
					_effects[id][Effect.SAFE] = SECONDS[Effect.SAFE]


## Once round, and out of it facing the way it was going.
func _spin(id: int, car: Car, delta: float) -> void:
	var part: float = 1.0 - _effects[id][Effect.SPIN] / SECONDS[Effect.SPIN]
	var rate: float = TAU / SECONDS[Effect.SPIN] * (1.0 - cos(TAU * clampf(part, 0.0, 1.0))) * _spin_way[id]
	var up := car.global_basis.y
	car.angular_velocity += up * (rate - car.angular_velocity.dot(up))
	var flat := car.linear_velocity * exp(-0.8 * delta)
	car.linear_velocity = Vector3(flat.x, car.linear_velocity.y, flat.z)


## Turns the car as it's steered, and what it's doing sideways into forward.
static func _on_rails(car: Car, much: float, delta: float) -> void:
	if much <= 0.0 or not car.is_alive() or range(4).filter(func(wheel): return car.is_wheel_in_contact(wheel)).size() < 3:
		return
	var up := car.global_basis.y
	var ahead := -car.global_basis.z
	var speed := car.linear_velocity.dot(ahead)
	if up.y < 0.6 or speed < 3.0:
		return  # tipping over, backing up or going into a wall: leave it alone
	var rate := -car.get_driver_input()[2] * minf(speed / RAILS_RADIUS, RAILS_CORNERING / speed)
	car.angular_velocity += up * (rate - car.angular_velocity.dot(up)) * much * (1.0 - exp(-RAILS_TURN * delta))
	var side := car.global_basis.x
	var slide := car.linear_velocity.dot(side)
	var left := slide * exp(-RAILS_SIDE * much * delta)
	# An impulse: setting the velocity would undo this tick's push.
	car.apply_central_impulse((side * (left - slide) + ahead * (sqrt(speed * speed + slide * slide - left * left) - speed)) * car.mass)


static func _push(car: Car, way: Vector3, speed: float, top: float) -> void:
	if range(4).any(func(wheel): return car.is_wheel_in_contact(wheel)) and car.linear_velocity.dot(way) < top:
		car.apply_central_impulse(way * speed * car.mass)


func _reel_in(id: int, delta: float) -> void:
	var other := _hooked[id]
	if other < 0 or not _cars[other].is_alive():
		_stop(id, Effect.HOOKED)
		return
	var line := _cars[other].global_position - _cars[id].global_position
	line.y = 0.0
	if line.length() < _half_sizes[id].y + _half_sizes[other].y + 1.0 or line.length() > HOOK_REACH * 1.3:
		_stop(id, Effect.HOOKED)
		return
	var way := line.normalized()
	if _runs(id):
		_push(_cars[id], way, HOOK_PUSH * delta, _cars[other].linear_velocity.dot(way) + 14.0)
	if _runs(other):
		_push(_cars[other], -way, HOOK_DRAG * delta, 0.0 if _cars[other].linear_velocity.dot(way) > 4.0 else -INF)


## Wrecked cars are out of a derby; here the tow truck brings them back.
func _tow_wrecks() -> void:
	for id in _cars.size():
		var car := _cars[id]
		if car.is_alive():
			continue
		var state := car.get_damage_state()
		for zone in state.size():
			state[zone] = maxi(state[zone], TOWED_HEALTH)
		car.set_damage_state(state)
		_round.respawn_car(car)
		start(id, Effect.SAFE)
		_note(Note.TOWED, id, id, 0)


# --- What's on the track ----------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _round == null or _round.phase != _round.Phase.RACING:
		return
	_turn = (_turn + 1) % 8
	if _decides():
		_tow_wrecks()
		for id in _cars.size():
			if id % 2 == _turn % 2:
				var here := _track.where(_cars[id])
				_along[id] = here.x
				_across[id] = here.y
	_open_crates(delta)
	for id in _cars.size():
		opening[id] = maxf(opening[id] - delta, 0.0)
	_go_through_effects(delta)
	_move_things(delta)
	if _decides():
		_let_bots_use_theirs(delta)


func _move_things(delta: float) -> void:
	for number: int in things.keys():
		if not things.has(number):
			continue  # went up with the one before
		var it: Dictionary = things[number]
		it.age += delta
		it.was = it.pos
		if it.thing != Thing.OIL:
			_fly(it, delta)
		var over: bool = it.age >= LIFE[it.thing] or it.bounces < 0
		if not _decides():
			# The host says when it's over; this is for when that got lost.
			if it.age > LIFE[it.thing] + 1.0:
				_ended(number, End.GONE, it.pos)
			continue
		if over:
			_end(number, End.BANG if it.thing == Thing.BOMB else End.GONE)
			continue
		var hit := _car_at(it)
		if hit >= 0:
			_strike(number, it, hit)


func _fly(it: Dictionary, delta: float) -> void:
	if it.thing == Thing.WRENCH and it.target >= 0:
		var to: Vector3 = _cars[it.target].global_position - it.pos
		var off := angle_difference(atan2(it.vel.x, it.vel.z), atan2(to.x, to.z))
		if absf(off) < 1.2:  # past it otherwise
			it.vel = (it.vel as Vector3).rotated(Vector3.UP, clampf(off, -WRENCH_TURN * delta, WRENCH_TURN * delta))
	if it.thing == Thing.BOMB:
		it.vel += Vector3.DOWN * GRAVITY * delta
	it.pos += it.vel * delta
	_keep_on_track(it)


## Follows the ground and minds the walls.
func _keep_on_track(it: Dictionary) -> void:
	var local := _track.to_local(it.pos)
	var on := _track.path.locate(local, it.along)
	it.along = on.x
	var edge: float = _track.track_width * 0.5 - RADIUS[it.thing] * (0.3 if it.thing == Thing.OIL else 1.0)
	if absf(on.y) > edge and _track.has_wall(on.x, signf(on.y)):
		var side := signf(on.y)
		var back := _track.to_global(_track.point_at(on.x, side * edge))
		it.pos = Vector3(back.x, it.pos.y, back.z)
		var out := _track.path.direction(on.x).cross(Vector3.UP) * side
		var into: float = it.vel.dot(out)
		if into > 0.0:
			if it.thing == Thing.WRENCH:
				it.bounces = -1  # that's the end of it
			else:
				it.vel -= out * into * (1.9 if it.thing == Thing.TIRE else 1.5)
				it.bounces += 1
		on.y = side * edge
	var ground: float = _track.to_global(_track.point_at(on.x, on.y)).y + HEIGHT[it.thing]
	if it.thing != Thing.BOMB:
		it.pos.y = ground
	elif it.pos.y < ground:
		it.pos.y = ground
		# It hops on and then rolls, hardly slower: whoever threw it is right
		# behind at full speed.
		var hop: float = absf(it.vel.y) * 0.35
		var kept := 0.93 if hop > 0.5 else 0.998
		it.vel = Vector3(it.vel.x * kept, hop if hop > 0.5 else 0.0, it.vel.z * kept)


## The car a thing is touching, or -1.
func _car_at(it: Dictionary) -> int:
	var radius: float = RADIUS[it.thing]
	for id in _cars.size():
		var car := _cars[id]
		if car.global_position.distance_squared_to(it.pos) > 36.0 or (id == it.owner and it.age < OWNER_SAFE):
			continue
		var at := car.global_transform.affine_inverse() * (it.pos as Vector3)
		var half := _half_sizes[id]
		if it.thing == Thing.OIL:
			# It takes a wheel in it, and a car on the ground.
			if absf(at.x) < half.x + radius * 0.6 and absf(at.z) < half.y * 0.6 + radius * 0.6 and absf(at.y) < 1.5:
				return id
		elif absf(at.x) < half.x + radius and absf(at.z) < half.y + radius and absf(at.y) < 1.5:
			return id
	return -1


func _strike(number: int, it: Dictionary, id: int) -> void:
	var with: int = [Kind.WRENCH, Kind.TIRE, Kind.BOMB, Kind.OIL][it.thing]
	match it.thing:
		Thing.BOMB:
			_end(number, End.BANG)
		Thing.OIL:
			if spin_out(id, it.owner, with):
				it.age += LIFE[Thing.OIL] * 0.34  # three cars take most of it away
				_cars[id].dirt = 1.0
		_:
			var car := _cars[id]
			if spin_out(id, it.owner, with):
				car.apply_impact(car.to_local(it.pos).limit_length(3.0), 4200.0)
			_end(number, End.HIT)


func _end(number: int, how: int) -> void:
	var it: Dictionary = things[number]
	var at: Vector3 = it.pos
	_tell(Event.END, func(buf: StreamPeerBuffer):
		buf.put_u16(number)
		buf.put_u8(how)
		_put_vector(buf, at))
	_ended(number, how, at)
	if how == End.BANG:
		for id in _cars.size():
			var away := _cars[id].global_position.distance_to(at)
			if away < BANG_REACH and not has(id, Effect.SAFE):
				var close := 1.0 - away / BANG_REACH
				if away < BANG_SPIN:
					if not spin_out(id, it.owner, Kind.BOMB):
						continue  # armored
				_cars[id].apply_impact(_cars[id].to_local(at).limit_length(3.0), BANG_DAMAGE * close)


## Everywhere: it's gone, and if it went off, so does whoever was near.
func _ended(number: int, how: int, at: Vector3) -> void:
	var thing := Thing.BOMB
	if things.has(number):
		thing = things[number].thing
		things.erase(number)
	thing_ended.emit(at, thing, how)
	if how != End.BANG:
		return
	for id in _cars.size():
		if not _runs(id) or has(id, Effect.SAFE) or has(id, Effect.ARMOR):
			continue
		var out := _cars[id].global_position - at
		if out.length() < BANG_REACH:
			var push := 7.0 * (1.0 - out.length() / BANG_REACH)
			out.y = 0.0
			_cars[id].apply_central_impulse((out.normalized() * push + Vector3.UP * push * 0.45) * _cars[id].mass)


# --- Bots -----------------------------------------------------------------------

## The lane a bot should take to a crate or round a slick, or `lane`.
func bot_lane(id: int, here: float, lane: float) -> float:
	var lap := _track.lap_length()
	var mine := _across[id]
	for number: int in things:
		var it: Dictionary = things[number]
		if it.thing != Thing.OIL:
			continue
		var gap := fposmod(it.along - here, lap)
		if gap < 45.0 and gap > 1.0 and id % 4 != 0:  # one in four never looks
			var lateral := _track.path.locate(_track.to_local(it.pos), it.along).y
			if absf(lateral - lane) < 3.2:
				var edge := _track.track_width * 0.5 - 2.5
				var side := 1.0 if lane >= lateral else -1.0
				if absf(lateral + side * 3.6) > edge:
					side = -side
				return lateral + side * 3.6
	if carried[id] != Kind.NONE:
		return lane
	for row: int in _rows:
		var gap := fposmod(_rows[row][0] - here, lap)
		if gap > 55.0 or gap < 2.0:
			continue
		var best := INF
		var found := lane
		for number: int in _rows[row][1]:
			var crate := crates[number]
			# Its own favourite among them, or they'd all go for the same one.
			var cost := absf(crate.lateral - mine) + absf(crate.lateral - lane) * 0.4 + float((id * 7 + number * 3) % 5) * 0.9
			if crate.back_in > gap / maxf(_cars[id].get_forward_speed(), 5.0):
				cost += 20.0
			if cost < best:
				best = cost
				found = crate.lateral
		return found if best < 12.0 else lane
	return lane


func _let_bots_use_theirs(delta: float) -> void:
	for id in _cars.size():
		if carried[id] == Kind.NONE or opening[id] > 0.0 or id % 8 != _turn:
			continue
		if _cars[id].get_node_or_null(^"Racer") == null:
			continue
		_bot_holding[id] += delta * 8.0
		if _bot_holding[id] < 0.6 + fposmod(id * 0.37, 1.0) * 1.6:
			continue
		var way := _bot_uses(id)
		if way != 0:
			use(id, way < 0)
			_bot_holding[id] = 0.0 if carried[id] != Kind.NONE else _bot_holding[id]


## 1 to use it now, -1 to throw it back, 0 to wait.
func _bot_uses(id: int) -> int:
	var tired := _bot_holding[id] > 14.0
	match carried[id]:
		Kind.NITRO:
			var clear := _track.distance_to_turn(_along[id]) > 60.0
			return 1 if clear or tired else 0
		Kind.OIL:
			return 1 if next_behind(id, 28.0) >= 0 or tired else 0
		Kind.WRENCH, Kind.TOOLBOX, Kind.TIRE, Kind.BOMB:
			var reach := 24.0 if carried[id] == Kind.BOMB else 38.0
			var ahead := next_ahead(id, reach)
			if ahead >= 0 and _in_line(id, ahead, 1.0):
				return 1
			var behind := next_behind(id, reach * 0.7)
			if behind >= 0 and _in_line(id, behind, -1.0) and _bot_holding[id] > 4.0:
				return -1
			return 1 if tired else 0
		Kind.HOOK:
			return 1 if next_ahead(id, HOOK_REACH * 0.8) >= 0 else 0
		Kind.REPAIR:
			return 1 if _condition(id) < 0.8 or tired else 0
	return 1


## Whether `other` is about where a throw would go.
func _in_line(id: int, other: int, way: float) -> bool:
	var to := _cars[id].to_local(_cars[other].global_position)
	return -to.z * way > 3.0 and absf(to.x) < 1.5 + absf(to.z) * 0.14


# --- Telling the others -------------------------------------------------------------

func _note(kind: int, id: int, by: int, with: int) -> void:
	noted.emit(kind, id, by, with)
	_tell(Event.NOTE, func(buf: StreamPeerBuffer):
		buf.put_u8(kind)
		buf.put_u8(id)
		buf.put_u8(by)
		buf.put_u8(with))


static func _put_vector(buf: StreamPeerBuffer, v: Vector3) -> void:
	for part: float in [v.x, v.y, v.z]:
		buf.put_float(part)


static func _get_vector(buf: StreamPeerBuffer) -> Vector3:
	return Vector3(buf.get_float(), buf.get_float(), buf.get_float())


## Host: sends an event to everyone in the round.
func _tell(event: int, write: Callable) -> void:
	if _round.net == null or not _decides():
		return
	var buf := StreamPeerBuffer.new()
	buf.put_u8(EVENT_KIND)
	buf.put_u8(_round.round_id)
	buf.put_u8(event)
	write.call(buf)
	_round.net.send_event(buf.data_array)


const SIZES := {Event.CRATE: 1, Event.CARRY: 4, Event.THING: 29, Event.END: 15, Event.EFFECT: 3, Event.NOTE: 4}


## Client: an event from the host. Checked like anything off the network.
func receive(data: PackedByteArray) -> void:
	if data.size() < 3 or data[0] != EVENT_KIND or data[1] != _round.round_id or data.size() != 3 + SIZES.get(data[2], -9):
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	buf.seek(3)
	match data[2]:
		Event.CRATE:
			var number := buf.get_u8()
			if number < crates.size():
				_crate_taken(number)
		Event.CARRY:
			var id := buf.get_u8()
			var kind := buf.get_u8()
			var count := buf.get_u8()
			var wait := buf.get_u8() / 100.0
			if id < _cars.size() and kind < ArcadeItems.NAMES.size():
				_now_carries(id, kind, count, wait)
		Event.THING:
			var number := buf.get_u16()
			var thing := buf.get_u8()
			var owner_id := buf.get_u8()
			var target := buf.get_8()
			var at := _get_vector(buf)
			var vel := _get_vector(buf)
			if thing in Thing.values() and owner_id < _cars.size() and target >= -1 and target < _cars.size() and _sane(at) \
					and vel.is_finite() and vel.length() < 200.0 and things.size() <= MOST_THINGS:
				_appear(number, thing, owner_id, at, vel, target)
		Event.END:
			var number := buf.get_u16()
			var how := buf.get_u8()
			var at := _get_vector(buf)
			if how in End.values() and _sane(at):
				_ended(number, how, at)
		Event.EFFECT:
			var id := buf.get_u8()
			var effect := buf.get_u8()
			var other := buf.get_u8()
			if id < _cars.size() and effect in Effect.values() and other < _cars.size() + 2 and (effect != Effect.HOOKED or other < _cars.size()):
				_begin(id, effect, other)
		Event.NOTE:
			var kind := buf.get_u8()
			var id := buf.get_u8()
			var by := buf.get_u8()
			var with := buf.get_u8()
			if kind in Note.values() and id < _cars.size() and by < _cars.size() and with < ArcadeItems.NAMES.size():
				noted.emit(kind, id, by, with)


static func _sane(at: Vector3) -> bool:
	return at.is_finite() and at.length() < 1000.0
