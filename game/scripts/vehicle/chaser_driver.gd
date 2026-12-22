# SPDX-License-Identifier: GPL-3.0-or-later
# Simple bot that tries to win: lines up behind the trailer's ramp, drives up,
# creeps toward the front of the deck (leaving room for a second car) and
# holds the brake. No avoidance or aggression yet: placeholder for real AI.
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
## Current decision, for debugging and tests.
var state := ""
var _stuck_for := 0.0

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

	if trailer.carries(_car):
		state = "ride"
		_ride(local)
		return

	var ramp_tail_z := trailer.deck_length * 0.5 + trailer.ramp_length
	if track != null and _follow_track(tr * Vector3(0.0, 0.0, ramp_tail_z), truck_speed):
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
	elif behind and gap < merge_distance and absf(local.x) < 3.0 and _boarding_ok(local, tr):
		# Merge onto the trailer's centreline a few metres ahead and drive up.
		state = "attack"
		target = tr * Vector3(0.0, 0.0, local.z - 6.0)
		desired = truck_speed + ramp_attack_margin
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
		desired = truck_speed + clampf(distance * 0.4, boarding_margin, max_closing_speed)
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	_car.set_driver_input(pedals[0], pedals[1], steer, false)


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
	var target := track.point_at(here + 12.0, lateral)
	var steer := DrivingUtil.steer_toward(_car, target, steer_gain)
	var pedals := DrivingUtil.speed_control(_car.get_forward_speed(), desired)
	_car.set_driver_input(pedals[0], pedals[1], steer, false)
	return true


## Commit to the ramp only on a fairly straight run, lined up with the
## trailer; once on the ramp, give up if we're hanging off its side.
func _boarding_ok(local: Vector3, tr: Transform3D) -> bool:
	var heading_error := absf(rad_to_deg((-_car.global_transform.basis.z).signed_angle_to(-tr.basis.z, Vector3.UP)))
	var on_ramp := local.z < trailer.deck_length * 0.5 + trailer.ramp_length + 1.0
	if on_ramp:
		return absf(local.x) < 0.8 and heading_error < 25.0
	var rig_straight := absf(rad_to_deg((-truck.global_transform.basis.z).signed_angle_to(-tr.basis.z, Vector3.UP))) < 8.0
	return rig_straight and heading_error < 12.0 and absf(local.x) < 1.5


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
