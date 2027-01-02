# SPDX-License-Identifier: GPL-3.0-or-later
# The map a track is drawn on. A cursor, moved by the stick or the mouse,
# picks up corners and scenery, puts them down and adds new ones.
class_name TrackMap
extends Control

## The draft is different now. `done` is false while something is being moved.
signal edited(done: bool)
signal said(text: String)

const TOOLS := ["corner", "start", "tyres", "hay", "booth", "tree", "car"]
const TOOL_NAMES := ["Corner", "Start line", "Tyre stack", "Hay bale", "Booth", "Tree", "Parked car"]
const ZOOM := [1.0, 14.0]  # pixels per metre
const CURSOR_SPEED := 620.0
const PAN_SPEED := 700.0
## How near the cursor has to be to something to take hold of it, pixels.
const GRASP := 30.0
const EDGE := 70.0

const GRASS := Color(0.13, 0.17, 0.09)
const LINES := Color(1.0, 1.0, 1.0, 0.045)
const WALL := Color(0.72, 0.7, 0.66)
const CLAY := Color(0.42, 0.25, 0.15)
const PROP_COLORS := {"tyres": Color(0.12, 0.12, 0.13), "hay": Color(0.85, 0.7, 0.3), "booth": Color(0.75, 0.25, 0.2), "tree": Color(0.2, 0.45, 0.18), "car": Color(0.35, 0.45, 0.6)}
const PROP_SIZES := {"tyres": Vector2(1.4, 1.4), "hay": Vector2(1.2, 2.2), "booth": Vector2(4.0, 3.0), "tree": Vector2(5.0, 5.0), "car": Vector2(2.0, 5.0)}

var draft: TrackDraft
## As from TrackDraft.check().
var checked := {}
var tool := 0
var cursor := Vector2.ZERO  # on the map, metres
var zoom := 3.4
var middle := Vector2.ZERO
## Whether the gamepad and keys work the map rather than the page beside it.
var active := true:
	set(v):
		active = v
		queue_redraw()

## ["corner" or "prop", which], or [].
var held := []
var _hover := []
var _added := false  # what's held is new, and goes again if it's cancelled
var _dragging := false
var _panning := false
var _repeat := 0.0
var _shape := {}


func _ready() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP


func show_draft(new_draft: TrackDraft) -> void:
	draft = new_draft
	held = []
	_hover = []
	refresh()
	fit()


func refresh() -> void:
	_shape = draft.outline()
	_look()
	queue_redraw()


## Shows the whole track.
func fit() -> void:
	var box := Rect2(draft.corner(0), Vector2.ZERO)
	for point in _shape.line:
		box = box.expand(point)
	middle = box.get_center()
	cursor = middle
	box = box.grow(float(draft.track.width) * 0.5 + 14.0)
	if size.x > 0.0 and size.y > 0.0:
		zoom = clampf(minf(size.x / box.size.x, size.y / box.size.y), ZOOM[0], ZOOM[1])
	queue_redraw()


func to_screen(at: Vector2) -> Vector2:
	return (at - middle) * zoom + size * 0.5


func to_map(at: Vector2) -> Vector2:
	return (at - size * 0.5) / zoom + middle


# --- Doing things ---------------------------------------------------------------------

## What's under the cursor.
func _look() -> void:
	_hover = held
	if not held.is_empty():
		return
	var here := to_screen(cursor)
	var least := GRASP
	for i in draft.track.corners.size():
		var off := here.distance_to(to_screen(draft.corner(i)))
		if off < least:
			least = off
			_hover = ["corner", i]
	for i in draft.track.props.size():
		var off := here.distance_to(to_screen(draft.prop(i)))
		if off < least - 4.0:
			least = off
			_hover = ["prop", i]


func move_cursor(to: Vector2) -> void:
	cursor = to.clampf(-290.0, 290.0)
	if held.is_empty():
		_look()
	else:
		if held[0] == "corner":
			draft.move_corner(held[1], cursor)
		else:
			draft.move_prop(held[1], cursor)
		_shape = draft.outline()
		edited.emit(false)
	queue_redraw()


## Picks up, puts down, or adds what the tool makes.
func press() -> void:
	if not held.is_empty():
		drop()
	elif not _hover.is_empty():
		draft.remember()
		held = _hover
		_added = false
	elif TOOLS[tool] == "start":
		draft.remember()
		draft.set_start(cursor)
		_changed()
		said.emit("The start is on the straight after corner %d" % draft.track.start)
	else:
		draft.remember()
		var i := draft.add_corner(cursor) if TOOLS[tool] == "corner" else draft.add_prop(TOOLS[tool], cursor)
		if i < 0:
			draft.take_back()
			said.emit("That's as many as a track can have")
			return
		_added = true
		held = ["corner" if TOOLS[tool] == "corner" else "prop", i]
		_changed(false)
	queue_redraw()


func drop() -> void:
	held = []
	_changed()


## True if there was something to let go of.
func cancel() -> bool:
	if held.is_empty():
		return false
	held = []
	draft.take_back()
	_changed()
	return true


func remove() -> void:
	if _hover.is_empty():
		return
	var what := _hover
	if held.is_empty():
		draft.remember()
	held = []
	_hover = []
	if what[0] == "prop":
		draft.track.props.remove_at(what[1])
	elif not draft.remove_corner(what[1]):
		draft.take_back()
		said.emit("A track needs at least three corners")
	_changed()


## Rounder or tighter for a corner; for scenery, which way it faces.
func adjust(by: int) -> void:
	if _hover.is_empty():
		return
	if held.is_empty():
		draft.remember("adjust %s %d" % _hover)
	if _hover[0] == "corner":
		draft.change_radius(_hover[1], by)
	else:
		draft.turn_prop(_hover[1], by * 15.0)
	_changed(held.is_empty())


func undo() -> void:
	if not cancel() and draft.undo():
		_changed()


func redo() -> void:
	if held.is_empty() and draft.redo():
		_changed()


func turn_tool(by: int) -> void:
	if held.is_empty():
		tool = posmod(tool + by, TOOLS.size())
		edited.emit(true)
		queue_redraw()


func zoom_by(factor: float, around: Vector2) -> void:
	var before := to_map(around)
	zoom = clampf(zoom * factor, ZOOM[0], ZOOM[1])
	middle += before - to_map(around)
	_look()
	queue_redraw()


func _changed(done := true) -> void:
	refresh()
	edited.emit(done)


# --- Mouse, keys and gamepad ------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if draft == null:
		return
	if event is InputEventMouseMotion:
		if _panning:
			middle -= event.relative / zoom
			queue_redraw()
		move_cursor(to_map(event.position))
	elif event is InputEventMouseButton:
		active = true
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					move_cursor(to_map(event.position))
					press()
					_dragging = not held.is_empty()
				elif _dragging:
					_dragging = false
					if not held.is_empty():
						drop()
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					remove()
			MOUSE_BUTTON_MIDDLE:
				_panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_by(1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12, event.position)
	accept_event()


func _input(event: InputEvent) -> void:
	if not active or draft == null or not event.is_pressed():
		return
	var used := true
	if event is InputEventJoypadButton:
		match event.button_index:
			JOY_BUTTON_A:
				press()
			JOY_BUTTON_Y:
				remove()
			JOY_BUTTON_LEFT_SHOULDER:
				turn_tool(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				turn_tool(1)
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
				adjust(-1 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1)
				_repeat = 0.35
			JOY_BUTTON_DPAD_DOWN:
				undo()
			JOY_BUTTON_DPAD_UP:
				redo()
			JOY_BUTTON_RIGHT_STICK:
				fit()
			_:
				used = false
	elif event is InputEventKey:
		match event.keycode:
			KEY_Z when event.is_command_or_control_pressed():
				if event.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y when event.is_command_or_control_pressed():
				redo()
			KEY_Q, KEY_MINUS:
				adjust(-1)
			KEY_E, KEY_EQUAL:
				adjust(1)
			KEY_DELETE, KEY_BACKSPACE:
				remove()
			KEY_SPACE when not event.echo:
				press()
			KEY_TAB:
				turn_tool(-1 if event.shift_pressed else 1)
			KEY_F:
				fit()
			_:
				used = false
	else:
		used = false
	if used:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active or draft == null or not is_visible_in_tree():
		return
	var move := Vector2.ZERO
	var pan := Vector2.ZERO
	var closer := 0.0
	var turn := 0
	for pad in Input.get_connected_joypads():
		move += _stick(pad, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
		pan += _stick(pad, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		closer += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
		turn += int(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_RIGHT)) - int(Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_LEFT))
	if not Input.is_key_pressed(KEY_META if OS.get_name() == "macOS" else KEY_CTRL):
		move += Vector2(int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)), int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))) * 0.6
		pan += Vector2(int(Input.is_key_pressed(KEY_RIGHT)) - int(Input.is_key_pressed(KEY_LEFT)), int(Input.is_key_pressed(KEY_DOWN)) - int(Input.is_key_pressed(KEY_UP)))
	if turn != 0:
		_repeat -= delta
		if _repeat <= 0.0:
			_repeat = 0.06
			adjust(turn)
	if absf(closer) > 0.1:
		zoom_by(exp(closer * delta * 1.6), to_screen(cursor))
	if pan != Vector2.ZERO:
		middle = (middle + pan * PAN_SPEED * delta / zoom).clampf(-290.0, 290.0)
		move_cursor(cursor + pan * PAN_SPEED * delta / zoom)
	if move != Vector2.ZERO:
		# Slower over something, to stop on it.
		var speed := CURSOR_SPEED * (0.55 if not _hover.is_empty() and held.is_empty() else 1.0)
		move_cursor(cursor + move * speed * delta / zoom)
		var here := to_screen(cursor)
		var inside := here.clamp(Vector2.ONE * EDGE, size - Vector2.ONE * EDGE)
		middle = (middle + (here - inside) / zoom).clampf(-290.0, 290.0)


## Gentle near the middle, for small moves.
static func _stick(pad: int, x: JoyAxis, y: JoyAxis) -> Vector2:
	var at := Vector2(Input.get_joy_axis(pad, x), Input.get_joy_axis(pad, y))
	var push := clampf((at.length() - 0.18) / 0.8, 0.0, 1.0)
	return at.normalized() * push * push


# --- Drawing ------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), GRASS)
	if draft == null:
		return
	var from := to_map(Vector2.ZERO)
	var to := to_map(size)
	for i in range(ceili(from.x / 20.0), floori(to.x / 20.0) + 1):
		var x := to_screen(Vector2(i * 20.0, 0.0)).x
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), LINES, 1.0)
	for i in range(ceili(from.y / 20.0), floori(to.y / 20.0) + 1):
		var y := to_screen(Vector2(0.0, i * 20.0)).y
		draw_line(Vector2(0.0, y), Vector2(size.x, y), LINES, 1.0)
	# As far out as corners go.
	var reach := Vector2.ONE * TrackCatalog.REACH
	draw_rect(Rect2(to_screen(-reach), reach * 2.0 * zoom), Color(FairTheme.MUSTARD, 0.25), false, 2.0)

	var recipe: Dictionary = checked.get("recipe", {})
	if not recipe.is_empty():
		_draw_stand(recipe.stand)
	_draw_track()
	for i in draft.track.props.size():
		_draw_prop(i)
	for i in draft.track.corners.size():
		_draw_corner(i)
	for spot: Vector2 in checked.get("spots", []):
		draw_arc(to_screen(spot), 14.0 * zoom, 0.0, TAU, 48, FairTheme.RED_LIT, 4.0, true)
	if active:
		_draw_cursor()


func _draw_track() -> void:
	var line := PackedVector2Array()
	for point: Vector2 in _shape.line:
		line.append(to_screen(point))
	line.append(line[0])
	line.append(line[1])
	var width: float = draft.track.width
	var fine: bool = checked.get("problems", PackedStringArray()).is_empty()
	draw_polyline(line, WALL if fine else FairTheme.RED, (width + TrackCatalog.WALL * 2.0) * zoom + 2.0, true)
	draw_polyline(line, CLAY, width * zoom, true)
	# The start line, and which way round.
	var after := draft.start_after()
	var begin: Vector2 = _shape.exits[after]
	var end: Vector2 = _shape.entries[(after + 1) % draft.track.corners.size()]
	var ahead := (end - begin).normalized()
	var start := begin + ahead * minf(RaceTrack.RUN_UP, begin.distance_to(end) * 0.5)
	var across := ahead.orthogonal()
	for i in 8:
		for k in 2:
			var a := start + across * width * (i / 8.0 - 0.5) + ahead * k * width / 8.0
			var b := a + (across + ahead) * width / 8.0
			draw_colored_polygon(_quad(a, b, across), Color.WHITE if (i + k) % 2 == 0 else Color(0.08, 0.08, 0.08))
	for along in [6.0, 10.0]:
		var tip: Vector2 = start + ahead * (along + 4.0)
		draw_polyline([to_screen(tip - ahead * 3.0 + across * 3.0), to_screen(tip), to_screen(tip - ahead * 3.0 - across * 3.0)], FairTheme.MUSTARD, 4.0, true)


func _quad(a: Vector2, b: Vector2, across: Vector2) -> PackedVector2Array:
	var side := across * (b - a).dot(across)
	return PackedVector2Array([to_screen(a), to_screen(a + side), to_screen(b), to_screen(b - side)])


func _draw_stand(stand: Dictionary) -> void:
	var front := Vector2(stand.front.x, stand.front.z)
	var back := Vector2(stand.back.x, stand.back.z)
	var along: Vector2 = back.orthogonal() * stand.length * 0.5
	for step in 5:
		var near: Vector2 = front + back * TrackCatalog.STAND_DEPTH * step / 5.0
		var far: Vector2 = near + back * TrackCatalog.STAND_DEPTH * 0.16
		draw_colored_polygon([to_screen(near - along), to_screen(near + along), to_screen(far + along), to_screen(far - along)], Color(0.55, 0.52, 0.5))


func _draw_prop(i: int) -> void:
	var prop: Dictionary = draft.track.props[i]
	var here := to_screen(draft.prop(i))
	var half: Vector2 = PROP_SIZES[prop.is] * 0.5 * maxf(zoom, 2.5)
	var color: Color = PROP_COLORS[prop.is]
	var turn = prop.get("turn", 0.0)
	if prop.is in ["tree", "tyres"]:
		draw_circle(here, half.x, color, true, -1.0, true)
		draw_circle(here, half.x * 0.45, color.lightened(0.25), true, -1.0, true)
	else:
		draw_set_transform(here, -deg_to_rad(turn if typeof(turn) in [TYPE_INT, TYPE_FLOAT] else 0.0))
		draw_rect(Rect2(-half, half * 2.0), color)
		draw_rect(Rect2(-half.x, -half.y, half.x * 2.0, half.y * 0.35), color.lightened(0.35))
		draw_set_transform(Vector2.ZERO)
	if checked.get("props", []).has(i):
		draw_arc(here, half.length() + 5.0, 0.0, TAU, 32, FairTheme.RED_LIT, 3.0, true)
	if _hover == ["prop", i]:
		draw_arc(here, half.length() + 8.0, 0.0, TAU, 32, FairTheme.MUSTARD, 3.0, true)


func _draw_corner(i: int) -> void:
	var here := to_screen(draft.corner(i))
	var lit: bool = _hover == ["corner", i]
	var wrong: bool = checked.get("corners", []).has(i)
	draw_dashed_line(to_screen(_shape.entries[i]), here, Color(FairTheme.CREAM, 0.35), 1.5, 6.0)
	draw_dashed_line(here, to_screen(_shape.exits[i]), Color(FairTheme.CREAM, 0.35), 1.5, 6.0)
	draw_circle(here, 17.0, FairTheme.RED_LIT if wrong else (FairTheme.MUSTARD if lit else FairTheme.CREAM), true, -1.0, true)
	draw_circle(here, 14.0, FairTheme.NIGHT if not lit else Color(0.2, 0.14, 0.05), true, -1.0, true)
	_say(here + Vector2(0.0, 7.0), str(i + 1), 20, FairTheme.CREAM)
	if lit:
		_say(here + Vector2(0.0, -26.0), "%d m" % roundi(draft.fitted()[i][2]), 24, FairTheme.MUSTARD)


func _draw_cursor() -> void:
	var here := to_screen(cursor)
	for way in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(here + way * 6.0, here + way * 18.0, Color.BLACK, 5.0)
		draw_line(here + way * 6.0, here + way * 18.0, Color.WHITE, 2.0)
	if held.is_empty() and _hover.is_empty():
		_say(here + Vector2(0.0, 42.0), "+ " + TOOL_NAMES[tool], 22, FairTheme.CREAM)


func _say(at: Vector2, text: String, points: int, color: Color) -> void:
	var wide := FairTheme.BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string_outline(FairTheme.BOLD, at - Vector2(wide * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, 6, Color(0, 0, 0, 0.8))
	draw_string(FairTheme.BOLD, at - Vector2(wide * 0.5, 0.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)
