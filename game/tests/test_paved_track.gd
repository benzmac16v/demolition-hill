# SPDX-License-Identifier: GPL-3.0-or-later
# The paved oval: surface, look, and the host's choice reaching the round.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL_SCRIPT := preload("res://scenes/hill/hill_round.gd")
const ASPHALT := 7


func test_round_config_paves_the_track() -> void:
	# Arrange
	Engine.get_main_loop().root.get_node("Game").round_config = {"paving": RaceTrack.Paving.PAVED}

	# Act
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = 0
	spawn(round_node)
	Engine.get_main_loop().root.get_node("Game").round_config = {}
	await physics_frames(60)

	# Assert: cars stand on asphalt, and there's no dirt piled on it.
	assert_true(round_node.player.get_wheel_surface(0) == ASPHALT, "on surface %d" % round_node.player.get_wheel_surface(0))
	assert_true(round_node.get_node_or_null("Track/Details/OuterBerm") == null, "dirt berm on a paved track")
	round_node.free()


func test_paving_from_the_network_is_checked() -> void:
	assert_true(HILL_SCRIPT.clean_choice(1, RaceTrack.PAVING_NAMES) == RaceTrack.Paving.PAVED, "valid choice lost")
	for bad in [null, "Paved", 1.0, -1, 99, {}]:
		assert_true(HILL_SCRIPT.clean_choice(bad, RaceTrack.PAVING_NAMES) == RaceTrack.Paving.DIRT, "accepted %s" % str(bad))


func test_turns_are_faster_on_asphalt() -> void:
	var track := RaceTrack.new()
	spawn(track)
	var clay := track.corner_speed_limit(150.0)
	track.paving = RaceTrack.Paving.PAVED

	assert_true(track.corner_speed_limit(150.0) > clay * 1.05, "no faster than clay")
