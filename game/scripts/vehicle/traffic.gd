# SPDX-License-Identifier: GPL-3.0-or-later
# What a bot can see of the cars around it, and the ordinary driving sense
# that follows: pick a lane with room in it, don't run into the car in front,
# don't turn into the one alongside. It never touches the pedals itself; the
# driver decides when to listen (and when ramming is the point, it doesn't).
class_name Traffic
extends RefCounted

const GROUP := "dh_cars"
const SCAN_SECONDS := 0.05
const LANE_SECONDS := 0.15
const LANES: Array[float] = [-5.6, -4.2, -2.8, -1.4, 0.0, 1.4, 2.8, 4.2, 5.6]
const CAR_LENGTH := 5.4
const CAR_WIDTH := 2.0
## Sideways room a passing car wants, centre to centre.
const PASSING_ROOM := 3.0
const LOOK_AHEAD := 45.0

## Cars this bot isn't trying to avoid right now (it means to hit them).
var ignored: Array = []
## Metres it stays behind the car in front.
var room := 2.0
var _car: DHVehicle
var _track: RaceTrack
var _trailer: Trailer
var _near: Array = []  # [car, ahead m, right m, its speed along our nose, its drift to our right, centre to centre nose to tail, and door to door]
var _scan_left := 0.0
var _lane_left := 0.0
var _lane := 0.0


func _init(car: DHVehicle, track: RaceTrack, trailer: Trailer) -> void:
	_car = car
	_track = track
	_trailer = trailer
	# Spread the bots' thinking over different ticks, by name so that a seeded
	# round replays.
	_scan_left = fposmod(hash(car.name) * 0.618034, 1.0) * SCAN_SECONDS


## Looks around. Call every physics tick.
func update(delta: float) -> void:
	_lane_left -= delta
	_scan_left -= delta
	if _scan_left > 0.0:
		return
	_scan_left += SCAN_SECONDS
	_near.clear()
	var to_local := _car.global_transform.affine_inverse()
	var nose := -_car.global_basis.z
	var side := _car.global_basis.x
	for node in _car.get_tree().get_nodes_in_group(GROUP):
		var other := node as DHVehicle
		if other == null or other == _car or other == _trailer or other in ignored:
			continue
		if not ignored.is_empty() and _trailer != null and _trailer.carries(other):
			continue
		var at := to_local * other.global_position
		if absf(at.x) > 12.0 or at.z > 10.0 or at.z < -LOOK_AHEAD or absf(at.y) > 2.0:
			continue
		var drift := (other.linear_velocity - _car.linear_velocity).dot(side)
		_near.append([other, -at.z, at.x, other.linear_velocity.dot(nose), drift, length_between(other), width_between(other)])


## The cars around, as of the last look (see _near).
func near() -> Array:
	return _near


## The car nearest to `car`, close enough to have touched it, or null.
static func nearest_to(car: DHVehicle) -> DHVehicle:
	var found: DHVehicle = null
	var nearest := 7.0
	for node in car.get_tree().get_nodes_in_group(GROUP):
		var other := node as DHVehicle
		if other != null and other != car and other.global_position.distance_to(car.global_position) < nearest:
			nearest = other.global_position.distance_to(car.global_position)
			found = other
	return found


## The lateral line (metres from the centreline) with the most room, near
## `preferred`. `keep_off` is a line to stay well clear of (the rig's), or NAN.
func pick_lane(preferred: float, keep_off := NAN) -> float:
	if _lane_left > 0.0:
		return _lane
	_lane_left = LANE_SECONDS
	var lap := _track.lap_length()
	var me := _track.where(_car)
	var my_speed := maxf(_car.get_forward_speed(), 4.0)
	var others := []
	for seen in _near:
		var other: DHVehicle = seen[0]
		if _trailer != null and _trailer.carries(other):
			continue
		var at := _track.where(other)
		others.append([fposmod(at.x - me.x + lap * 0.5, lap) - lap * 0.5, at.y, maxf(seen[3], 0.0), seen[5]])
	var best := INF
	for lane in LANES:
		var cost := absf(lane - preferred) * 0.35 + absf(lane - me.y) * 0.25 + absf(lane - _lane) * 0.25
		if not is_nan(keep_off):
			cost += maxf(0.0, 4.5 - absf(lane - keep_off)) * 6.0
		for other in others:
			var gap: float = other[0]
			var at_lateral: float = other[1]
			if absf(gap) < float(other[3]) + 1.0:
				# Alongside: its lane is taken, and so is everything past it.
				var beyond := signf(lane - me.y) == signf(at_lateral - me.y) \
					and absf(lane - me.y) > absf(at_lateral - me.y) - PASSING_ROOM
				if beyond:
					cost += 8.0
			elif gap > 0.0:
				var overlap := clampf(1.0 - (absf(lane - at_lateral) - CAR_WIDTH) / (PASSING_ROOM - CAR_WIDTH), 0.0, 1.0)
				# Only cars we'd reach soon matter; wrecks and strays the most.
				var closing := my_speed - float(other[2])
				var reach := gap / maxf(closing, 0.5)
				cost += overlap * clampf(6.0 / maxf(reach, 0.6), 0.3, 8.0)
		if cost < best:
			best = cost
			_lane = lane
	return _lane


## Centre to centre when nose touches tail, and door touches door.
func length_between(other: DHVehicle) -> float:
	return (_size(_car).y + _size(other).y) * 0.5


func width_between(other: DHVehicle) -> float:
	return (_size(_car).x + _size(other).x) * 0.5


static func _size(car: DHVehicle) -> Vector2:
	return car.body_size if car.body_size.y > 1.0 else Vector2(CAR_WIDTH, CAR_LENGTH)


## `desired` speed, held down so we follow the car in front instead of
## driving into it.
func limit_speed(desired: float) -> float:
	var speed := maxf(_car.get_forward_speed(), 0.0)
	for seen in _near:
		var gap: float = seen[1] - seen[5]
		if seen[1] < 2.0:
			continue
		# Where it will be across our nose by the time we get there.
		var closing := maxf(speed - float(seen[3]), 0.5)
		var across: float = seen[2] + float(seen[4]) * clampf(gap / closing, 0.0, 1.0)
		if minf(absf(across), absf(seen[2])) > float(seen[6]) + 0.3:
			continue
		# Fast enough to arrive at a car's gap with the brakes comfortably on.
		var theirs := maxf(float(seen[3]), 0.0)
		var safe := theirs + sqrt(2.0 * 3.0 * maxf(gap - room, 0.0)) if gap > room else theirs - (room - gap)
		# Keep rolling behind something parked, to be able to steer round it.
		desired = minf(desired, maxf(safe, 2.5))
	return desired


## `steer`, eased off when it would turn us into a car alongside.
func guard_steer(steer: float) -> float:
	for seen in _near:
		if absf(seen[1]) > float(seen[5]):
			continue
		var side := signf(seen[2])
		var room := absf(seen[2]) - float(seen[6])
		# Closing on each other sideways eats the room before we get there.
		room += float(seen[4]) * side * 0.4
		if room < 1.5:
			var most := clampf(room * 0.25 - 0.08, -0.12, 0.3)
			steer = minf(steer, most) if side > 0.0 else maxf(steer, -most)
	return steer


## The nearest car waiting for (or driving up) the ramp ahead of us, or null.
## `local` is our position in the trailer's space.
func ahead_in_queue(local: Vector3) -> DHVehicle:
	var to_trailer := _trailer.global_transform.affine_inverse()
	var nearest: DHVehicle = null
	var nearest_z := -INF
	for seen in _near:
		var other: DHVehicle = seen[0]
		if not other.is_alive() or _trailer.carries(other):
			continue
		var at := to_trailer * other.global_position
		if absf(at.x) < 2.6 and at.z > _trailer.deck_length * 0.5 - 1.0 and at.z < local.z - 1.5 and at.z > nearest_z:
			nearest_z = at.z
			nearest = other
	return nearest
