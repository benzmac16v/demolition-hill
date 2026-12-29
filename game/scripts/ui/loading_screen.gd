# SPDX-License-Identifier: GPL-3.0-or-later
# Covers the screen while a round is built and its shaders are compiled, and
# says what's going on and how far along it is.
class_name LoadingScreen
extends CanvasLayer

const BUILDING := "Building the track and the cars"
const COMPILING := "Compiling shaders for your graphics card"
const WHY := "This takes longer the first time, and after an update of the game or the graphics driver."
const FADE_SECONDS := 0.25

var closing := false
## There's a round under it that can be left.
var can_leave := false
var _what: Label
var _percent: Label
var _why: Label
var _bar: ProgressBar
var _page: ColorRect


func _init() -> void:
	name = "LoadingScreen"
	layer = 100  # over everything
	_page = ColorRect.new()
	_page.color = Color(FairTheme.NIGHT, 1.0)
	_page.theme = FairTheme.get_theme()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_page)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.add_child(middle)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 620.0
	column.add_theme_constant_override("separation", 14)
	middle.add_child(column)
	var title := _line(column, 44, FairTheme.MUSTARD)
	title.add_theme_font_override("font", FairTheme.SLAB)
	title.text = "Demo Hill"
	_what = _line(column, 26, FairTheme.CREAM)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 22.0
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.0
	var trough := FairTheme.box(FairTheme.FIELD, FairTheme.LINE, 2, 0)
	var fill := FairTheme.box(FairTheme.MUSTARD, FairTheme.LINE, 2, 0)
	_bar.add_theme_stylebox_override("background", trough)
	_bar.add_theme_stylebox_override("fill", fill)
	column.add_child(_bar)
	_percent = _line(column, 22, FairTheme.CREAM)
	_why = _line(column, 18, FairTheme.FADED)
	_why.text = WHY
	_why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	show_compiling(0.0)


static func _line(column: Control, size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	column.add_child(label)
	return label


## The round is being built, which stops the picture for a few seconds.
func show_building() -> void:
	_what.text = BUILDING + "..."
	_bar.value = 0.0
	_percent.text = " "
	_why.modulate.a = 0.0  # keeps its place, so nothing jumps


## `done` from 0 to 1.
func show_compiling(done: float) -> void:
	_what.text = COMPILING
	_why.modulate.a = 1.0
	_bar.value = done
	_percent.text = "%d%%" % floori(done * 100.0)


## Keys and buttons mustn't reach the menu underneath.
func _input(event: InputEvent) -> void:
	if not closing and not (can_leave and event.is_action("pause")):
		get_viewport().set_input_as_handled()


func progress() -> float:
	return _bar.value


## Fades out and goes. It can't be used again.
func close() -> void:
	if closing:
		return
	closing = true
	var fade := create_tween()
	fade.tween_property(_page, "modulate:a", 0.0, FADE_SECONDS)
	fade.tween_callback(queue_free)
