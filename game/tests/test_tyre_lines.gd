# SPDX-License-Identifier: GPL-3.0-or-later
# The lines tyres leave on the photorealistic track.
extends "res://tests/test_base.gd"

const CLAY := 1
const WOOD := 4
const AREA := Vector2(18.0, 401.0)


func _lines() -> TyreLines:
	return TyreLines.create(AREA.x, AREA.y)


func _pieces(lines: TyreLines) -> int:
	return lines._canvas.indices.size() / 6


func test_tyre_lines_size_for_any_track_stays_within_what_a_card_can_draw() -> void:
	for area: Vector2 in [AREA, Vector2(70.0, 90.0), Vector2(14.0, 1800.0), Vector2(8.0, 120.0)]:
		var size := TyreLines.size_for(area)
		assert_true(size.x <= TyreLines.LONGEST and size.y <= TyreLines.LONGEST, "%s is too long: %s" % [area, size])
		assert_true(size.x * size.y <= TyreLines.MOST, "%s takes too much memory: %s" % [area, size])
		assert_true(size.x % TyreLines.FAR_SHRINK == 0 and size.y % TyreLines.FAR_SHRINK == 0, "%s can't be shrunk evenly" % size)


func test_tyre_lines_rolling_wheel_leaves_pieces_that_join() -> void:
	var lines := _lines()
	for step in 4:
		lines.roll(1, Vector2(5.0 + step * step * 0.1, 10.0 + step), CLAY, Vector2.ZERO)
	assert_true(_pieces(lines) == 3, "%d pieces" % _pieces(lines))
	var points := lines._canvas.points
	assert_true(points[2].is_equal_approx(points[4]) and points[3].is_equal_approx(points[5]), "a gap in the bend")
	lines.free()


func test_tyre_lines_lifted_wheel_leaves_nothing_between() -> void:
	var lines := _lines()
	lines.roll(1, Vector2(5.0, 10.0), CLAY, Vector2.ZERO)
	lines.lift(1)
	lines.roll(1, Vector2(5.0, 12.0), CLAY, Vector2.ZERO)
	assert_true(_pieces(lines) == 0, "a line through the air")
	lines.free()


func test_tyre_lines_hard_surface_or_a_reset_takes_no_print() -> void:
	var lines := _lines()
	lines.roll(1, Vector2(5.0, 10.0), WOOD, Vector2.ZERO)
	lines.roll(1, Vector2(5.0, 11.0), WOOD, Vector2.ZERO)
	lines.roll(2, Vector2(5.0, 10.0), CLAY, Vector2.ZERO)
	lines.roll(2, Vector2(9.0, 60.0), CLAY, Vector2.ZERO)
	assert_true(_pieces(lines) == 0, "a print where none can be")
	lines.free()


func test_tyre_lines_over_the_start_line_shows_at_both_ends_of_the_map() -> void:
	var lines := _lines()
	lines.roll(1, Vector2(5.0, AREA.y - 0.4), CLAY, Vector2.ZERO)
	lines.roll(1, Vector2(5.0, 0.4), CLAY, Vector2.ZERO)
	assert_true(_pieces(lines) == 2, "%d pieces" % _pieces(lines))
	var longest := 0.0
	for i in range(0, lines._canvas.points.size(), 4):
		longest = maxf(longest, absf(lines._canvas.points[i].y - lines._canvas.points[i + 2].y))
	assert_true(longest < 2.0 * lines.size.y / AREA.y, "a line down the whole lap")
	lines.free()


func test_tyre_lines_sliding_digs_deeper_and_wider() -> void:
	var lines := _lines()
	for step in 2:
		lines.roll(1, Vector2(5.0, 10.0 + step), CLAY, Vector2.ZERO)
		lines.roll(2, Vector2(9.0, 10.0 + step), CLAY, Vector2(0.5, 0.6))
	var rolled := lines._canvas.colors[0]
	var slid := lines._canvas.colors[4]
	assert_true(slid.r > rolled.r and slid.g > rolled.g and slid.a > rolled.a, "%s against %s" % [slid, rolled])
	lines.free()


func test_tyre_lines_earlier_heats_cover_the_lap_and_stay_on_the_track() -> void:
	for arena in [false, true]:
		var lines := _lines()
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		lines.drive_in(Vector2(0.38, 0.32), arena, CLAY, rng)
		var reach := Rect2(Vector2.ZERO, Vector2(lines.size)).grow(40.0)
		var outside := 0
		for point in lines._canvas.points:
			outside += int(not reach.has_point(point))
		assert_true(_pieces(lines) > 1000, "hardly any: %d" % _pieces(lines))
		assert_true(outside == 0, "%d corners off the map" % outside)
		lines.free()
