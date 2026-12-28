# SPDX-License-Identifier: GPL-3.0-or-later
# What you carry, what just happened, and the mud on your windshield.
class_name ArcadeHud
extends CanvasLayer

const Kind := ArcadeItems.Kind
const Effect := ArcadeRace.Effect
const NEWS_SECONDS := 2.6
const PICTURE := 132
## It turns slowly, so it isn't drawn every frame.
const PICTURE_SECONDS := 0.05

var _race: ArcadeRace
var _round: Node
var _box: PanelContainer
var _model: MeshInstance3D
var _picture: SubViewport
var _name: Label
var _about: Label
var _goes: Label
var _news: Label
var _news_left := 0.0
var _mud: Control
var _shown := -1
var _picture_age := 0.0
var _was_opening := false
## Every item at once, for the first frames.
var _all: Node3D
var _all_frames := FirstLook.FRAMES


func setup(race: ArcadeRace, round_node: Node) -> void:
	_race = race
	_round = round_node
	_build()
	race.noted.connect(_on_noted)


func _build() -> void:
	_mud = MudSplat.new()
	_mud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mud.visible = false
	add_child(_mud)

	_box = PanelContainer.new()
	_box.theme = FairTheme.get_theme()
	_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_box.offset_right = -24.0
	_box.offset_top = 20.0
	add_child(_box)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 0)
	_box.add_child(column)

	var holder := SubViewportContainer.new()
	holder.custom_minimum_size = Vector2(PICTURE, PICTURE)
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_picture = SubViewport.new()
	_picture.size = Vector2i(PICTURE, PICTURE)
	_picture.own_world_3d = true
	_picture.transparent_bg = true
	_picture.msaa_3d = Viewport.MSAA_4X
	_picture.render_target_update_mode = SubViewport.UPDATE_DISABLED
	holder.add_child(_picture)
	column.add_child(holder)
	var camera := Camera3D.new()
	camera.fov = 34.0
	camera.position = Vector3(0.0, 0.25, 2.3)
	camera.rotation.x = -0.1
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.82, 0.9)
	env.ambient_light_energy = 0.8
	camera.environment = env
	_picture.add_child(camera)
	var lamp := DirectionalLight3D.new()
	lamp.rotation = Vector3(-0.8, 0.6, 0.0)
	lamp.light_energy = 1.6
	_picture.add_child(lamp)
	_model = MeshInstance3D.new()
	_picture.add_child(_model)
	_draw_all_once()

	_name = _label(column, 24, FairTheme.CREAM)
	_about = _label(column, 15, FairTheme.CREAM)
	_goes = _label(column, 18, FairTheme.MUSTARD)
	_box.custom_minimum_size.x = 250.0
	_box.visible = false

	_news = Label.new()
	_news.set_anchors_preset(Control.PRESET_CENTER)
	_news.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_news.offset_top = 120.0
	_news.offset_bottom = 160.0
	_news.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_news.add_theme_font_size_override("font_size", 34)
	_news.add_theme_color_override("font_outline_color", Color.BLACK)
	_news.add_theme_constant_override("outline_size", 9)
	add_child(_news)


## Every item in the picture once, before the start: drawing one there for the
## first time stops the game for most of a second (see FirstLook).
func _draw_all_once() -> void:
	_all = Node3D.new()
	for kind in range(1, ArcadeItems.NAMES.size()):
		var item := MeshInstance3D.new()
		item.mesh = ArcadeModels.of(kind)
		_all.add_child(item)
	_picture.add_child(_all)


static func _label(parent: Node, size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _process(delta: float) -> void:
	if _all != null:
		# Asked for here because hiding the box cancels it.
		_picture.render_target_update_mode = SubViewport.UPDATE_ONCE
		_all_frames -= 1
		if _all_frames < 0:
			_all.queue_free()
			_all = null
	var me: int = _round.player_id
	_news_left = maxf(_news_left - delta, 0.0)
	_news.visible = _news_left > 0.0 and not _round.is_finished()
	_news.modulate.a = clampf(_news_left / 0.5, 0.0, 1.0)
	var muddy := _race.seconds_left(me, Effect.MUDDY)
	_mud.visible = muddy > 0.0
	_mud.modulate.a = clampf(muddy / 1.6, 0.0, 1.0)
	_show_item(me, delta)


func _show_item(me: int, delta: float) -> void:
	var kind := _race.carried[me]
	_box.visible = kind != Kind.NONE and not _round.is_finished()
	if not _box.visible:
		_shown = -1
		return
	_picture_age += delta
	if _picture_age >= PICTURE_SECONDS:
		_picture_age = 0.0
		_picture.render_target_update_mode = SubViewport.UPDATE_ONCE
	var unopened := _race.opening[me] > 0.0
	# While the crate comes open its contents flash by.
	var show_kind := kind
	if unopened:
		show_kind = 1 + int(_race.opening[me] * 14.0) % (ArcadeItems.NAMES.size() - 1)
	if show_kind != _shown:
		_shown = show_kind
		_model.mesh = ArcadeModels.of(show_kind)
		if unopened:
			_round.arcade_show.play_flat("tick")
	if _was_opening and not unopened:
		_round.arcade_show.play_flat("got_it")
	_was_opening = unopened
	_model.rotate_y(delta * 1.5)
	_name.text = "" if unopened else ArcadeItems.NAMES[kind]
	_about.text = "" if unopened else ArcadeItems.ABOUT[kind]
	var left := _race.goes[me]
	_goes.text = "" if unopened else "%s to use%s" % [InputSetup.hint("use_item"), "  (%d left)" % left if left > 1 else ""]


func tell(text: String) -> void:
	_news.text = text
	_news_left = NEWS_SECONDS


func _on_noted(kind: int, id: int, by: int, with: int) -> void:
	var text := news(kind, id, by, with, _round.player_id, _round.car_name)
	if not text.is_empty():
		tell(text)


## What to tell player `me`, or nothing if it's none of their business.
static func news(kind: int, id: int, by: int, with: int, me: int, name_of: Callable) -> String:
	if id != me and by != me:
		return ""
	var what: String = ArcadeItems.NAMES[with].to_lower()
	match kind:
		ArcadeRace.Note.TOWED:
			return "Wrecked! The tow truck set you back on the track"
		ArcadeRace.Note.BLOCKED:
			return "Your armor stopped it!" if id == me else "%s was armored" % name_of.call(id)
	if id == me and by == me:
		return "Your own %s!" % what
	if with == Kind.HOOK:
		return "%s hooked you!" % name_of.call(by) if id == me else "You hooked %s!" % name_of.call(id)
	if with == Kind.MUD:
		return "%s threw mud at you!" % name_of.call(by) if id == me else "Mud in their eyes!"
	return "%s got you with %s %s!" % [name_of.call(by), "an" if what[0] in "aeiou" else "a", what] if id == me else "You got %s!" % name_of.call(id)


## Mud flung over the glass: blobs with runs down from them.
class MudSplat extends Control:
	func _draw() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		for i in 26:
			# Leaves a hole to look through, low in the middle.
			var at := Vector2(rng.randf(), rng.randf()) * size
			if (at / size).distance_to(Vector2(0.5, 0.62)) < 0.17:
				continue
			var big := rng.randf_range(0.04, 0.13) * size.y
			var color := Color(0.17, 0.1, 0.05, 0.94).lightened(rng.randf() * 0.08)
			var points := PackedVector2Array()
			var lobes := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
			for k in 48:
				var turn := TAU * k / 48.0
				var out := 0.9 + 0.13 * sin(turn * 2.0 + lobes[0]) + 0.1 * sin(turn * 3.0 + lobes[1]) + 0.06 * sin(turn * 7.0 + lobes[2])
				points.append(at + Vector2.from_angle(turn) * big * out)
			draw_colored_polygon(points, color)
			for k in 3:
				var x := at.x + rng.randf_range(-0.6, 0.6) * big
				var end := Vector2(x, at.y + big * rng.randf_range(1.1, 1.9))
				draw_line(Vector2(x, at.y), end, color, big * 0.14)
				draw_circle(end, big * 0.09, color)
				draw_circle(at + Vector2.from_angle(rng.randf() * TAU) * big * rng.randf_range(1.2, 1.9), big * 0.12, color)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
