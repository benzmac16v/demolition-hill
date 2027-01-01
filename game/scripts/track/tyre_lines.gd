# SPDX-License-Identifier: GPL-3.0-or-later
# The line each tyre leaves on the track of the photorealistic look: its tread
# pressed into clay or snow, crumbs along the edges, smears where it slid. It's
# a viewport that is never cleared, laid out like TrackWear's (x across the
# track, y along the lap) but fine enough for the lugs of a tyre. The ruts under
# them, which cars feel, are the physics' own (TrackRuts).
class_name TyreLines
extends SubViewport

## Metres a pixel covers, as long as the map stays within MOST.
const FINE := 0.018
const ALONG := 0.0245
const LONGEST := 16384
const MOST := 16777216  # pixels
const FAR_SHRINK := 4
const FAR_INTERVAL := 0.2  # s
## How far beside a tyre its crumbs lie, m.
const BESIDE := 0.2
## What a tyre does to each surface: how deep it prints, and how well that
## covers what was there. The numbers are DHVehicle's surfaces.
const PRINTS := {0: Vector2(0.45, 0.6), 1: Vector2(0.8, 0.8), 2: Vector2(0.95, 0.75), 8: Vector2(0.65, 0.65), 9: Vector2(1.0, 0.85)}
const TREAD_HALF := 0.11
## Cars that went round before this round began.
const EARLIER := 20
## They mostly kept to a few lanes, as shares of the groove's width.
const LANES := [-0.45, -0.38, -0.08, 0.12, 0.18, 0.62]

var metres := Vector2.ONE  # across and along the lap
var far: SubViewport
var _canvas: _Lines
var _last := {}  # wheel -> [place in m, way sideways, metres rolled]
var _far_wait := 0.0
var _far_stale := false


class _Lines:
	extends Node2D
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func _draw() -> void:
		if not indices.is_empty():
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, points, colors, uvs)
		points.clear()
		uvs.clear()
		colors.clear()
		indices.clear()


static func create(track_width: float, lap_length: float) -> TyreLines:
	var lines := TyreLines.new()
	lines.name = "TyreLines"
	lines.metres = Vector2(track_width, lap_length)
	lines.size = size_for(lines.metres)
	lines.far.size = lines.size / FAR_SHRINK
	return lines


## The map's size in pixels for a track of `area` metres.
static func size_for(area: Vector2) -> Vector2i:
	var wanted := Vector2(area.x / FINE, minf(area.y / ALONG, LONGEST))
	var shrink := minf(1.0, sqrt(MOST / (wanted.x * wanted.y)))
	return Vector2i((wanted * shrink / 16.0).floor() * 16.0)


## More wheels are still to come (see TrackWear): keep what there is for now.
var wait := false


func _init() -> void:
	disable_3d = true
	transparent_bg = true  # starts out black: nobody has been here
	render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	render_target_update_mode = SubViewport.UPDATE_ONCE
	_canvas = _Lines.new()
	_canvas.material = ShaderMaterial.new()
	_canvas.material.shader = preload("res://shaders/tyre_line.gdshader")
	add_child(_canvas)
	far = SubViewport.new()
	far.name = "Far"
	far.disable_3d = true
	far.transparent_bg = true
	far.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(far)


func _ready() -> void:
	var sheet := ColorRect.new()
	sheet.size = Vector2(far.size)
	sheet.material = ShaderMaterial.new()
	sheet.material.shader = preload("res://shaders/tyre_lines_far.gdshader")
	sheet.material.set_shader_parameter("lines", get_texture())
	far.add_child(sheet)


func apply(material: ShaderMaterial) -> void:
	material.set_shader_parameter("tyre_lines", get_texture())
	material.set_shader_parameter("tyre_lines_far", far.get_texture())


func _process(delta: float) -> void:
	if not wait and not _canvas.indices.is_empty():
		_canvas.queue_redraw()
		render_target_update_mode = SubViewport.UPDATE_ONCE
		_far_stale = true
	_far_wait -= delta
	if _far_stale and _far_wait <= 0.0:
		_far_wait = FAR_INTERVAL
		_far_stale = false
		far.render_target_update_mode = SubViewport.UPDATE_ONCE


## A wheel is at `place` (m across from the left edge, m along the lap) on
## `surface`, with this much slip (ratio and angle).
func roll(wheel: int, place: Vector2, surface: int, slip: Vector2) -> void:
	if not PRINTS.has(surface):
		lift(wheel)
		return
	var slide := clampf(absf(slip.x) * 0.6 + absf(slip.y) * 1.5, 0.0, 1.0)
	var skid := minf(absf(slip.y), PI * 0.5)
	var print_of: Vector2 = PRINTS[surface]
	# A sliding tyre digs, and leaves a line as wide as it is long.
	leave(wheel, place, minf(print_of.x * (1.0 + 0.5 * slide), 1.0), slide, print_of.y, TREAD_HALF * cos(skid) + 0.13 * sin(skid))


## The wheel has left the ground, or the track.
func lift(wheel: int) -> void:
	_last.erase(wheel)


func leave(wheel: int, place: Vector2, deep: float, slide: float, covers: float, half_width: float) -> void:
	var last: Array = _last.get(wheel, [])
	if last.is_empty():
		_last[wheel] = [place, Vector2.ZERO, 0.0]
		return
	var from: Vector2 = last[0]
	# Over the start line the lap begins again.
	if absf(place.y - from.y) > metres.y * 0.5:
		from.y += metres.y * signf(place.y - from.y)
	var way := place - from
	var moved := way.length()
	if moved < 0.05:
		return
	if moved > 6.0:
		_last[wheel] = [place, Vector2.ZERO, 0.0]  # put down somewhere else
		return
	var side := Vector2(-way.y, way.x) / moved
	# The next piece starts where this one ends, so that bends have no gaps.
	var first: Vector2 = last[1] if last[1].dot(side) > 0.3 else side
	var rolled: float = last[2]
	var look := Color(deep, slide, covers, half_width * 2.0)
	_piece(from, place, first, side, rolled, moved, half_width + BESIDE, look)
	if from.y < 0.0 or from.y > metres.y:
		var lap := Vector2(0.0, metres.y * (1.0 if from.y < 0.0 else -1.0))
		_piece(from + lap, place + lap, first, side, rolled, moved, half_width + BESIDE, look)
	_last[wheel] = [place, side, fposmod(rolled + moved, 690.0)]


func _piece(from: Vector2, to: Vector2, first: Vector2, side: Vector2, rolled: float, moved: float, reach: float, look: Color) -> void:
	var scale_by := Vector2(size) / metres
	var start := _canvas.points.size()
	_canvas.points.append_array([(from - first * reach) * scale_by, (from + first * reach) * scale_by, (to - side * reach) * scale_by, (to + side * reach) * scale_by])
	_canvas.uvs.append_array([Vector2(-reach, rolled), Vector2(reach, rolled), Vector2(-reach, rolled + moved), Vector2(reach, rolled + moved)])
	_canvas.colors.append_array([look, look, look, look])
	for corner in [0, 1, 2, 1, 3, 2]:
		_canvas.indices.append(start + corner)


## The heats before this one: cars that followed the groove round, or in an
## arena went anywhere. `groove` is its middle and width as shares of the track.
func drive_in(groove: Vector2, arena: bool, surface: int, rng: RandomNumberGenerator) -> void:
	var wander := FastNoiseLite.new()
	wander.seed = rng.randi()
	wander.frequency = 1.0
	for car in EARLIER * (2 if arena else 1):
		var half_track := rng.randf_range(0.70, 0.78)
		var wheels := [-10 - 2 * car, -11 - 2 * car]
		var own := rng.randf() * 1000.0
		var place := Vector2(metres.x * rng.randf_range(0.1, 0.9), metres.y * rng.randf_range(0.1, 0.9))
		var heading := rng.randf() * TAU
		var middle: float = metres.x * (groove.x + groove.y * (LANES[car % LANES.size()] + rng.randfn(0.0, 0.05)))
		var along := 0.0
		for step in int((rng.randf_range(40.0, 110.0) if arena else metres.y + 1.5) / 1.5):
			var ahead := Vector2(0.0, 1.0)
			if arena:
				heading += wander.get_noise_2d(step * 0.05, own) * 0.35
				ahead = Vector2.from_angle(heading)
				place += ahead * 1.5
			else:
				along = minf(step * 1.5, metres.y - 0.01)
				# Ends where it began, a lap later.
				var turn := Vector2.from_angle(along / metres.y * TAU) * metres.y / 400.0
				place = Vector2(middle + wander.get_noise_3d(turn.x, turn.y, own * 0.02) * metres.x * 0.16, along)
			var slide := smoothstep(0.1, 0.5, wander.get_noise_2d(step * 0.02, own + 500.0))
			for side in 2:
				var at := place + Vector2(-ahead.y, ahead.x) * half_track * (side * 2 - 1)
				if at.x < 0.3 or at.x > metres.x - 0.3 or at.y < 0.0 or at.y > metres.y:
					lift(wheels[side])
				else:
					roll(wheels[side], at, surface, Vector2(slide * 0.6, slide * 0.2))
		lift(wheels[0])
		lift(wheels[1])
