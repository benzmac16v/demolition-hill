# SPDX-License-Identifier: GPL-3.0-or-later
# How heads that follow nothing look about (Glance, and the shaders' copy of
# it): a look and a while there, no faster than heads are seen to turn, and
# each in their own time.
extends "res://tests/test_base.gd"

## Radians a second: heads are measured at some 160 degrees a second on a full turn.
const HEAD_FASTEST := deg_to_rad(160.0)


func test_glance_any_turn_no_faster_than_a_head_turns() -> void:
	# Arrange: as the crowd's shader asks, a sixtieth of a second at a time.
	var fastest := 0.0

	# Act
	for person in 60:
		var who := person * 0.0161 + 0.003
		var before := Glance.at(0.0, who, 0.0, 0.55)
		for tick in range(1, 60 * 90):
			var now := Glance.at(tick / 60.0, who, 0.0, 0.55)
			fastest = maxf(fastest, absf(now - before) * 60.0)
			before = now

	# Assert
	assert_true(fastest < HEAD_FASTEST, "a head turns %.0f degrees a second" % rad_to_deg(fastest))
	assert_true(fastest > deg_to_rad(20.0), "nobody looks about: %.0f degrees a second at most" % rad_to_deg(fastest))


func test_glance_between_turns_the_head_is_held_still() -> void:
	# Arrange
	var still := 0
	var ticks := 0

	# Act
	for person in 40:
		var who := person * 0.0161 + 0.003
		for tick in 60 * 60:
			ticks += 1
			still += int(Glance.at(tick / 60.0, who, 0.0, 0.55) == Glance.at((tick + 1) / 60.0, who, 0.0, 0.55))

	# Assert: looking, mostly, and not swinging to and fro.
	assert_true(still > ticks * 0.7 and still < ticks * 0.95, "heads are still %.0f%% of the time" % (still * 100.0 / ticks))


func test_glance_a_crowd_does_not_turn_its_heads_together() -> void:
	# Arrange
	var most_at_once := 0

	# Act: how many of a hundred are on the turn in the same sixtieth.
	for tick in 60 * 30:
		var turning := 0
		for person in 100:
			var who := person * 0.0097 + 0.001
			turning += int(Glance.at(tick / 60.0, who, 0.0, 0.55) != Glance.at((tick + 1) / 60.0, who, 0.0, 0.55))
		most_at_once = maxi(most_at_once, turning)

	# Assert
	assert_true(most_at_once < 40, "%d of 100 turn their heads at once" % most_at_once)
