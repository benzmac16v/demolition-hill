# SPDX-License-Identifier: GPL-3.0-or-later
# A bot at the wheel of each of the two slow, tall off-roaders: it has to get
# round without putting them on their side.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const HILL := preload("res://scenes/hill/hill_round.gd")
const TICKS_PER_SECOND := 120
const SECONDS := 75


func test_bot_laps_the_dirt_oval_upright_in_each_offroader() -> void:
	for style: int in [CarBodyBuilder.Style.OFFROADER, CarBodyBuilder.Style.BACKWOODS]:
		# Arrange
		var cars := []
		for i in 2:
			cars.append({"kind": "human" if i == 0 else "bot", "peer": 1 - i, "name": "Car %d" % i, "paint": Color.DARK_GREEN, "style": style, "number": i + 1})
		var round_: Node = HILL_ROUND.instantiate()
		round_.round_seed = 5
		Game.round_config = {"contest": HILL.Contest.RACE, "layout": 0, "paving": RaceTrack.Paving.DIRT, "cars": cars}
		spawn(round_)
		Game.round_config = {}
		round_.countdown = 0.1
		var track: RaceTrack = round_.get_node("Track")
		var parked: Car = round_.cars[0]
		parked.process_mode = Node.PROCESS_MODE_DISABLED
		parked.remove_from_group(Traffic.GROUP)
		parked.global_position.y -= 50.0
		var car: Car = round_.cars[1]
		var lap := track.lap_length()
		var gone := 0.0
		var was := track.where(car).x
		var upright := 1.0

		# Act
		for tick in SECONDS * TICKS_PER_SECOND:
			await physics_frames(1)
			var now := track.where(car).x
			gone += fposmod(now - was + lap * 0.5, lap) - lap * 0.5
			was = now
			upright = minf(upright, car.global_basis.y.y)
			if gone >= lap * 2.0:
				break

		# Assert
		var name := CarBodyBuilder.style_name(style)
		assert_true(car.body_style == style, "%s's bot drives something else" % name)
		assert_true(gone >= lap * 2.0, "%s did %.1f laps in %d s" % [name, gone / lap, SECONDS])
		assert_true(upright > 0.85, "%s leaned %.0f degrees" % [name, rad_to_deg(acos(upright))])
		round_.free()
