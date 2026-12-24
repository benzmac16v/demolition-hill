# SPDX-License-Identifier: GPL-3.0-or-later
# The look of every menu: a county-fair show poster. Slab capitals for
# headings, condensed letters for the rest, cream and mustard on night brown.
class_name FairTheme
extends RefCounted

const SLAB := preload("res://assets/fonts/AlfaSlabOne-Regular.ttf")
const TEXT := preload("res://assets/fonts/BarlowCondensed-Medium.ttf")
const BOLD := preload("res://assets/fonts/BarlowCondensed-Bold.ttf")

const NIGHT := Color(0.05, 0.042, 0.036, 0.86)
const FIELD := Color(0.13, 0.11, 0.095, 0.95)
const LINE := Color(0.42, 0.34, 0.25)
const CREAM := Color(0.97, 0.92, 0.8)
const FADED := Color(0.76, 0.69, 0.58)
const MUSTARD := Color(0.98, 0.72, 0.18)
const RED := Color(0.78, 0.16, 0.1)
const RED_LIT := Color(0.9, 0.24, 0.14)
const GREEN := Color(0.5, 0.78, 0.32)

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = TEXT
	t.default_font_size = 25
	t.set_color("font_color", "Label", CREAM)
	for type in ["Button", "OptionButton", "CheckBox", "ColorPickerButton"]:
		t.set_font("font", type, BOLD)
		t.set_color("font_color", type, CREAM)
		t.set_color("font_focus_color", type, CREAM)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, MUSTARD)
		t.set_color("font_hover_pressed_color", type, MUSTARD)
		t.set_color("font_disabled_color", type, Color(FADED, 0.45))
	for type in ["Button", "OptionButton", "ColorPickerButton"]:
		t.set_stylebox("normal", type, box(FIELD, LINE, 1))
		t.set_stylebox("hover", type, box(FIELD.lightened(0.08), MUSTARD, 1))
		t.set_stylebox("pressed", type, box(FIELD.darkened(0.3), MUSTARD, 1))
		t.set_stylebox("disabled", type, box(Color(FIELD, 0.5), Color(LINE, 0.4), 1))
	for type in ["Button", "OptionButton", "ColorPickerButton", "CheckBox", "LineEdit", "ItemList", "HSlider"]:
		t.set_stylebox("focus", type, _ring())
	for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		t.set_stylebox(state, "CheckBox", box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4))
	t.set_icon("checked", "CheckBox", _tick(true, 1.0))
	t.set_icon("unchecked", "CheckBox", _tick(false, 1.0))
	t.set_icon("checked_disabled", "CheckBox", _tick(true, 0.35))
	t.set_icon("unchecked_disabled", "CheckBox", _tick(false, 0.35))
	t.set_stylebox("normal", "LineEdit", box(FIELD, LINE, 1))
	t.set_color("font_color", "LineEdit", CREAM)
	t.set_color("font_placeholder_color", "LineEdit", Color(FADED, 0.6))
	t.set_color("caret_color", "LineEdit", MUSTARD)
	t.set_stylebox("panel", "PanelContainer", box(NIGHT, Color(LINE, 0.6), 1, 22))
	t.set_stylebox("panel", "ItemList", box(FIELD, LINE, 1))
	t.set_color("font_color", "ItemList", CREAM)
	t.set_stylebox("panel", "PopupMenu", box(FIELD.lightened(0.02), MUSTARD, 1))
	t.set_font_size("font_size", "PopupMenu", 25)
	t.set_color("font_color", "PopupMenu", CREAM)
	t.set_stylebox("hover", "PopupMenu", box(RED, RED, 0, 4))
	t.set_stylebox("panel", "TooltipPanel", box(FIELD, MUSTARD, 1))
	t.set_stylebox("background", "ProgressBar", _bar(Color(0.27, 0.23, 0.19)))
	t.set_stylebox("fill", "ProgressBar", _bar(MUSTARD))
	t.set_stylebox("slider", "HSlider", _bar(Color(0.27, 0.23, 0.19), 3.0))
	t.set_stylebox("grabber_area", "HSlider", _bar(MUSTARD, 3.0))
	t.set_stylebox("grabber_area_highlight", "HSlider", _bar(MUSTARD.lightened(0.2), 3.0))
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)

	# The button that gets things going.
	t.set_type_variation("Go", "Button")
	t.set_font("font", "Go", SLAB)
	t.set_font_size("font_size", "Go", 28)
	t.set_stylebox("normal", "Go", box(RED, RED_LIT, 2, 14))
	t.set_stylebox("hover", "Go", box(RED_LIT, MUSTARD, 2, 14))
	t.set_stylebox("pressed", "Go", box(RED.darkened(0.3), MUSTARD, 2, 14))
	t.set_stylebox("disabled", "Go", box(Color(RED, 0.3), Color(RED, 0.3), 2, 14))
	# The big words down the side of the first page.
	t.set_type_variation("Nav", "Button")
	t.set_font("font", "Nav", SLAB)
	t.set_font_size("font_size", "Nav", 36)
	t.set_stylebox("normal", "Nav", _nav(Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	# Moving the mouse onto one selects it; only the selected one lights up.
	t.set_stylebox("hover", "Nav", _nav(Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	t.set_stylebox("pressed", "Nav", _nav(RED, MUSTARD))
	t.set_stylebox("focus", "Nav", _nav(Color(RED, 0.75), MUSTARD))
	t.set_type_variation("Heading", "Label")
	t.set_font("font", "Heading", SLAB)
	t.set_font_size("font_size", "Heading", 32)
	t.set_color("font_color", "Heading", MUSTARD)
	t.set_type_variation("Small", "Label")
	t.set_font_size("font_size", "Small", 21)
	t.set_color("font_color", "Small", FADED)
	t.set_type_variation("Strong", "Label")
	t.set_font("font", "Strong", BOLD)
	return t


static func box(fill: Color, edge: Color, width: int, margin := 9) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = edge
	b.set_border_width_all(width)
	b.set_corner_radius_all(4)
	b.content_margin_left = margin + 3
	b.content_margin_right = margin + 3
	b.content_margin_top = maxf(margin - 4, 2)
	b.content_margin_bottom = maxf(margin - 4, 2)
	return b


static func _ring() -> StyleBoxFlat:
	var b := box(Color.TRANSPARENT, MUSTARD, 3)
	b.draw_center = false
	b.set_expand_margin_all(2)
	return b


## A check box, drawn: a framed square, filled when it's on.
static func _tick(on: bool, strength: float) -> ImageTexture:
	const SIDE := 26
	var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	image.fill(Color(FADED, strength))
	image.fill_rect(Rect2i(2, 2, SIDE - 4, SIDE - 4), Color(FIELD, 1.0))
	if on:
		image.fill_rect(Rect2i(6, 6, SIDE - 12, SIDE - 12), Color(MUSTARD, strength))
	return ImageTexture.create_from_image(image)


static func _bar(fill: Color, half_height := 0.0) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.set_corner_radius_all(3)
	b.content_margin_top = half_height
	b.content_margin_bottom = half_height
	return b


static func _nav(fill: Color, edge: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = edge
	b.border_width_left = 8
	b.content_margin_left = 26
	b.content_margin_right = 26
	b.content_margin_top = 3
	b.content_margin_bottom = 3
	return b
