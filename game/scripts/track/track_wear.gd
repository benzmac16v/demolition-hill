# SPDX-License-Identifier: GPL-3.0-or-later
# Tyre marks that build up on the clay through a round. Each wheel on the
# track draws an additive line into a never-cleared SubViewport laid out in
# track space (x across the track, y along the lap), so the whole history
# costs one small texture and a handful of draw calls a frame.
#   R: rubbered-in, compacted line (every pass, more when sliding)
#   G: freshly scuffed dirt (slides and wheelspin)
class_name TrackWear
extends SubViewport

const SIZE := Vector2i(256, 4096)
const GROUP := "dh_cars"
const FIRST_HARD_SURFACE := 4  # below this tyres mark the ground
const SURFACE_ASPHALT := 7
const SNOWS := [8, 9]
const WHEELS := 4
## A tyre is ~0.22 m wide; the map is ~0.07 m a pixel across.
const TYRE_PIXELS := 3.0

var track: RaceTrack
var enabled := true
## The fine lines of the photorealistic look, or null.
var lines: TyreLines
var _canvas: _WearCanvas
var _last := {}  # wheel key -> Vector2 map position


class _WearCanvas:
	extends Node2D
	var segments: Array = []  # [from, to, Color]

	func _draw() -> void:
		for s in segments:
			draw_line(s[0], s[1], s[2], TrackWear.TYRE_PIXELS)
		segments.clear()


func _init() -> void:
	size = SIZE
	disable_3d = true
	transparent_bg = true  # clears to black: no wear yet
	render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	render_target_update_mode = SubViewport.UPDATE_ONCE
	_canvas = _WearCanvas.new()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_canvas.material = additive
	add_child(_canvas)


func texture() -> Texture2D:
	return get_texture()


## Map position (pixels) of a world point, or Vector2(-1, -1) off the track.
## `car` is whose wheel it is, to tell which way it's going over a crossing.
func map_position(world_pos: Vector3, car: Node3D = null) -> Vector2:
	var coords := track.where(car, world_pos) if car != null else track.track_coords(track.to_local(world_pos))
	var across := (coords.y + track.track_width * 0.5) / track.track_width
	if across < 0.0 or across > 1.0:
		return Vector2(-1.0, -1.0)
	return Vector2(across * SIZE.x, fposmod(coords.x, track.lap_length()) / track.lap_length() * SIZE.y)


## Adds a mark between two map positions (exposed for tests).
func add_mark(from: Vector2, to: Vector2, rubber: float, scuff: float) -> void:
	_canvas.segments.append([from, to, Color(rubber, scuff, 0.0)])


const SAMPLE_INTERVAL := 1.0 / 30.0
## The cars take turns, a share of them each this much of the interval: the
## wheels of sixteen in one frame would be felt.
const TURNS := 4
var _sample_timer := 0.0
var _turn := 0


func _process(delta: float) -> void:
	if not enabled or track == null or Engine.is_editor_hint():
		return
	# Marks are segments between samples, so 30 Hz looks the same as every
	# frame at a fraction of the cost.
	_sample_timer -= delta
	var cars := get_tree().get_nodes_in_group(GROUP)
	while _sample_timer <= 0.0:
		_sample_timer += SAMPLE_INTERVAL / TURNS
		for i in range(_turn, cars.size(), TURNS):
			var vehicle := cars[i] as DHVehicle
			if vehicle == null:
				continue
			for wheel in WHEELS:
				_mark_wheel(vehicle, wheel)
		_turn = (_turn + 1) % TURNS
		if _turn == 0:
			_sample_timer = maxf(_sample_timer, 0.0)
			break
	if lines != null:
		lines.wait = _turn != 0
	if _turn == 0 and not _canvas.segments.is_empty():
		_canvas.queue_redraw()
		render_target_update_mode = SubViewport.UPDATE_ONCE


func _mark_wheel(vehicle: DHVehicle, wheel: int) -> void:
	var key := vehicle.get_instance_id() * 8 + wheel
	var touching := vehicle.is_wheel_in_contact(wheel)
	var here := map_position(vehicle.get_wheel_contact_point(wheel), vehicle) if touching else Vector2(-1.0, -1.0)
	if lines != null:
		_leave_line(vehicle, wheel, key, here)
	var surface := vehicle.get_wheel_surface(wheel)
	if not touching or (surface >= FIRST_HARD_SURFACE and surface != SURFACE_ASPHALT and not surface in SNOWS):
		_last.erase(key)
		return
	if here.x < 0.0:
		_last.erase(key)
		return
	if not _last.has(key) or absf(here.y - _last[key].y) > SIZE.y * 0.5:
		_last[key] = here  # first contact, or wrapped across the start line
		return
	var previous: Vector2 = _last[key]
	if previous.distance_squared_to(here) < 1.0:
		return  # wait until the wheel has moved a pixel
	_last[key] = here
	var slip := vehicle.get_wheel_slip(wheel)
	var sliding := clampf(absf(slip.x) * 0.6 + absf(slip.y) * 1.5, 0.0, 1.0)
	if surface == SURFACE_ASPHALT:
		# Rolling tyres leave next to nothing on tarmac; sliding ones, black lines.
		sliding = smoothstep(0.22, 0.8, sliding)
		add_mark(previous, here, 0.003 + sliding * 0.05, sliding * 0.45)
		return
	add_mark(previous, here, 0.012 + sliding * 0.08, sliding * 0.25)


func _leave_line(vehicle: DHVehicle, wheel: int, key: int, here: Vector2) -> void:
	if here.x < 0.0:
		lines.lift(key)
		return
	lines.roll(key, here / Vector2(SIZE) * lines.metres, vehicle.get_wheel_surface(wheel), vehicle.get_wheel_slip(wheel))
