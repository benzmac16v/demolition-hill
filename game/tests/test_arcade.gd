# SPDX-License-Identifier: GPL-3.0-or-later
# Arcade races: crates, what comes out of them, and what that does to cars.
extends "res://tests/test_base.gd"

const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const Kind := ArcadeItems.Kind
const Effect := ArcadeRace.Effect
const Thing := ArcadeRace.Thing


## Keeps what the host would have sent.
class Listener extends Node:
	var sent: Array[PackedByteArray] = []
	func send_event(data: PackedByteArray) -> void:
		sent.append(data)
	func is_quiet() -> bool:
		return false
	func ping_ms() -> float:
		return 0.0


## An arcade race under way, everyone standing still unless `driving`.
func _start(bots := 3, track := 0, driving := false) -> Node:
	seed(1)
	Game.round_config = {"contest": 3, "layout": TrackCatalog.arcade_choices()[track], "seed": 5}
	Game.round_config = TrackCatalog.pack(Game.round_config)
	var round_node := HILL_ROUND.instantiate()
	round_node.bot_count = bots
	round_node.countdown = 0.05
	spawn(round_node)
	Game.round_config = {}
	await physics_frames(10)
	if not driving:
		for car: Car in round_node.cars:
			for title in ["PlayerDriver", "Racer"]:
				var driver := car.get_node_or_null(title)
				if driver != null:
					driver.set_physics_process(false)
			car.set_driver_input(0.0, 0.0, 0.0, false)
	return round_node


## Lines cars up down the first straight, `gap` metres apart, car 0 last.
func _line_up(round_node: Node, gap := 16.0, along := 20.0) -> void:
	for i in round_node.cars.size():
		round_node._track.place(round_node.cars[i], along + i * gap)
		round_node.cars[i].respawn(round_node._track.transform_at(along + i * gap))
	await physics_frames(60)


func test_leaders_defend_and_stragglers_catch_up() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var first := {}
	var last := {}
	for i in 2000:
		var a := ArcadeItems.roll(0.0, 0.0, rng)
		var b := ArcadeItems.roll(1.0, 0.0, rng)
		first[a] = first.get(a, 0) + 1
		last[b] = last.get(b, 0) + 1

	for kind in [Kind.HOOK, Kind.MUD, Kind.TOOLBOX, Kind.REPAIR]:
		assert_true(not first.has(kind), "%s for the leader of a sound car" % ArcadeItems.NAMES[kind])
	assert_true(first[Kind.OIL] > first[Kind.NITRO] * 3, "the leader gets nitro as often as oil")
	assert_true(last[Kind.NITRO] > last[Kind.OIL] * 3, "the last car gets oil as often as nitro")
	assert_true(not last.has(Kind.NONE), "an empty crate")
	var tape := 0
	for i in 500:
		tape += 1 if ArcadeItems.roll(0.5, 1.0, rng) == Kind.REPAIR else 0
	assert_true(tape > 50, "no tape for a wreck")


func test_arcade_tracks_are_long_and_their_crates_can_be_reached() -> void:
	var tracks := TrackCatalog.arcade_choices()
	assert_true(tracks.size() >= TrackCatalog.ARCADE.size() and not tracks.has(-1), "a track was turned down: %s" % [tracks])
	for index in TrackCatalog.ARCADE.size():
		assert_true(not TrackCatalog.choices().has(tracks[index]), "an arcade track is on offer for ordinary events")
		var round_node: Node = await _start(1, index)
		var track: RaceTrack = round_node._track
		var title := TrackCatalog.name_of(tracks[index])

		assert_true(track.lap_length() > 1200.0, "%s is only %.0f m" % [title, track.lap_length()])
		assert_true(round_node.race.laps * track.lap_length() > 3500.0, "%s is over in %d laps" % [title, round_node.race.laps])
		assert_true(round_node.arcade.crates.size() >= 30, "%s has %d crates" % [title, round_node.arcade.crates.size()])
		for crate in round_node.arcade.crates:
			assert_true(absf(crate.lateral) < track.track_width * 0.5 - 2.0, "%s: a crate in the wall" % title)
			assert_true(absf(track.path.bank(crate.along)) < 0.02 and track.is_clear(track.point_at(crate.along), crate.along, track.track_width * 0.5),
				"%s: a crate on a bank or a crossing at %.0f m" % [title, crate.along])
		cleanup()


func test_smashing_a_crate_gives_an_item_and_it_comes_back() -> void:
	var round_node: Node = await _start(1)
	var arcade: ArcadeRace = round_node.arcade
	var crate: Dictionary = arcade.crates[2]
	var track: RaceTrack = round_node._track

	track.place(round_node.player, crate.along)
	round_node.player.respawn(track.transform_at(crate.along, crate.lateral))
	await physics_frames(20)

	assert_true(arcade.carried[0] != Kind.NONE and arcade.opening[0] > 0.0, "nothing in the crate")
	assert_true(crate.back_in > 0.0, "the crate is still there")
	arcade.use(0)
	assert_true(arcade.carried[0] != Kind.NONE, "used before it was open")
	round_node.player.respawn(track.transform_at(crate.along + 40.0))
	await physics_frames(int(ArcadeRace.CRATE_BACK_SECONDS * 120.0) + 20)
	assert_true(crate.back_in <= 0.0 and arcade.opening[0] <= 0.0, "the crate didn't come back")


func test_a_wrench_spins_the_car_ahead_right_round() -> void:
	var round_node: Node = await _start(1)
	await _line_up(round_node, 22.0)
	var arcade: ArcadeRace = round_node.arcade
	var target: Car = round_node.cars[1]
	var grip := target.grip_scale
	var notes := []
	arcade.noted.connect(func(kind, id, by, _with): notes.append([kind, id, by]))
	arcade._carry(0, Kind.WRENCH, 1, 0.0)

	arcade.use(0)
	assert_true(arcade.carried[0] == Kind.NONE and arcade.things.size() == 1, "nothing was thrown")
	for i in 240:
		await physics_frames(1)
		if arcade.has(1, Effect.SPIN):
			break
	assert_true(arcade.has(1, Effect.SPIN) and target.grip_scale < grip * 0.5, "the wrench missed")
	assert_true(notes.has([ArcadeRace.Note.GOT_HIT, 1, 0]), "nobody was told: %s" % [notes])
	assert_true(arcade.things.is_empty(), "the wrench flew on")
	var facing := -target.global_basis.z
	var turned := 0.0
	var last := facing
	for i in int(ArcadeRace.SECONDS[Effect.SPIN] * 120.0) + 4:
		await physics_frames(1)
		var now := -target.global_basis.z
		turned += Vector2(last.x, last.z).angle_to(Vector2(now.x, now.z))
		last = now

	assert_true(absf(absf(turned) - TAU) < 0.6, "turned %.0f degrees" % rad_to_deg(turned))
	assert_almost(target.grip_scale, grip, "the grip didn't come back", 0.001)
	assert_true(arcade.has(1, Effect.SAFE) and not arcade.spin_out(1, 0, Kind.WRENCH), "spun again straight away")


func test_things_thrown_back_go_back() -> void:
	var round_node: Node = await _start(1)
	await _line_up(round_node, 25.0)
	var arcade: ArcadeRace = round_node.arcade
	for kind in [Kind.WRENCH, Kind.TIRE]:
		arcade._effects[0].clear()
		arcade._carry(1, kind, 1, 0.0)

		arcade.use(1, true)
		for i in 300:
			await physics_frames(1)
			if arcade.has(0, Effect.SPIN):
				break

		assert_true(arcade.has(0, Effect.SPIN), "%s didn't get the car behind" % ArcadeItems.NAMES[kind])
		arcade._stop(0, Effect.SPIN)


func test_oil_and_bombs_get_whoever_is_there() -> void:
	var round_node: Node = await _start(2)
	await _line_up(round_node, 12.0)
	var arcade: ArcadeRace = round_node.arcade
	arcade._carry(2, Kind.OIL, 1, 0.0)
	arcade.use(2)
	await physics_frames(30)
	assert_true(arcade.things.size() == 1, "no slick")
	var slick: Dictionary = arcade.things.values()[0]
	assert_true(not arcade.has(1, Effect.SPIN) and not arcade.has(2, Effect.SPIN), "spun without touching it")

	round_node.cars[1].respawn(Transform3D(round_node.cars[1].global_basis.orthonormalized(), slick.pos))
	await physics_frames(60)
	assert_true(arcade.has(1, Effect.SPIN), "drove through oil and never noticed")

	var front: Car = round_node.cars[2]
	var before := front.get_zone_health(Car.Zone.REAR)
	arcade._appear(900, Thing.BOMB, 0, front.to_global(Vector3(0.0, 0.0, 4.2)), Vector3.ZERO, -1)
	await physics_frames(int(ArcadeRace.LIFE[Thing.BOMB] * 120.0) + 10)
	assert_true(not arcade.things.has(900) and (arcade.has(2, Effect.SPIN) or arcade.has(2, Effect.SAFE)), "the bomb did nothing")
	assert_true(front.get_zone_health(Car.Zone.REAR) < before, "a blast without a scratch")
	assert_true(front.is_alive(), "one bomb wrecked a sound car")


func test_a_bomb_thrown_at_speed_stays_ahead_of_the_thrower() -> void:
	var round_node: Node = await _start(1)
	round_node._track.place(round_node.cars[1], 900.0)
	round_node.cars[1].respawn(round_node._track.transform_at(900.0))
	var car: Car = round_node.player
	round_node._track.place(car, 5.0)
	car.respawn(round_node._track.transform_at(5.0))
	await physics_frames(60)
	var arcade: ArcadeRace = round_node.arcade
	var way := -car.global_basis.z
	var bang := [Vector3.INF, 0.0]
	arcade.thing_ended.connect(func(at, _thing, how):
		if how == ArcadeRace.End.BANG:
			bang[0] = at
			bang[1] = (at - car.global_position).dot(way))
	arcade._carry(0, Kind.BOMB, 1, 0.0)
	car.linear_velocity = way * 24.0
	arcade.use(0)

	for i in int(ArcadeRace.LIFE[Thing.BOMB] * 120.0) + 10:
		car.linear_velocity = Vector3(way.x * 24.0, car.linear_velocity.y, way.z * 24.0)
		await physics_frames(1)

	assert_true((bang[0] as Vector3).is_finite() and bang[1] > ArcadeRace.BANG_REACH, "went off %.1f m ahead" % bang[1])
	assert_true(not arcade.has(0, Effect.SPIN), "blew up whoever threw it")


func test_armor_stops_one_hit() -> void:
	var round_node: Node = await _start(1)
	var arcade: ArcadeRace = round_node.arcade
	arcade.start(1, Effect.ARMOR)

	assert_true(not arcade.spin_out(1, 0, Kind.TIRE), "armor let it through")
	assert_true(not arcade.has(1, Effect.ARMOR) and arcade.has(1, Effect.SAFE), "the armor is still on")
	arcade._stop(1, Effect.SAFE)
	assert_true(arcade.spin_out(1, 0, Kind.TIRE), "stopped two")


func test_nitro_and_the_hook_pull() -> void:
	var round_node: Node = await _start(1)
	await _line_up(round_node, 45.0)
	var arcade: ArcadeRace = round_node.arcade
	var grip: float = round_node.player.grip_scale
	arcade._carry(0, Kind.HOOK, 1, 0.0)
	arcade.use(0)
	assert_true(arcade.hooked_to(0) == 1, "hooked %d" % arcade.hooked_to(0))
	await physics_frames(120)
	assert_true(round_node.player.get_forward_speed() > 3.0, "the hook doesn't pull: %.1f m/s" % round_node.player.get_forward_speed())
	arcade._stop(0, Effect.HOOKED)

	var before: float = round_node.player.get_forward_speed()
	arcade._carry(0, Kind.NITRO, 1, 0.0)
	arcade.use(0)
	await physics_frames(120)
	assert_true(round_node.player.get_forward_speed() > before + 4.0, "nitro: %.1f to %.1f m/s" % [before, round_node.player.get_forward_speed()])
	await physics_frames(int(ArcadeRace.SECONDS[Effect.GRIP] * 120.0))
	assert_almost(round_node.player.grip_scale, grip, "the grip stayed", 0.001)

	# Nobody ahead: the hook stays in hand.
	arcade._carry(1, Kind.HOOK, 1, 0.0)
	round_node.player.respawn(round_node._track.transform_at(20.0))
	await physics_frames(10)
	arcade.use(1)
	assert_true(arcade.carried[1] == Kind.HOOK, "threw the hook at nobody")


## Full lock at speed, and how far it slides (degrees) and turns (rad/s).
func _corner(round_node: Node, with_nitro: bool, seconds: float) -> Array:
	var car: Car = round_node.player
	round_node._track.place(car, 20.0)
	car.respawn(round_node._track.transform_at(20.0))
	await physics_frames(60)
	car.linear_velocity = -car.global_basis.z * 20.0
	if with_nitro:
		round_node.arcade.start(0, Effect.NITRO)
		# Sideways already: it has to catch that as well.
		car.linear_velocity += car.global_basis.x * 6.0
	var worst := 0.0
	var turned := 0.0
	for i in int(seconds * 120.0):
		car.set_driver_input(1.0, 0.0, 0.35 * signf(sin(i / 24.0)), false)
		await physics_frames(1)
		var v := car.linear_velocity
		if i > 60:
			worst = maxf(worst, rad_to_deg(absf(atan2(v.dot(car.global_basis.x), v.dot(-car.global_basis.z)))))
			turned = maxf(turned, absf(car.angular_velocity.dot(car.global_basis.y)))
	return [worst, turned, car.global_basis.y.y]


func test_nitro_goes_where_it_is_steered_and_lets_go_after_the_push() -> void:
	var round_node: Node = await _start(0)
	var plain: Array = await _corner(round_node, false, 1.8)
	var nitro: Array = await _corner(round_node, true, 1.8)
	print("      slide %.1f and turn %.2f plain, %.1f and %.2f on nitro" % [plain[0], plain[1], nitro[0], nitro[1]])
	assert_true(nitro[0] < 6.0 and nitro[2] > 0.9, "slides %.1f degrees on nitro" % nitro[0])
	assert_true(nitro[1] > 0.15, "hardly turns")

	var arcade: ArcadeRace = round_node.arcade
	arcade.start(0, Effect.NITRO)
	await physics_frames(int(ArcadeRace.SECONDS[Effect.NITRO] * 120.0) + 12)
	assert_true(not arcade.has(0, Effect.NITRO) and arcade.has(0, Effect.GRIP), "the grip went with the push")
	arcade.start(0, Effect.SPIN)
	assert_true(not arcade.has(0, Effect.GRIP), "a hit doesn't get through the grip")


func test_a_wreck_is_towed_back_into_the_race() -> void:
	var round_node: Node = await _start(1)
	var arcade: ArcadeRace = round_node.arcade
	var state: PackedByteArray = round_node.player.get_damage_state()
	state[Car.Zone.ENGINE] = 0
	round_node.player.set_damage_state(state)
	assert_true(not round_node.player.is_alive(), "not a wreck to begin with")

	await physics_frames(4)

	assert_true(round_node.player.is_alive() and arcade.has(0, Effect.SAFE), "left for scrap")
	assert_true(not round_node.is_finished() and not round_node._spectating, "out of the race")


func test_clients_hear_everything_the_host_decides() -> void:
	# Arrange: one race as host, and what it sends.
	var round_node: Node = await _start(2)
	await _line_up(round_node, 20.0)
	var arcade: ArcadeRace = round_node.arcade
	var listener := Listener.new()
	spawn(listener)
	round_node.net = listener
	arcade._crate_taken(4)
	arcade._tell(ArcadeRace.Event.CRATE, func(buf): buf.put_u8(4))
	arcade._carry(1, Kind.TOOLBOX, 3, 0.5)
	arcade.start(2, Effect.ARMOR)
	arcade.start(0, Effect.MUDDY)
	arcade._throw(1, Thing.TIRE, false)
	var thing: Dictionary = arcade.things.values()[0].duplicate()
	var sent := listener.sent.duplicate()

	# Act: the same race, as a client that knows nothing yet.
	round_node.set_physics_process(false)
	round_node.mode = round_node.Mode.CLIENT
	arcade.crates[4].back_in = 0.0
	arcade._now_carries(1, Kind.NONE, 0, 0.0)
	for id in 3:
		arcade._effects[id].clear()
	arcade.things.clear()
	for packet: PackedByteArray in sent:
		arcade.receive(packet)

	# Assert
	assert_true(arcade.crates[4].back_in > 0.0, "the crate")
	assert_true(arcade.carried[1] == Kind.TOOLBOX and arcade.goes[1] == 3 and absf(arcade.opening[1] - 0.5) < 0.01, "what's carried")
	assert_true(arcade.has(2, Effect.ARMOR) and arcade.has(0, Effect.MUDDY), "the effects")
	assert_true(arcade.things.size() == 1 and (arcade.things.values()[0].pos as Vector3).distance_to(thing.pos) < 0.01, "the tire")

	# Rubbish off the network changes nothing.
	var count := arcade.things.size()
	for packet: PackedByteArray in sent:
		arcade.receive(packet.slice(0, packet.size() - 1))
		for at in range(3, packet.size()):
			var bad: PackedByteArray = packet.duplicate()
			bad[at] = 255
			arcade.receive(bad)
	arcade.receive(PackedByteArray())
	arcade.receive(PackedByteArray([2, round_node.round_id, 99]))
	assert_true(arcade.things.size() <= count + 30, "a pile of things")
	await physics_frames(5)
	for it in arcade.things.values():
		assert_true((it.pos as Vector3).is_finite(), "something flew off to nowhere")


func test_a_players_throw_survives_lost_packets() -> void:
	var driver := Node.new()
	driver.set_script(NET_INPUT_DRIVER)
	var throws := []
	driver.item_used.connect(func(back): throws.append(back))

	driver.receive(1, 0.0, 0.0, 0.0, false, false)
	# Packets 2 to 4 are lost; the throw was in 3.
	for seq in range(5, 9):
		driver.receive(seq, 0.0, 0.0, 0.0, false, false, 0, true, 1, true)
	driver.receive(9, 0.0, 0.0, 0.0, false, false, 0, true, 2, false)
	driver.receive(8, 0.0, 0.0, 0.0, false, false, 0, true, 1, true)

	assert_true(throws == [true, false], "threw %s" % [throws])
	driver.free()


func test_the_news_is_about_the_player() -> void:
	var name_of := func(id): return ["You", "Hoss", "Tex"][id]
	assert_true(ArcadeHud.news(ArcadeRace.Note.GOT_HIT, 0, 1, Kind.OIL, 0, name_of) == "Hoss got you with an oil slick!", "hit by oil")
	assert_true(ArcadeHud.news(ArcadeRace.Note.GOT_HIT, 2, 0, Kind.WRENCH, 0, name_of) == "You got Tex!", "hit somebody")
	assert_true(ArcadeHud.news(ArcadeRace.Note.GOT_HIT, 2, 1, Kind.WRENCH, 0, name_of) == "", "none of the player's business")
