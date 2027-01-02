# SPDX-License-Identifier: GPL-3.0-or-later
# Writes game/assets/shader_kinds.json: every kind of thing the game draws,
# found by building rounds of all sorts (see ShaderKinds). They're compiled at
# the first launch. Run it after adding or changing materials or meshes (one
# that's missing is compiled when a round loads instead):
#   godot --headless --path game --script ../scripts/build-shader-kinds.gd
# With `-- --photoreal=all` after that it writes what the photoreal trial draws
# besides, to shader_kinds_photoreal.json; run that one second.
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	# Loaded here because they need the autoloads, which this script comes before.
	var prep: GDScript = load("res://scripts/render/shader_prep.gd")
	var shader_kinds: GDScript = load("res://scripts/render/shader_kinds.gd")
	var game := root.get_node("Game")
	var kinds := {}
	# What only the Ultra preset draws goes with the photoreal kinds.
	var photoreal: GDScript = load("res://scripts/render/photoreal.gd")
	var trial: bool = photoreal.on("ground")
	# contest, layout, paving, daytime, weather, lite paint, ultra
	var builder: GDScript = load("res://scripts/vehicle/car_body_builder.gd")
	for picks: Array in [[0, 0, 0, 0, 0], [1, 2, 1, 2, 1], [2, 0, 0, 1, 2], [0, 1, 2, 3, 0], [3, 0, 0, 0, 1], [3, 0, 2, 0, 0], [4, 0, 0, 0, 0],
			[0, 0, 0, 0, 0, true], [1, 2, 1, 2, 1, true], [3, 0, 2, 1, 2, true], [0, 0, 0, 0, 0, false, true], [1, 2, 1, 2, 1, false, true], [4, 0, 0, 0, 0, false, true]]:
		photoreal.ultra_by_default = picks.size() > 6
		if photoreal.ultra_by_default and not trial:
			continue
		builder.lite_paint = picks.size() == 6  # as on a Deck
		var cars := []
		for i in 14:
			cars.append({"kind": "human" if i == 0 else "bot", "peer": 1 if i == 0 else 0, "name": "Car %d" % i, "paint": Color.RED, "style": i, "number": i + 1})
		if picks[0] == 4:  # monster trucks, and junk for the rest
			for i in 3:
				cars[i].style = load("res://scripts/vehicle/monster_truck.gd").ours()[i]
			for i in range(4, 14):
				cars[i].kind = "junk"
		game.round_config = {"mode": 0, "seed": 1, "contest": picks[0], "layout": picks[1], "paving": picks[2], "daytime": picks[3], "weather": picks[4], "cars": cars}
		var round_node: Node = load("res://scenes/hill/hill_round.tscn").instantiate()
		root.add_child(round_node)
		var extras: Array[Node3D] = []
		# Arms are only made once somebody's on the horn.
		for car in round_node.cars:
			var driver: Node = car.get_node("WindowGesture").driver()
			if driver != null:
				driver.gesture_out_of_window(Vector3.LEFT, 1.0)
		if round_node.arcade_show != null:
			extras = round_node.arcade_show.samples()
			extras.append(round_node.arcade_show._flames(0))
		for thing in prep.samples_of(round_node, extras):
			for kind in shader_kinds.kinds_of(thing):
				kinds[JSON.stringify(kind, "", true)] = kind
		round_node.free()
		await process_frame
	photoreal.ultra_by_default = false
	if trial:
		# Only tracks people make themselves have trees inside the fairground.
		var trees: GDScript = load("res://scripts/render/photo_trees.gd")
		for shadows in [true, false]:
			var bed: GeometryInstance3D = trees.bed("Props", [trees.pick(Transform3D.IDENTITY, 0, RandomNumberGenerator.new())], false, shadows)
			for kind in shader_kinds.kinds_of(bed):
				kinds[JSON.stringify(kind, "", true)] = kind
			bed.free()
		for kind: Dictionary in shader_kinds.all(false):
			kinds.erase(JSON.stringify(kind, "", true))
	var lines := kinds.keys()
	lines.sort()
	var file := FileAccess.open(shader_kinds.PHOTOREAL_PATH if trial else shader_kinds.PATH, FileAccess.WRITE)
	file.store_string("[\n" + ",\n".join(lines) + "\n]\n")
	print("%d kinds" % lines.size())
	quit()
