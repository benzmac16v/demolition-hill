# SPDX-License-Identifier: GPL-3.0-or-later
# Bot that tries to win: lines up behind the trailer's ramp, drives up,
# creeps toward the front of the deck (leaving room for a second car) and
# holds the brake. When someone else is close to winning, an aggressive bot
# charges the ramp harder and with sloppier line-up, slamming into whoever
# is riding at the back.
extends Node

@export var max_closing_speed := 8.0  # m/s faster than the truck when far behind
@export var boarding_margin := 2.5    # m/s faster than the truck when closing in
@export var ramp_attack_margin := 5.0 # m/s faster than the truck when driving up the ramp
@export var merge_distance := 12.0    # m behind the ramp tail where the bot lines up
@export var steer_gain := 1.4

## Seconds nearly stationary (and not riding) before asking for a respawn.
@export var stuck_seconds := 4.0

## Emitted when the bot is stuck (flipped, high-centred, wedged).
signal stuck

## Beyond this distance behind the ramp (along the track) the bot follows the
## racing line instead of aiming straight at the trailer.
@export var track_follow_distance := 25.0

var truck: DHVehicle
var trailer: Trailer
var track: OvalTrack
## 0..1: how early and how hard this bot goes after riders.
var aggression := 0.5
## Highest hold progress (0..1) among other cars on the trailer; set by the round.
var threat := 0.0
## The rider with that hold progress (null if nobody else is holding).
var threat_car: DHVehicle
## Which flank this bot rams a rider from (+1 right, -1 left); set by the
## round from its seeded bot RNG so rounds replay from their seed.
var charge_side := 1.0
## Current decision, for debugging and tests.
var state := ""
var _stuck_for := 0.0
## Seconds pushing on the throttle without getting anywhere (nose in a wall).
var _blocked_for := 0.0
var _reverse_left := 0.0
var _reverse_steer := 0.0

@onready var _car: DHVehicle = get_parent()


func _physics_process(delta: float) -> void:
	if truck == null or trailer == null:
		return
	if not _car.is_alive():
		state = "dead"
		_car.set_driver_input(0.0, 0.0, 0.0, false)
		return
	var moving := _car.linear_velocity.length() > 0.7 or _car.get_ground_relative_speed() > 0.7
	_stuck_for = 0.0 if moving or trailer.carries(_car) else _stuck_for + delta
	if _stuck_for >= stuck_seconds:
		_stuck_for = 0.0
		stuck.emit()
		return
	var tr := trailer.global_transform
	var local := tr.affine_inverse() * _car.global_position
	var truck_speed := truck.get_forward_speed()
	if not trailer.carries(_car) and _unstick(delta):
		return

	if trailer.carries(_car):
		if _charging() and _car_ahead_on_deck(local):
			# Aboard behind the leader: keep shoving instead of parking.
			state = "shove"
			var aim := tr * Vector3(0.5 * charge_side, 0.0, local.z - 5.0)
			_car.set_driver_input(1.0, 0.0, DrivingUtil.steer_toward(_car, aim, 1.5), false)
			return
		state = "ride"
		_ride(local)
		return

	var ramp_tail_z := trailer.deck_length * 0.5 + trailer.ramp_length
	if track != null and _follow_track(tr * Vector3(0.0, 0.0, ramp_tail_z), truck_speed):
		return
	if _charging() and threat_car != null and _flank_attack(local, tr, truck_speed):
		return
	var behind := local.z > trailer.deck_length * 0.5 - 1.0
	var gap := local.z - ramp_tail_z
	var target: Vector3
	var desired: float
	var alongside := not behind and local.z > -trailer.deck_length * 0.5 - 6.0 \
		and absf(local.x) < trailer.deck_width * 0.5 + 3.0
	if alongside:
		# Beside the trailer: ease off and drop back on our own side so we
		# don't shove it sideways, then line up behind it.
		state = "alongside"
		var side := 1.0 if local.x >= 0.0 else -1.0
		target = tr * Vector3(side * 4.5, 0.0, local.z - 10.0)
		desired = truck_speed - 3.0
	elif behind and gap < merge_distance and absf(local.x) < 3.0 and _boarding_ok(local, tr, _charging()):
		# Merge onto the trailer's centreline a few metres ahead and drive up
		# (harder when charging a rider who's about to win).
		state = "charge" if _charging() else "attack"
		# A charging bot aims off-centre to clip the rider's rear corner and
		# spin them off the side; a boarding bot keeps to the centreline.
		var offset := (0.6 * charge_side) if _charging() else 0.0
		target = tr * Vector3(offset, 0.0, local.z - 6.0)
		desired = truck_speed + ramp_attack_margin + (4.0 * aggression if _charging() else 0.0)
	elif behind and gap < merge_distance:
		# Close behind but not lined up (or rig turning): hold station a few
		# metres back on the centreline; drops back off the ramp if misaligned.
		state = "hold"
		target = tr * Vector3(0.0, 0.0, minf(local.z, ramp_tail_z + 6.0) - 6.0)
		desired = truck_speed + clampf((gap - 6.0) * 0.5, -3.0, 2.0)
	else:
		# Close in on the ramp tail; faster the further behind.
		state = "close"
		target = tr * Vector3(0.0, 0.0, ramp_tail_z + 4.0)
		var distance := _car.global_position.distance_to(target)
		var max_close := max_closing_speed + (3.0 if _charging() else 0.0)
		desired = truck_speed + clampf(distance * 0.4, boarding_margin, max_close)
	if track != null and state == "close":
		var here := track.lap_fraction(_car.global_position) * track.lap_length()
		desired = minf(desired, track.corner_speed_limit(here))
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	pedals[0] = minf(pedals[0], DrivingUtil.heading_throttle_cap(_car, target))
	_car.set_driver_input(pedals[0], pedals[1], steer, false)


## Side attack on a rider about to win: come up beside the trailer level with
## them, then steer into their flank to shove them off the 3 m deck.
## Returns false when not in position for it (e.g. still far behind).
func _flank_attack(local: Vector3, tr: Transform3D, truck_speed: float) -> bool:
	var rider := tr.affine_inverse() * threat_car.global_position
	var half_width := trailer.deck_width * 0.5
	if local.z > trailer.deck_length * 0.5 + trailer.ramp_length + 14.0:
		return false  # still well behind: the normal approach brings us up
	var side := signf(local.x) if absf(local.x) > 0.5 else charge_side
	var level := absf(local.z - rider.z) < 1.8
	var target: Vector3
	var desired: float
	if level and absf(local.x) < half_width + 3.5:
		state = "ram"
		target = threat_car.global_position
		desired = truck_speed + 2.0
	else:
		state = "flank"
		target = tr * Vector3(side * (half_width + 2.8), 0.0, rider.z + 1.0)
		desired = truck_speed + clampf((local.z - rider.z) * 0.5, -3.0, 4.0)
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	_car.set_driver_input(pedals[0], pedals[1], steer, false)
	return true


## Nose against a wall or a wreck: back out with the wheels turned the other
## way, like a driver would, before the slower respawn kicks in.
func _unstick(delta: float) -> bool:
	if _reverse_left > 0.0:
		_reverse_left -= delta
		state = "reverse"
		_car.set_driver_input(0.0, 1.0, -_reverse_steer, false)
		return true
	var input := _car.get_driver_input()
	var pushing := input[0] > 0.25 and _car.get_forward_speed() < 1.0
	_blocked_for = _blocked_for + delta if pushing else 0.0
	if _blocked_for > 1.2:
		_blocked_for = 0.0
		_reverse_left = 1.6
		_reverse_steer = signf(input[2]) if absf(input[2]) > 0.2 else 1.0
	return false


## Far from the trailer: drive the racing line. Returns false when close
## enough to switch to the direct line-up logic.
func _follow_track(ramp_tail: Vector3, truck_speed: float) -> bool:
	var lap := track.lap_length()
	var here := track.lap_fraction(_car.global_position) * lap
	var behind := fposmod(track.lap_fraction(ramp_tail) * lap - here, lap)
	var truck_front := track.lap_fraction(truck.global_position) * lap + 3.0
	var ahead_of_truck := fposmod(here - truck_front, lap)
	var desired: float
	var lateral := 0.0
	if ahead_of_truck < lap * 0.25:
		# Ahead of the rig: pull over to whichever side we're already on and
		# ease off so the truck can come past.
		var my_lateral := (_car.global_position - track.point_at(here)).dot(track.transform_at(here).basis.x)
		lateral = 6.0 if my_lateral >= 0.0 else -6.0
		desired = maxf(truck_speed - 3.0, 4.0)
	elif behind > track_follow_distance and behind < lap * 0.75:
		desired = truck_speed + clampf(behind * 0.15, boarding_margin, max_closing_speed)
	else:
		return false
	state = "track-ahead" if lateral != 0.0 else "track"
	desired = minf(desired, track.corner_speed_limit(here, lateral))
	var target := track.point_at(here + 12.0, lateral)
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	pedals[0] = minf(pedals[0], DrivingUtil.heading_throttle_cap(_car, target))
	_car.set_driver_input(pedals[0], pedals[1], steer, false)
	return true


## Another car is on the deck within a few metres ahead of us.
func _car_ahead_on_deck(local: Vector3) -> bool:
	var space := _car.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		_car.global_position + Vector3.UP * 0.3,
		trailer.global_transform * Vector3(local.x, local.y + 0.3, local.z - 6.0))
	query.exclude = [_car.get_rid(), trailer.get_rid()]
	var hit := space.intersect_ray(query)
	return not hit.is_empty() and hit.collider is DHVehicle


## A rider is close enough to winning that this bot goes after them.
func _charging() -> bool:
	return aggression > 0.0 and threat > lerpf(0.85, 0.3, aggression)


## Commit to the ramp only on a fairly straight run, lined up with the
## trailer; once on the ramp, give up if we're hanging off its side.
## A charging bot accepts a sloppier line.
func _boarding_ok(local: Vector3, tr: Transform3D, charging := false) -> bool:
	var slack := 1.6 if charging else 1.0
	var heading_error := absf(rad_to_deg((-_car.global_transform.basis.z).signed_angle_to(-tr.basis.z, Vector3.UP)))
	var on_ramp := local.z < trailer.deck_length * 0.5 + trailer.ramp_length + 1.0
	if on_ramp:
		return absf(local.x) < 0.8 * slack and heading_error < 25.0 * slack
	var rig_angle := absf(rad_to_deg((-truck.global_transform.basis.z).signed_angle_to(-tr.basis.z, Vector3.UP)))
	return rig_angle < 8.0 * slack and heading_error < 12.0 * slack and absf(local.x) < 1.5 * slack


func _ride(local: Vector3) -> void:
	var front_spot := -trailer.deck_length * 0.5 + 3.2
	# Hold the deck centreline and the trailer's heading (aim a few metres
	# ahead on the centreline; only bites while creeping forward).
	var aim := trailer.global_transform * Vector3(0.0, 0.0, local.z - 5.0)
	var steer := DrivingUtil.steer_toward(_car, aim, 1.5)
	if local.z > front_spot and _car.get_ground_relative_speed() < 1.0:
		_car.set_driver_input(0.25, 0.0, steer, false)
	else:
		_car.set_driver_input(0.0, 1.0, steer, false)
