# SPDX-License-Identifier: GPL-3.0-or-later
# Smoothed chase camera. Follows the car's interpolated transform (so it is
# smooth at any frame rate above the 120 Hz physics tick) and swings toward
# the direction of travel, so slides and spins read clearly.
# The right stick looks around: the way it's pushed is the way you look, and
# letting go looks ahead again.
# A screen wider than 16:9 gets a longer lens from further back, so that cars
# at its sides aren't drawn out to twice their length.
extends Camera3D

enum Mode { CHASE, HOOD }

## The widest screen that sees exactly what the angles below give.
const DESIGN_ASPECT := 16.0 / 9.0
## How much of a wider screen goes into seeing more to the sides: the tangent
## of half the horizontal view grows as (aspect / 16:9) to this power. At 1 the
## whole height is kept and 21:9 sees 118 degrees, at 0 the sides are no wider
## than 16:9 and the top and bottom are cut away.
const WIDE_GAIN := 0.4

@export var target: Node3D
@export var distance := 7.5
@export var height := 2.4
@export var look_ahead := 4.0
@export var follow_sharpness := 6.0
## Eases the start and end of looking round; Settings.look_speed is the most.
@export var look_sharpness := 5.0
## Vertical field of view at rest on a screen up to 16:9 (see wide_fov).
@export var base_fov := 70.0
@export var speed_fov_gain := 0.4  # extra degrees per m/s

## The same for a monster truck, which stands 3 m tall, from its floor up.
const TRUCK_DISTANCE := 11.5
const TRUCK_HEIGHT := 2.9
const TRUCK_EYE := Vector3(0.0, 0.95, -1.7)

## Stay inside this one's walls (the derby arena), going over the top of a car
## that's backed up against them instead of behind the fence.
var arena: RaceTrack
var mode := Mode.CHASE
var _heading := Vector3.FORWARD
var _look := 0.0  # radians round from ahead, left positive
var _jolt := 0.0  # from a crash, 0-1, dying away
var _felt: Node3D  # whose crashes those are
var _time := 0.0
var _fov_16_9 := 0.0  # the speed widening, eased, before wide_fov
var _narrow := 1.0  # this screen's narrowing()


func _ready() -> void:
	# The camera moves in _process with interpolated input, so it does its own smoothing.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	doppler_tracking = DOPPLER_TRACKING_PHYSICS_STEP
	_fov_16_9 = fov


## What the tangent of half the vertical field of view is multiplied by on a
## screen this wide (width over height): 1 up to 16:9, less beyond.
static func narrowing(aspect: float) -> float:
	return pow(maxf(aspect / DESIGN_ASPECT, 1.0), WIDE_GAIN - 1.0)


## The vertical field of view, in degrees, that on this screen stands in for
## `fov_16_9` on a 16:9 one.
static func wide_fov(fov_16_9: float, aspect: float) -> float:
	var much := narrowing(aspect)
	if much == 1.0:
		return fov_16_9
	return rad_to_deg(atan(tan(deg_to_rad(fov_16_9) * 0.5) * much)) * 2.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera"):
		mode = Mode.HOOD if mode == Mode.CHASE else Mode.CHASE


func _process(delta: float) -> void:
	CarLights.followed = target
	_follow_crashes(delta)
	if target == null:
		return
	var xf := target.get_global_transform_interpolated()
	var forward := -xf.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var velocity := Vector3.ZERO
	if target is RigidBody3D:
		velocity = (target as RigidBody3D).linear_velocity
	var flat_velocity := Vector3(velocity.x, 0.0, velocity.z)

	var turned := _turn_look(delta)
	var screen := get_viewport().get_visible_rect().size
	var aspect := screen.x / maxf(screen.y, 1.0)
	_narrow = narrowing(aspect)

	if mode == Mode.HOOD:
		# Ahead of every body style's windscreen (the cabs are open now), and
		# up over the roof to look back.
		var back := smoothstep(PI * 0.5, PI, absf(_look))
		var eye := (TRUCK_EYE if _on_truck() else Vector3(0.0, 0.72, -1.75)).lerp(Vector3(0.0, 1.9, 0.0), back)
		global_transform = xf.translated_local(eye).rotated_local(Vector3.UP, _look)
		_fov_16_9 = base_fov + 10.0
		fov = wide_fov(_fov_16_9, aspect)
		_shake()
		return

	# Blend heading toward travel direction when moving forward at speed.
	var desired := forward
	if flat_velocity.length() > 3.0 and flat_velocity.dot(forward) > 0.0:
		desired = forward.lerp(flat_velocity.normalized(), 0.5).normalized()
	var blend := 1.0 - exp(-follow_sharpness * delta)
	_heading = _heading.slerp(desired, blend).normalized() if _heading.dot(desired) > -0.99 else desired

	# Swing round the car, not through it.
	global_position = xf.origin + (global_position - xf.origin).rotated(Vector3.UP, turned)
	var view := _heading.rotated(Vector3.UP, _look)
	# Further back on a wide screen, by as much as the lens is longer, so the
	# car stays the same size. It trails that much further at speed, too.
	var big := _on_truck()
	var goal := xf.origin - view * ((TRUCK_DISTANCE if big else distance) / _narrow) + Vector3.UP * (TRUCK_HEIGHT if big else height)
	if arena != null:
		goal = _inside(goal)
	var move := 1.0 - exp(-follow_sharpness * _narrow * delta)
	global_position = global_position.lerp(goal, move) if global_position.distance_to(goal) < 30.0 else goal
	_aim(xf.origin, view)
	_fov_16_9 = lerpf(_fov_16_9, base_fov + flat_velocity.length() * speed_fov_gain, blend)
	fov = wide_fov(_fov_16_9, aspect)
	_shake()


func _on_truck() -> bool:
	return target is Car and CarCatalog.is_monster((target as Car).body_style)


func _follow_crashes(delta: float) -> void:
	const JOLT_SECONDS := 0.45
	_time += delta
	_jolt = maxf(_jolt - delta / JOLT_SECONDS, 0.0)
	if target == _felt:
		return
	if is_instance_valid(_felt) and _felt.has_signal("impacted") and _felt.is_connected("impacted", _on_impacted):
		_felt.disconnect("impacted", _on_impacted)
	_felt = target
	if target != null and target.has_signal("impacted"):
		target.connect("impacted", _on_impacted)


func _on_impacted(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	_jolt = maxf(_jolt, clampf(impulse / 16000.0, 0.0, 1.0))


## Looks past the car. On a wide screen the view is tipped less steeply, which
## leaves both the car and the horizon where they are on a 16:9 one.
func _aim(car: Vector3, view: Vector3) -> void:
	var from := car + (global_position - car) * Vector3(_narrow, 1.0, _narrow)
	var toward := car + view * look_ahead + Vector3.UP * 0.8 - from
	toward.y *= _narrow
	look_at(global_position + toward, Vector3.UP)


## Turns the view only, a degree or three, so the camera stays where it is.
func _shake() -> void:
	var much := _jolt * _jolt * Settings.camera_shake * deg_to_rad(5.0) * _narrow
	if much > 0.0:
		rotate_object_local(Vector3.RIGHT, much * sin(_time * 71.0))
		rotate_object_local(Vector3.BACK, much * sin(_time * 53.0 + 1.0))


## Eases toward where the stick points. Returns how far that turned.
func _turn_look(delta: float) -> float:
	var stick := Input.get_vector("look_left", "look_right", "look_ahead", "look_back")
	var wanted := 0.0 if stick.is_zero_approx() else atan2(-stick.x, -stick.y)
	var most := deg_to_rad(Settings.look_speed) * delta * (1.0 if stick.is_zero_approx() else minf(stick.length(), 1.0))
	var turn := clampf(angle_difference(_look, wanted) * (1.0 - exp(-look_sharpness * delta)), -most, most)
	_look = wrapf(_look + turn, -PI, PI)
	return turn


func _inside(goal: Vector3) -> Vector3:
	const WALL_ROOM := 0.8
	const CLIMB := 0.45  # up for every metre it can't go back
	var at := arena.track_coords(arena.to_local(goal))
	var over := at.y - (arena.track_width * 0.5 - WALL_ROOM)
	if over <= 0.0:
		return goal
	var inside := arena.to_global(arena.point_at(at.x, at.y - over))
	return Vector3(inside.x, goal.y + over * CLIMB, inside.z)
