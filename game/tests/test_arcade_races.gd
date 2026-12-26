# SPDX-License-Identifier: GPL-3.0-or-later
# Whole arcade races between bots, on every track made for them.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const Kind := ArcadeItems.Kind


## The other half are in test_arcade_races_2.gd, so both can run at once.
var tracks := [0, 1]


func _start(bots: int, track: int) -> Node:
	seed(1)
	Game.round_config = TrackCatalog.pack({"contest": 3, "layout": TrackCatalog.arcade_choices()[track], "seed": 5})
	var round_node := HILL_ROUND.instantiate()
	round_node.bot_count = bots
	round_node.countdown = 0.05
	spawn(round_node)
	Game.round_config = {}
	await physics_frames(10)
	return round_node


func test_bots_race_with_the_items() -> void:
	for track in tracks:
		var round_node: Node = await _start(9, track)
		var arcade: ArcadeRace = round_node.arcade
		var used := {}
		var hits := [0]
		var had := {}
		arcade.carrying_changed.connect(func(id):
			if arcade.carried[id] == Kind.NONE and had.get(id, 0) != 0:
				used[had[id]] = used.get(had[id], 0) + 1
			had[id] = arcade.carried[id])
		arcade.noted.connect(func(kind, _id, _by, _with): hits[0] += 1 if kind == ArcadeRace.Note.GOT_HIT else 0)

		await physics_frames(50 * 120)

		var title: String = TrackCatalog.ARCADE[track]
		var uses := 0
		for kind in used:
			uses += used[kind]
		var best := 0.0
		var worst := INF
		for i in range(1, round_node.cars.size()):
			var far: float = round_node._car_laps[i].get_total() * round_node._track.lap_length()
			best = maxf(best, far)
			worst = minf(worst, far)
		print("    ARCADE %s: %d used, %d hits, best %.0f m, worst %.0f m, %s" % [title, uses, hits[0], best, worst, used])
		assert_true(uses >= 10 and used.size() >= 4, "%s: only %d items used" % [title, uses])
		assert_true(hits[0] >= 4, "%s: only %d hits" % [title, hits[0]])
		assert_true(best > 600.0 and worst > 250.0, "%s: the field got %.0f to %.0f m" % [title, worst, best])
		cleanup()
