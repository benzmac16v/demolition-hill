# SPDX-License-Identifier: GPL-3.0-or-later
# The rev counter in the corner of the HUD: revs on the dial, the gear in the
# middle and the speed underneath.
class_name Tachometer
extends Control

## The dial runs clockwise from lower left to lower right.
const FROM := deg_to_rad(140.0)
const SWEEP := deg_to_rad(260.0)
const FACE := Color(0.03, 0.03, 0.035, 0.72)
const INK := Color(0.95, 0.94, 0.9)
const RED := Color(0.95, 0.2, 0.13)
const NEEDLE := Color(1.0, 0.5, 0.12)
## rpm the needle may be off without drawing the dial again: a third of a degree.
const NEAR_ENOUGH := 8.0

## Where the red begins, and how far the dial goes.
var redline := 5000.0
var full_scale := 6000.0
## What the needle shows; it swings toward the engine's revs.
var rpm := 0.0
var gear := 1
var speed := 0
## Time to shift up: the gear turns red.
var shift_up := false


func _init() -> void:
	custom_minimum_size = Vector2(190, 190)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The dial of this car: some room past the redline, in whole thousands.
func set_redline(revs: float) -> void:
	if revs == redline:
		return
	redline = revs
	full_scale = maxf(ceilf((revs + 500.0) / 1000.0) * 1000.0, 5000.0)
	queue_redraw()


func show_engine(revs: float, in_gear: int, mph: int, shift: bool, delta: float) -> void:
	var aim := clampf(revs, 0.0, full_scale)
	if absf(aim - rpm) < NEAR_ENOUGH and gear == in_gear and speed == mph and shift_up == shift:
		return
	rpm = lerpf(rpm, aim, 1.0 - exp(-18.0 * delta))
	gear = in_gear
	speed = mph
	shift_up = shift
	queue_redraw()


static func gear_text(in_gear: int) -> String:
	return "R" if in_gear < 0 else ("N" if in_gear == 0 else str(in_gear))


## Where the needle points at so many revs, radians clockwise from the right.
func angle_at(revs: float) -> float:
	return FROM + SWEEP * clampf(revs / full_scale, 0.0, 1.0)


func _draw() -> void:
	var middle := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 3.0
	var font := get_theme_default_font()
	draw_circle(middle, radius, FACE, true, -1.0, true)
	draw_arc(middle, radius, FROM, FROM + SWEEP, 64, Color(INK, 0.35), 2.0, true)
	draw_arc(middle, radius - 4.0, angle_at(redline), FROM + SWEEP, 16, RED, 6.0, true)
	for i in int(full_scale / 500.0) + 1:
		var out := Vector2.from_angle(angle_at(i * 500.0))
		var whole := i % 2 == 0
		var tone := RED if i * 500.0 >= redline else INK
		draw_line(middle + out * (radius - (14.0 if whole else 9.0)), middle + out * (radius - 2.0), tone, 3.0 if whole else 1.5, true)
		if whole:
			_write(font, str(i / 2), middle + out * (radius - 27.0), 17, tone)
	var toward := Vector2.from_angle(angle_at(rpm))
	draw_line(middle + toward * (radius * 0.42), middle + toward * (radius - 8.0), NEEDLE, 4.0, true)
	_write(font, gear_text(gear), middle, 52, RED if shift_up else INK)
	_write(font, "%d mph" % speed, middle + Vector2(0.0, radius * 0.7), 24, INK)


## Text centred on a point.
func _write(font: Font, text: String, at: Vector2, font_size: int, color: Color) -> void:
	var room := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var down := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, at + Vector2(-room.x * 0.5, down), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
