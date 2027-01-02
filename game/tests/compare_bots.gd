# SPDX-License-Identifier: GPL-3.0-or-later
# Puts the bots' personalities side by side: whole rounds over many seeds,
# printed as the table in docs/BOTS.md. Takes minutes; not a test suite:
# godot --headless --fixed-fps 120 --path game --script res://tests/compare_bots.gd
#     [-- --event=race|hill|derby --field=bully --seeds=1,2,3 --seconds=75 --cars=7]
# --field takes one kind for everybody, several ("survivor,bully") to fill the
# grid in turn, "mixed" for one of each, or "none" for bots without one. The
# default goes through them all. Grid places move round from seed to seed. A
# derby has no laps, and the hill no places.
extends SceneTree

const EVENTS := {"hill": 0, "race": 1, "derby": 2}
const SECONDS := {"hill": 120.0, "race": 75.0, "derby": 300.0}
const ARENA := 3  # the derby's layout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var asked := {"event": "race", "field": "", "seeds": "1,2,3", "seconds": "", "cars": "7"}
	for arg in OS.get_cmdline_user_args():
		asked[arg.trim_prefix("--").get_slice("=", 0)] = arg.get_slice("=", 1)
	if not EVENTS.has(asked.event):
		print("No such event: %s" % asked.event)
		quit(1)
		return
	# Loaded here: it needs the autoloads, which aren't there when this compiles.
	var kinds: Array = load("res://scripts/vehicle/bot_personality.gd").NAMES
	var fields := ["none"] + kinds + ["mixed"] if asked.field.is_empty() else [asked.field]
	var seconds: float = float(asked.seconds) if not asked.seconds.is_empty() else SECONDS[asked.event]
	print("| Field | Driver | Lap s | km/h | Made /min | Received /min | Spins /min | Sideways s/min | Rescues | Lasted s | Place |")
	print("|---|---|---|---|---|---|---|---|---|---|---|")
	for field: String in fields:
		await _measure(asked.event, field, kinds, asked.seeds.split(","), seconds, int(asked.cars))
	quit()


func _measure(event: String, field: String, kinds: Array, seeds: PackedStringArray, seconds: float, cars: int) -> void:
	var grid: Array = range(kinds.size()) if field == "mixed" else Array(field.split(",")).map(func(name): return _kind(kinds, name))
	var by := {}
	var front := []
	front.resize(cars)
	front.fill(0.0)
	for seed_text in seeds:
		var drivers := range(cars).map(func(seat): return grid[(seat + int(seed_text)) % grid.size()])
		var log = load("res://tests/field_log.gd").new()
		log.start(self, EVENTS[event], drivers, int(seed_text), {"layout": ARENA if event == "derby" else 0})
		await log.run(self, seconds)
		for i in cars:
			if not by.has(drivers[i]):
				by[drivers[i]] = {"cars": 0, "minutes": 0.0, "laps": [], "metres": 0.0, "made": 0, "received": 0, "spins": 0, "sideways": 0.0, "stuck": 0, "lasted": 0.0, "place": 0}
			var sum: Dictionary = by[drivers[i]]
			sum.cars += 1
			sum.minutes += log.seconds / 60.0
			if is_finite(log.best_lap[i]):
				sum.laps.append(log.best_lap[i])
			for key in ["metres", "made", "received", "spins", "sideways", "stuck", "lasted"]:
				sum[key] += log.get(key)[i]
			sum.place += log.round_node.order().find(i + 1) + 1
		var far := Array(log.metres)
		far.sort()
		far.reverse()
		for place in cars:
			front[place] += far[place] / seeds.size()
		log.stop()
	for kind in by:
		var sum: Dictionary = by[kind]
		var lap: float = sum.laps.reduce(func(a, b): return a + b, 0.0) / maxi(sum.laps.size(), 1)
		print("| %s | %s | %.2f | %.1f | %.2f | %.2f | %.2f | %.2f | %.2f | %.0f | %.1f |" % [field, "-" if kind < 0 else kinds[kind], lap,
			sum.metres / sum.minutes * 0.06, sum.made / sum.minutes, sum.received / sum.minutes, sum.spins / sum.minutes,
			sum.sideways / sum.minutes, float(sum.stuck) / sum.cars, sum.lasted / sum.cars, float(sum.place) / sum.cars])
	if event == "race":
		print("<!-- %s: metres by place %s -->" % [field, front.map(func(metres): return roundi(metres))])


static func _kind(kinds: Array, name: String) -> int:
	return kinds.map(func(kind): return kind.to_lower()).find(name.strip_edges().to_lower())
