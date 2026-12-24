# SPDX-License-Identifier: GPL-3.0-or-later
# Tracks from mods: read, turned down with a reason, built, raced and sent.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const EXAMPLES := "res://assets/mods/example/tracks"
const BOX := {"name": "Box", "corners": [[70, -60, 26], [-70, -60, 26], [-70, 60, 26], [70, 60, 26]]}


func _examples() -> Array:
	var numbers := []
	for file in ResourceLoader.list_directory(EXAMPLES):
		var problems := PackedStringArray()
		numbers.append(TrackCatalog.admit("example/" + file.get_basename(), FileAccess.get_file_as_string(EXAMPLES.path_join(file)), problems))
		assert_true(problems.is_empty(), "%s: %s" % [file, problems])
	assert_true(numbers.size() == 3, "%d example tracks" % numbers.size())
	return numbers.filter(func(n): return n >= 0)


func _track(layout: int, paving := RaceTrack.Paving.DIRT) -> RaceTrack:
	var track := RaceTrack.new()
	track.name = "Track"
	track.layout = layout as RaceTrack.Layout
	track.paving = paving
	spawn(track)
	return track


func _box(changes: Dictionary) -> Dictionary:
	var track := BOX.duplicate(true)
	track.merge(changes, true)
	return track


func _refused(changes: Dictionary) -> String:
	var problems := PackedStringArray()
	var made := TrackCatalog.read(_box(changes), problems)
	assert_true(made.is_empty() == not problems.is_empty(), "refused without a reason, or built with one: %s" % problems)
	return "; ".join(problems)


func test_example_tracks_are_whole_and_clear() -> void:
	for layout: int in _examples():
		var title := TrackCatalog.name_of(layout)
		var track := _track(layout)
		assert_true(track.point_at(track.lap_length() - 0.01).distance_to(track.point_at(0.0)) < 0.05, "%s doesn't close" % title)
		await physics_frames(2)
		var space := track.get_world_3d().direct_space_state
		var worst := 0.0
		for step in int(track.lap_length() / 2.0):
			for lateral in [-6.0, 0.0, 6.0]:
				var at := track.point_at(step * 2.0, lateral)
				var ahead := track.point_at(step * 2.0 + 2.0, lateral)
				if at.distance_to(ahead) > 0.1:
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, ahead + Vector3.UP * 0.6))
					assert_true(hit.is_empty(), "%s: %s across the track at %d m" % [title, hit.get("collider"), step * 2])
				var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.9, at + Vector3.DOWN))
				worst = maxf(worst, absf(ground.position.y - at.y) if ground else INF)
		assert_true(worst < 0.06, "%s: surface %.2f m off" % [title, worst])
		cleanup()


func test_the_star_crosses_itself_five_times() -> void:
	for layout: int in _examples():
		var crossings: PackedFloat64Array = TrackCatalog.recipe(layout).crossings
		var wanted := 5 if TrackCatalog.name_of(layout) == "Lone Star" else 0
		assert_true(crossings.size() == wanted, "%s: %d crossings" % [TrackCatalog.name_of(layout), crossings.size()])


func test_scenery_keeps_off_example_tracks() -> void:
	for layout: int in _examples():
		var title := TrackCatalog.name_of(layout)
		var root := Node3D.new()
		var track := RaceTrack.new()
		track.name = "Track"
		track.layout = layout as RaceTrack.Layout
		root.add_child(track)
		var dressing := FairDressing.new()
		root.add_child(dressing)
		spawn(root)
		var towers := 0
		for node in dressing.get_children():
			if node.name.begins_with("Tower") or node.name.contains("Booth"):
				towers += int(node.name.begins_with("Tower"))
				var off := absf(track.track_coords(node.position).y) - track.track_width * 0.5
				assert_true(off > 3.0, "%s: %s stands %.1f m from the track" % [title, node.name, off])
		assert_true(towers >= 8, "%s: %d towers" % [title, towers])
		var stand := track.stand()
		for t in [-0.5, 0.0, 0.5]:
			for back in [0.0, 9.0]:
				var corner: Vector3 = stand.front + stand.back.cross(Vector3.UP) * t * stand.length + stand.back * back
				assert_true(absf(track.track_coords(corner).y) - track.track_width * 0.5 > 1.5, "%s: the stand is on the track" % title)
		cleanup()


func test_the_rig_and_the_bots_get_round_example_tracks() -> void:
	var game: Node = Engine.get_main_loop().root.get_node("Game")
	for layout: int in _examples():
		for contest in [0, 1]:
			var config := {"contest": contest, "layout": layout, "seed": 5}
			config.cars = game._cars_for({1: {"name": "You", "paint": Color.RED}}, 7)
			game.round_config = TrackCatalog.pack(config)
			var round_node: Node = HILL_ROUND.instantiate()
			spawn(round_node)
			game.round_config = {}
			var title := "%s, contest %d" % [TrackCatalog.name_of(layout), contest]
			assert_true(round_node.get_node("Track").layout == layout, "%s: raced elsewhere" % title)
			var lap: float = round_node.get_node("Track").lap_length()
			if contest == 0:
				var before: float = round_node.truck_lap_total()
				await physics_frames(120 * 25)
				var metres: float = (round_node.truck_lap_total() - before) * lap
				var recoveries: int = round_node.rig.truck.get_node("TruckDriver").recoveries
				assert_true(metres > 110.0 and recoveries == 0, "%s: the truck did %.0f m in 25 s, %d recoveries" % [title, metres, recoveries])
			else:
				var from: Array = round_node.cars.map(func(c): return c.global_position)
				await physics_frames(120 * 12)
				var moved := range(1, from.size()).filter(func(i): return round_node.cars[i].global_position.distance_to(from[i]) > 40.0).size()
				assert_true(moved >= 5, "%s: only %d of 7 bots got away" % [title, moved])
			cleanup()


func test_the_truck_tows_round_the_tightest_corners_allowed() -> void:
	var track := {"name": "Tight", "width": 16, "corners": [[70, -40, 16], [-70, -40, 16], [-70, 40, 16], [70, 40, 16]]}
	var problems := PackedStringArray()
	var layout := TrackCatalog.admit("test/tight", JSON.stringify(track), problems)
	assert_true(layout >= 0, "refused: %s" % problems)
	var game: Node = Engine.get_main_loop().root.get_node("Game")
	game.round_config = TrackCatalog.pack({"layout": layout, "seed": 5})
	var round_node: Node = HILL_ROUND.instantiate()
	round_node.bot_count = 0
	spawn(round_node)
	game.round_config = {}
	var before: float = round_node.truck_lap_total()
	await physics_frames(120 * 40)
	var laps: float = round_node.truck_lap_total() - before
	assert_true(laps > 0.45 and round_node.rig.truck.get_node("TruckDriver").recoveries == 0, "%.2f laps in 40 s, %d recoveries" % [laps, round_node.rig.truck.get_node("TruckDriver").recoveries])


func test_tracks_that_cant_be_built_say_why() -> void:
	assert_true(_refused({}) == "", "a plain one was refused: %s" % _refused({}))
	for bad: Array in [
			[{"name": ""}, "name"], [{"width": 5}, "width"], [{"banking": 80}, "banking"], [{"lanes": 3}, "lanes"],
			[{"corners": [[0, 0, 20]]}, "corners"], [{"corners": "round"}, "corners"], [{"corners": [[NAN, 0, 20], [1, 2, 20], [5, 5, 20]]}, "corners"],
			[{"corners": [[70, -60, 5], [-70, -60, 26], [-70, 60, 26], [70, 60, 26]]}, "radius"],
			[{"corners": [[900, -60, 26], [-70, -60, 26], [-70, 60, 26], [70, 60, 26]]}, "from the middle"],
			[{"corners": [[70, -60, 90], [-70, -60, 90], [-70, 60, 26], [70, 60, 26]]}, "too close together"],
			[{"corners": [[60, -20, 19], [-60, -20, 19], [-60, 0, 0.1], [60, 0, 19]]}, "radius"],
			[{"banking": 0, "corners": [[100, -60, 20], [-100, -60, 20], [-100, 60, 20], [0, 60, 20], [0, -45, 16], [40, -45, 16], [40, 60, 16], [100, 60, 20]]}, "runs into itself"],
			[{"start": 9}, "start"], [{"stand": {"after": 1, "length": 400}}, "length"], [{"groove": [2, 2]}, "groove"],
			[{"props": [{"is": "ufo", "at": [0, 0]}]}, "prop 1"], [{"props": [{"is": "tree", "at": [0, -60]}]}, "stands on the track"],
			[{"props": 4}, "props"]]:
		var said := _refused(bad[0])
		assert_true(said.contains(bad[1]), "%s: said \"%s\"" % [bad[0], said])


func test_random_tracks_build_or_are_refused() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var built := 0
	for i in 150:
		var corners := []
		var count := rng.randi_range(3, 9)
		for k in count:
			var turn := TAU * k / count + rng.randf_range(-0.3, 0.3)
			var out := rng.randf_range(50.0, 210.0)
			corners.append([cos(turn) * out, sin(turn) * out, rng.randf_range(16.0, 50.0)])
		if rng.randf() < 0.3:
			corners.shuffle()
		var made := TrackCatalog.read({"name": "R", "width": rng.randf_range(12.0, 24.0), "corners": corners, "banking": rng.randf_range(0.0, 25.0)}, PackedStringArray())
		built += int(not made.is_empty())
	assert_true(built > 20, "only %d of 150 built" % built)


func test_a_track_goes_anywhere_and_comes_back_the_same() -> void:
	var layout := TrackCatalog.admit("test/box", JSON.stringify(BOX))
	var packed := TrackCatalog.pack({"layout": layout, "paving": 1})
	assert_true(packed.layout == 0 and packed.track.id == "test/box", "packed as %s" % packed)
	assert_true(TrackCatalog.unpack_layout(packed) == layout, "it came back as another track")
	assert_true(TrackCatalog.pack({"layout": 2}) == {"layout": 2}, "one of ours was packed up")
	for junk in [{"layout": layout}, {"layout": 3}, {"layout": "x"}, {"track": 5}, {"track": {"id": "a", "recipe": "{"}}, {"track": {"id": 4, "recipe": 4}}, {}]:
		assert_true(TrackCatalog.unpack_layout(junk) == 0, "%s was taken for a track" % junk)


func test_a_career_keeps_an_event_on_a_mods_track() -> void:
	var layout := TrackCatalog.admit("test/box", JSON.stringify(BOX))
	var career := Career.new("")
	career.events[0].layout = layout
	var saved = JSON.parse_string(JSON.stringify(career.to_dict()))
	var again := Career.new("")
	assert_true(again.from_dict(saved) and again.events[0].layout == layout, "the event moved to track %s" % again.events[0].layout)
	again.money = 100000
	assert_true(again.buy(0), "couldn't buy")
	assert_true(TrackCatalog.unpack_layout(again.round_config(again.events[0])) == layout, "and the round's elsewhere")
