# SPDX-License-Identifier: GPL-3.0-or-later
# Bot for the demo derby: picks somebody, runs into them, backs off for
# another go. It aims for front wheels and radiators, saves its own by hitting
# with the boot the more the nose has suffered, and leaves alone whoever it
# can't get at.
extends "res://scripts/vehicle/bot_base.gd"

const CHOOSE_SECONDS := 2.5
## Impulse (N s) worth backing off for another run.
const GOOD_HIT := 3000.0
## Target this close to straight behind (radians) gets the boot.
const REVERSE_CONE := 0.6
## The same once its own nose is wrecked.
const REVERSE_CONE_HURT := 1.9
## Metres ahead of a car's middle to aim: the front axle and the radiator.
const WEAK_SPOT := 1.4
## Closer than this there's no run-up worth having.
const RUN_UP := 7.0
## The same for who must leave a dent before the officials stop them.
const LONG_RUN_UP := 13.0
## Seconds to leave somebody alone after getting nowhere with them.
const GIVE_UP_SECONDS := 6.0
const REVERSE_REACH := 24.0
## Close to the wall: stop backing away.
const WALL_MARGIN := 4.5
## Middle of the car to the wall with its side touching, or nearly.
const AGAINST_WALL := 1.8
## Whoever stays out of it has to go and hit somebody with this many seconds
## left on the officials' clock, or this few others running.
const HIT_IN_TIME := 42.0
const LAST_FEW := 2
## Keeping away: metres to stay off the wall, to the nearest car before it
## stops to wait, and how fast (m/s) it goes about it.
const OFF_THE_WALL := 6.0
const ROOM_ENOUGH := 17.0
const AWAY_SPEED := 9.0
## Gas given to an engine with no radiator left, by those who look after it,
## once the car rolls (m/s): getting a wreck to move takes all there is.
const NURSED := 0.5
const ROLLING := 1.5

## 0..1: how hard it drives and how short its run-ups are.
var aggression := 0.5
var rng := RandomNumberGenerator.new()
var target: DHVehicle
var _choose_left := 0.0
var _backwards := false
## Seconds left getting clear after a hit, which way (-1: in reverse) and how.
var _clear_left := 0.0
var _clear_way := -1.0
var _clear_steer := 0.0
var _cleared_for := 0.0
var _turned_back := false
var _pushing_for := 0.0
## Up to this speed (m/s) no more than this much of the lock, on snow.
const SNOW_PULLS_AWAY := 1.5
const SNOW_LOCK := 0.3

## Who we got nowhere with, and until when to forget them.
var _given_up := {}
var _clock := 0.0
## The event's rules and this car's number in them, to know how long it may
## still go without a hit (set by the round).
var rules: DerbyRules
var id := 0
var _quiet_spot := Vector3.ZERO
var _spot_left := 0.0
var _alone_by := INF
## Goes at getting clear without moving: each tries another way out.
var _wedged := 0


func _ready() -> void:
	_car.impacted.connect(_on_impacted)


func _physics_process(tick: float) -> void:
	var delta := _time_to_think(tick)
	if delta <= 0.0:
		return
	if track == null or not _fit_to_drive(delta):
		return
	_choose_left -= delta
	_clock += delta
	if _clear_left > 0.0:
		_get_clear(delta)
		return
	if _stays_away():
		_keep_away(delta)
		return
	if target == null or not target.is_alive() or _choose_left <= 0.0:
		_choose_target()
	if target == null:
		state = "alone"
		_car.set_driver_input(0.0, 0.0, 0.0, true)
		return
	_attack(delta)


func _attack(delta: float) -> void:
	# Where they'll be when we arrive.
	var gap := _car.global_position.distance_to(target.global_position)
	var arrive := clampf(gap / maxf(_car.linear_velocity.length(), 6.0), 0.0, 1.5)
	var aim := target.global_position - target.global_basis.z * WEAK_SPOT + target.linear_velocity * arrive
	aim = _round_wrecks(aim)
	var local := _car.to_local(aim)
	# A nudge doesn't count with the officials: who has to hit, hits hard.
	var pedal := 1.0 if _is_short_of_time() else lerpf(0.75, 1.0, aggression)
	if _backwards:
		state = "reverse in"
		# Backing up, the tail goes the way the wheel is turned.
		_go(-1.0, pedal, _off_the_wall(clampf(atan2(local.x, local.z) * 1.8, -1.0, 1.0)), delta)
	else:
		state = "ram"
		if not _is_slippery():
			_throttle_limit = DrivingUtil.ease_throttle(_car, _throttle_limit, delta)
			pedal = minf(pedal, maxf(_throttle_limit, 0.5))
		_go(1.0, minf(pedal, DrivingUtil.heading_throttle_cap(_car, aim)), _off_the_wall(DrivingUtil.steer_toward(_car, aim, steer_gain)), delta)
	# Locked together or against the wall: enough of that.
	_pushing_for = _pushing_for + delta if _car.linear_velocity.length() < 1.5 else 0.0
	if _pushing_for > 1.0 * _patience():
		_given_up[target.get_instance_id()] = _clock + GIVE_UP_SECONDS
		_start_clearing()


## Some would sooner let the others wreck each other, at least until the engine
## has nothing to lose, there are few left or the officials want to see a hit.
func _stays_away() -> bool:
	if mood == null or rules == null or not (mood.who.lies_low or _car.get_zone_health(Car.Zone.ENGINE) < mood.who.retreat * 100.0):
		return false
	return not _is_short_of_time() and _others(true).size() > LAST_FEW


## Whether the officials will stop this one soon, if it's the sort to let that happen.
func _is_short_of_time() -> bool:
	return mood != null and rules != null and mood.who.retreat > 0.0 and rules.progress(id) * rules.hit_seconds < HIT_IN_TIME


## Makes for wherever the others aren't, in the open: pushed into the wall, a
## car takes it twice. Far enough from everybody it waits, and saves its engine.
func _keep_away(delta: float) -> void:
	target = null
	_spot_left -= delta
	if _spot_left <= 0.0:
		_spot_left = 0.5
		_look_for_room()
	if _alone_by > ROOM_ENOUGH and _car.linear_velocity.length() < 4.0:
		state = "lie low"
		_pushing_for = 0.0
		_car.set_driver_input(0.0, 0.0, 0.0, true)
		return
	state = "keep away"
	var local := _car.to_local(_quiet_spot)
	_backwards = local.z > 0.0
	var turn := clampf(atan2(local.x, local.z) * 1.8, -1.0, 1.0) if _backwards else DrivingUtil.steer_toward(_car, _quiet_spot, steer_gain)
	_go(-1.0 if _backwards else 1.0, 0.9 if _car.linear_velocity.length() < AWAY_SPEED else 0.0, _off_the_wall(turn), delta)
	_pushing_for = _pushing_for + delta if _car.linear_velocity.length() < 1.0 else 0.0
	if _pushing_for > 1.0 * _patience():
		_start_clearing()


## Somewhere near with the others far from it, and from the way there.
func _look_for_room() -> void:
	var others := _others(true)
	var here := _car.global_position
	_alone_by = INF
	for other in others:
		_alone_by = minf(_alone_by, other.global_position.distance_to(here))
	var best := -INF
	for i in 12:
		var spot := here + Vector3(12.0, 0.0, 0.0).rotated(Vector3.UP, TAU * i / 12.0)
		# Short of the wall, if that's where it is.
		var at := track.track_coords(track.to_local(spot))
		var over := absf(at.y) - (track.track_width * 0.5 - OFF_THE_WALL)
		var worth := -3.0 * maxf(over, 0.0)
		# Straight on or straight back is quicker than turning.
		worth += 3.0 * absf((spot - here).normalized().dot(_car.global_basis.z))
		for other in others:
			# Where they'll be by then, and half way.
			var then := other.global_position + other.linear_velocity
			var near := minf(then.distance_to(spot), then.distance_to((spot + here) * 0.5))
			worth -= 60.0 / maxf(near, 2.0)
		if worth > best:
			best = worth
			_quiet_spot = spot


func _get_clear(delta: float) -> void:
	state = "back off"
	_clear_left -= delta
	var heading := -_car.global_basis.z * _clear_way
	var here := absf(track.where(_car).y)
	var ahead := absf(track.track_coords(track.to_local(_car.global_position + heading * 3.5)).y)
	if ahead > track.track_width * 0.5 - WALL_MARGIN + 3.0 and ahead > here + 1.5 and _car.linear_velocity.dot(heading) > 0.0:
		# No room to go on. If that was hardly a start, go out the other way.
		if _cleared_for > 0.8 or _turned_back:
			_clear_left = 0.0
		else:
			_turned_back = true
			_clear_way = -_clear_way
			_clear_steer = _way_out(_clear_way)
	_cleared_for += delta
	_go(_clear_way, 1.0 if _clear_way < 0.0 else 0.8, _off_the_wall(_clear_steer), delta)
	# Not budging: rock it the other way.
	_pushing_for = _pushing_for + delta if _car.linear_velocity.length() < 0.6 else 0.0
	if _pushing_for > 1.1 * _patience():
		_pushing_for = 0.0
		_wedged += 1
		_clear_way = -_clear_way
		_clear_steer = _way_out(_clear_way) if _wedged % 3 else rng.randf_range(-1.0, 1.0)
		_clear_left = maxf(_clear_left, 1.2 * _patience())
	elif _car.linear_velocity.length() > 2.5:
		_wedged = 0
	if _clear_left <= 0.0:
		_choose_target()


## It takes that much longer to get going on snow, so as much longer to tell
## whether it's getting anywhere.
func _patience() -> float:
	return 2.5 if _is_slippery() else 1.0


func _is_slippery() -> bool:
	return track.paving == RaceTrack.Paving.SNOW


## Pedal down, forward (1) or in reverse (-1). On snow that only spins a wheel,
## and a car pulls away best with its front wheels nearly straight.
func _go(way: float, pedal: float, steer: float, delta: float) -> void:
	if mood != null and mood.who.retreat > 0.0 and _car.get_zone_health(Car.Zone.RADIATOR) <= 0.0 and _car.linear_velocity.length() > ROLLING and not _is_short_of_time():
		pedal = minf(pedal, NURSED)
	if _is_slippery():
		_throttle_limit = DrivingUtil.ease_throttle(_car, _throttle_limit, delta, way)
		pedal = minf(pedal, _throttle_limit)
		if _car.linear_velocity.length() < SNOW_PULLS_AWAY:
			steer = clampf(steer, -SNOW_LOCK, SNOW_LOCK)
	_car.set_driver_input(pedal if way > 0.0 else 0.0, pedal if way < 0.0 else 0.0, steer, false)


func _start_clearing() -> void:
	_clear_way = 1.0 if _backwards else -1.0
	_cleared_for = 0.0
	_turned_back = false
	_clear_steer = _way_out(_clear_way)
	_clear_left = (rng.randf_range(1.6, 2.8) - aggression * 0.6) * _patience()
	_pushing_for = 0.0


## Flush with the wall, more than a little lock only presses the tail or the
## nose into it. Roll along and peel off.
func _off_the_wall(steer: float) -> float:
	if track.track_width * 0.5 - absf(track.where(_car).y) > AGAINST_WALL or absf((-_car.global_basis.z).dot(_across())) > 0.6:
		return steer
	return clampf(steer, -0.3, 0.3)


## Straight across the arena here, level.
func _across() -> Vector3:
	return track.transform_at(track.where(_car).x).basis.x


## Which way to turn the wheel to get clear going `way` (1 forward, -1 back):
## toward the side with fewer cars and more floor.
func _way_out(way: float) -> float:
	var best := INF
	var found := 0.0
	for steer: float in [-0.9, -0.35, 0.35, 0.9]:
		var end := _car.to_global(Vector3(steer * 3.0, 0.0, -way * 6.0))
		var cost := rng.randf_range(0.0, 1.5)
		var out := absf(track.track_coords(track.to_local(end)).y) - (track.track_width * 0.5 - WALL_MARGIN)
		cost += maxf(out, 0.0) * 3.0
		for other in _others(false):
			cost += maxf(0.0, 5.0 - other.global_position.distance_to(end))
		if cost < best:
			best = cost
			found = steer
	return found


## `aim`, shifted to pass a dead car that's in the way.
func _round_wrecks(aim: Vector3) -> Vector3:
	var from := _car.global_position
	var way := aim - from
	way.y = 0.0
	var far := way.length()
	if far < 4.0:
		return aim
	way /= far
	var right := way.cross(Vector3.UP)
	for other in _others(false):
		if other.is_alive():
			continue
		var to_it := other.global_position - from
		var along := to_it.dot(way)
		var across := to_it.dot(right)
		if along > 0.0 and along < far - 2.0 and along < 16.0 and absf(across) < 3.2:
			return other.global_position - right * (4.2 if across >= 0.0 else -4.2)
	return aim


## The other cars in here: only those still running, or the wrecks as well.
func _others(running: bool) -> Array[DHVehicle]:
	var found: Array[DHVehicle] = []
	for node in _car.get_tree().get_nodes_in_group(Traffic.GROUP):
		var other := node as DHVehicle
		if other != null and other != _car and other.get_parent() == _car.get_parent() and (other.is_alive() or not running):
			found.append(other)
	return found


## Somebody near, preferably side-on or already hurting; never the same
## choice for everyone, or the whole field would pile onto one car.
func _choose_target() -> void:
	_choose_left = CHOOSE_SECONDS
	var best := INF
	var before := target
	var hurry := _is_short_of_time()
	target = null
	for other in _others(true):
		var to_them := other.global_position - _car.global_position
		var cost := to_them.length() * rng.randf_range(0.7, 1.4)
		var side_on := absf(to_them.normalized().dot(other.global_basis.x))
		cost -= side_on * 6.0
		# Nearly done for: finish the job.
		cost -= (1.0 - other.get_zone_health(Car.Zone.ENGINE) / 100.0) * (mood.who.weakest if mood != null else 6.0)
		if mood != null and other == mood.enemy:
			cost -= 25.0
		if hurry:
			# It has to leave a dent: a good run at somebody who stays put.
			cost += maxf(LONG_RUN_UP - to_them.length(), 0.0) * 1.5 + other.linear_velocity.length() * 2.0
		else:
			cost += maxf(RUN_UP - to_them.length(), 0.0) * 1.5
		if _given_up.get(other.get_instance_id(), 0.0) > _clock:
			cost += 30.0
		cost -= 5.0 if other == before else 0.0
		if cost < best:
			best = cost
			target = other
	if target != null:
		var local := _car.to_local(target.global_position)
		_backwards = local.z > 0.0 and absf(atan2(local.x, local.z)) < _reverse_cone() and local.length() < REVERSE_REACH


## How far round behind us we'd sooner back into somebody than turn: more as
## the nose and radiator go.
func _reverse_cone() -> float:
	var left := minf(_car.get_zone_health(Car.Zone.FRONT), _car.get_zone_health(Car.Zone.RADIATOR)) / 100.0
	var cone := lerpf(REVERSE_CONE_HURT, REVERSE_CONE, clampf((left - 0.2) / 0.6, 0.0, 1.0))
	return maxf(cone, mood.who.rear) if mood != null else cone


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	if impulse > GOOD_HIT and _clear_left <= 0.0:
		_start_clearing()


func _is_parked() -> bool:
	return state == "lie low"


## Going round in circles is the whole idea.
func _may_dawdle() -> bool:
	return true
