# SPDX-License-Identifier: GPL-3.0-or-later
# Network replication for a hill round (child of the round in HOST/CLIENT).
#
# Host: every SNAPSHOT_INTERVAL ticks sends each client a snapshot:
#   header (round state, that client's last applied input sequence), damage
#   bytes every DAMAGE_EVERY snapshots, then every body via DHSnapshotCodec
#   (truck and trailer if the event has them, then cars in id order). Applies validated client inputs.
#   Impacts are sent reliably so clients can crush their meshes too.
#
# Client: the local car is predicted. It runs real physics locally and is
#   nudged toward the host's state, compared against our own history at the
#   same moment (soft reconciliation, no rollback). That puts
#   it one round trip ahead of the newest snapshot, so every other body is
#   carried forward to the same moment: cars are heavy and change course
#   slowly, and what you see is then where you hit it. When a snapshot shows
#   the guess was off, the difference is eased out instead of jumping.
#   While riding the trailer (or wrecked) the local car follows the host like
#   the others: riding is mostly holding still, and this avoids prediction
#   sliding it around the deck.
#
# Every packet names its round. Packets of the last round are still on their
# way while the next one loads, and its ticks and input numbers start over.
extends Node

const VERSION := 10
const PHASE_WAITING := 255
const NO_PLACE := 255
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
## On the horn: the same bit of the flags in an input and of each car's in a
## snapshot. Older versions leave it alone.
const HORN_BIT := 64
## In an input: the rear axle steers by itself (monster trucks).
const AUTO_REAR_BIT := 128
const SNAPSHOT_INTERVAL := 4        # physics ticks -> 30 Hz at 120 Hz
const DAMAGE_EVERY := 10            # snapshots
const INPUT_INTERVAL := 2           # physics ticks -> 60 Hz
const MAX_CAR_LEAD_MS := 300.0      # furthest a car is carried past its last snapshot
const MAX_RIG_LEAD_MS := 300.0      # the truck and trailer are more predictable
const EASE_SECONDS := 0.09          # how fast a wrong guess is eased out
const EASE_LIMIT := 4.0             # m; beyond this a body is just moved
## Loading players tell the host how far they are, in packets with this mark,
const LOADING_MARK := 0xF1
## and it waits for them, unless one says nothing for this long (building
## the round is one long silence), gets no further, or takes forever. They
## can still join in when they're done.
const LOADING_SILENCE_MS := 30000.0
const LOADING_STUCK_MS := 60000.0
const LOADING_LIMIT_MS := 240000.0
const QUIET_MS := 1000.0            # no snapshots for this long is worth a warning
const SNAP_DISTANCE := 4.0          # m; beyond this the local car is snapped
const SOFT_GAIN := 0.2              # fraction of the error corrected per snapshot
const RIDE_EXIT_SNAPSHOTS := 3
const HISTORY_SIZE := 256
const FIRST_RTT_MS := 60.0
const TICK_MS := SnapshotClock.TICK_MS
const EVENT_IMPACT := 1
const EVENT_RUTS := 3  # ArcadeRace has 2
## A car that a monster truck drove over: how far each place of its top is down.
const EVENT_FLAT := 5  # 4 is EVENT_PARTS
const FLAT_BYTES := DHVehicle.TOP_ACROSS * DHVehicle.TOP_ALONG
const FLAT_EVERY := 24  # physics ticks
## Host: what has changed in the ground goes out a piece of it at a time, worst
## first. About 3 kB/s for each player at most; a relay has little to spare.
const RUTS_EVERY := 12  # physics ticks
const RUTS_AT_ONCE := 3
const RUT_BYTES := 300  # that no other piece is added to
const EXTRAS := 6  # spare bytes a body has in a snapshot
const RPM_STEP := 40.0
## Host: where the parts lie that came off cars (DroppedParts). Every one that
## has come to rest goes out once; of those on the move each player gets the
## nearest, 28 bytes each: at most 2.4 kB/s, and nothing while all lie still.
const EVENT_PARTS := 4
const PARTS_EVERY := 12  # physics ticks
const PARTS_MOVING := 8
const PARTS_SETTLED := 16
## Parts can be this far (m) past what there is of the track.
const PARTS_BEYOND := 40.0
const RESET_REPEATS := 6
const RESET_COOLDOWN_MS := 2000

var round_node: Node
var tick := 0
## Index of the first car among the bodies: 2 behind a truck and trailer.
var _first := 0

# Client state.
var _newest := {}                # last snapshot
var _clock := SnapshotClock.new()
var _present := 0.0              # host tick the local car (and the view) is at
var _ease_pos := PackedVector3Array()  # per body: shown minus predicted
var _ease_rot: Array[Quaternion] = []
var _heard_ms := 0.0
var _bad_hit_told := false      # one line in the log is enough
var _unreconciled := {}          # snapshot the local car hasn't been checked against
var _input_seq := 0
var _sent := {}                  # input seq -> when it left, for the round trip
var _history: Array = []         # our own car per tick: {at (host tick), pos, rot, lin}
var _rtt_ms := -1.0             # -1 until measured
var _riding := false
var _ride_off_count := 0
var _reset_pending := 0
## Items used so far (0-3, round again) and which way the last one went. In
## every input, so a lost packet doesn't lose the throw.
var _uses := 0
var _use_back := false
var _last_ack := -1
var snapshots_received := 0
## Prediction quality (client): error between our past state and the host's.
var correction_error_sum := 0.0
var correction_error_max := 0.0
var corrections := 0
var hard_snaps := 0
## Trailer riding seen by the client (test metrics).
var best_hold := 0.0
var boardings := 0
var _was_holding := false
## How far bodies were shown from where the host had them (test metric).
var measure_view := false
var view_error_sum := 0.0
var view_errors := 0
var _view_log: Array = []        # [present tick, positions]
var inputs_received := 0
var _flatter := {}  # host: cars to tell about

# Host state.
var _snapshot_count := 0
var _last_reset := {}            # car id -> msec
var _ready_peers := {}           # peers that have sent input (round loaded)
var _loading_peers := {}         # peer -> {percent, heard (ms), moved (ms)}
var _waiting_since := 0.0
var _parts: DroppedParts


func setup(round_ref: Node) -> void:
	round_node = round_ref
	Net.packet_received.connect(_on_packet)
	_first = 2 if round_node.rig != null else 0
	_ease_pos.resize(round_node.cars.size() + _first)
	_ease_rot.resize(round_node.cars.size() + _first)
	_ease_rot.fill(Quaternion.IDENTITY)
	_heard_ms = _now_ms()
	_waiting_since = _heard_ms
	if round_node.ruts() != null:
		round_node.ruts().ground.set_ruts_from_host(not _is_host())
	_parts = DroppedParts.beside(round_node)
	_parts.cars = round_node.cars
	_parts.bounds = (round_node.get_node("Track") as RaceTrack).bounds().grow(PARTS_BEYOND)
	if not _is_host():
		_parts.own_car = round_node.player
	if _is_host():
		for i in round_node.cars.size():
			round_node.cars[i].impacted.connect(_on_host_impact.bind(i))
			var flat: FlatMetal = FlatMetal.of(round_node.cars[i])
			if flat != null:
				flat.flatter.connect(func(): _flatter[i] = true)


## Host: every client with a car in this round (and still connected) has
## loaded it and started sending input, or isn't worth waiting for.
func all_clients_ready() -> bool:
	return still_loading().is_empty()


## Host: the players it's waiting for, with how far they are if they've said.
func still_loading() -> PackedStringArray:
	var names := PackedStringArray()
	var now := _now_ms()
	for spec in round_node.car_specs:
		if spec.kind != "human" or spec.peer == 1 or not Net.roster.has(spec.peer) or _ready_peers.has(spec.peer):
			continue
		var news: Dictionary = _loading_peers.get(spec.peer, {})
		if worth_waiting(now, _waiting_since, news):
			names.append("%s (%d%%)" % [spec.name, news.percent] if not news.is_empty() else str(spec.name))
	return names


## Whether to go on waiting for a player who's been loading since `since` and
## last sent `news` (empty: nothing yet).
static func worth_waiting(now: float, since: float, news: Dictionary) -> bool:
	return now - since < LOADING_LIMIT_MS and now - news.get("heard", since) < LOADING_SILENCE_MS \
		and now - news.get("moved", since) < LOADING_STUCK_MS


## Client: the smoothed round trip to the host, in milliseconds.
func ping_ms() -> float:
	return _rtt_ms if _rtt_ms >= 0.0 else FIRST_RTT_MS


## Client: nothing has come from the host for a while.
func is_quiet() -> bool:
	return not _is_host() and _now_ms() - _heard_ms > QUIET_MS


static func _now_ms() -> float:
	return Time.get_ticks_usec() / 1000.0


func request_reset() -> void:
	_reset_pending = RESET_REPEATS


func request_use(back: bool) -> void:
	_uses = (_uses + 1) & 3
	_use_back = back


## Host: an event for everyone in the round, that has to arrive.
func send_event(data: PackedByteArray) -> void:
	for peer in _round_peers():
		Net.send_packet(peer, Net.Kind.EVENT, data, true)


func _is_host() -> bool:
	return round_node.mode == round_node.Mode.HOST


func _physics_process(_delta: float) -> void:
	tick += 1
	if _is_host():
		if tick % SNAPSHOT_INTERVAL == 0:
			_send_snapshots()
		if tick % RUTS_EVERY == 0:
			_send_ruts()
		if tick % PARTS_EVERY == PARTS_EVERY / 2:
			_send_parts()
		if tick % FLAT_EVERY == 0:
			_send_flat()
	else:
		# Not as the packet arrives: between physics steps a body's node still
		# has the transform from before the last step, and correcting from that
		# would take a tick of movement away every time.
		if not _unreconciled.is_empty():
			_reconcile(_unreconciled)
			_unreconciled = {}
		# The first input tells the host we're ready.
		if round_node.loading:
			Game.tell_host_loading(round_node.loaded)
		elif tick % INPUT_INTERVAL == 0:
			_send_input()
		_apply_client_view()


# --- The horn ---------------------------------------------------------------

static func horn_bit(car: Car) -> int:
	return HORN_BIT if car.is_honking() else 0


static func hear_horn(car: Car, bits: int) -> void:
	car.horn = (bits & HORN_BIT) != 0


# --- Host -------------------------------------------------------------------

func _send_snapshots() -> void:
	_snapshot_count += 1
	var common := _common_state(_snapshot_count % DAMAGE_EVERY == 0)
	for peer in _round_peers():
		Net.send_packet(peer, Net.Kind.SNAPSHOT, _snapshot_for(peer, common))


## A snapshot's start, which is each client's own, and the rest.
func _snapshot_for(peer: int, common: PackedByteArray) -> PackedByteArray:
	var header := StreamPeerBuffer.new()
	header.put_u8(VERSION)
	header.put_u8(round_node.round_id)
	header.put_u32(tick)
	header.put_u16(_last_seq_for(peer) & 0xFFFF)
	var packet := header.data_array
	packet.append_array(common)
	return packet


## What every client is told alike: the round, each car's health now and then,
## and where everything is.
func _common_state(with_damage: bool) -> PackedByteArray:
	var bodies := _encode_bodies()
	var cars: Array = round_node.cars
	var common := StreamPeerBuffer.new()
	common.put_u8(_phase_code())
	common.put_float(round_node.truck_lap_total())
	common.put_u8(1 if round_node.is_finished() else 0)
	common.put_8(round_node.winner())
	common.put_8(round_node.second())
	common.put_u8(cars.size())
	var order: Array = round_node.order()
	for i in cars.size():
		common.put_u8(clampi(roundi(round_node.hold_progress(i) * 255.0), 0, 255))
		var bits := 0
		bits |= 1 if round_node.is_holding(i) else 0
		bits |= 2 if round_node.is_lapped(i) else 0
		bits |= 4 if cars[i].is_alive() else 0
		bits |= 8 if round_node.rig != null and round_node.rig.trailer.carries(cars[i]) else 0
		bits |= 16 if round_node.is_done(i) else 0
		bits |= 32 if CarLights.is_braking(cars[i]) else 0
		bits |= horn_bit(cars[i])
		common.put_u8(bits)
		var place := order.find(i)
		common.put_u8(place if place >= 0 else NO_PLACE)
	common.put_u8(1 if with_damage else 0)
	if with_damage:
		for car in cars:
			common.put_data(car.get_damage_state())
	common.put_data(bodies)
	return common.data_array


func _send_ruts() -> void:
	var peers := _round_peers().filter(func(peer: int) -> bool: return _ready_peers.has(peer))
	if round_node.ruts() == null or peers.is_empty():
		return
	var sent := 0
	for i in RUTS_AT_ONCE:
		var news: PackedByteArray = round_node.ruts().ground.tell_ruts()
		if news.is_empty():
			return
		var packet := PackedByteArray([EVENT_RUTS, round_node.round_id])
		packet.append_array(news)
		for peer in peers:
			Net.send_packet(peer, Net.Kind.EVENT, packet, true)
		sent += packet.size()
		if sent >= RUT_BYTES:
			return


func _send_parts() -> void:
	var peers := _round_peers().filter(func(peer: int) -> bool: return _ready_peers.has(peer))
	if peers.is_empty():
		return
	var settled := _parts_packet(_parts.take_settled(PARTS_SETTLED))
	for peer: int in peers:
		if not settled.is_empty():
			Net.send_packet(peer, Net.Kind.EVENT, settled, true)
		for i in round_node.car_specs.size():
			if round_node.car_specs[i].kind == "human" and round_node.car_specs[i].peer == peer:
				var moving := _parts_packet(_parts.moving_near(round_node.cars[i].global_position, PARTS_MOVING))
				if not moving.is_empty():
					Net.send_packet(peer, Net.Kind.EVENT, moving)


func _parts_packet(parts: Array[DroppedParts.Part]) -> PackedByteArray:
	var news := _parts.tell(parts, tick)
	if news.is_empty():
		return news
	var packet := PackedByteArray([EVENT_PARTS, round_node.round_id])
	packet.append_array(news)
	return packet


func _send_flat() -> void:
	for id: int in _flatter:
		var packet := PackedByteArray([EVENT_FLAT, round_node.round_id, id])
		packet.append_array(round_node.cars[id].get_top_state())
		for peer in _round_peers():
			if _ready_peers.has(peer):
				Net.send_packet(peer, Net.Kind.EVENT, packet, true)
	_flatter.clear()


## Connected players with a car in this round. Others wait in the lobby.
func _round_peers() -> Array:
	var peers: Array = []
	for spec in round_node.car_specs:
		if spec.kind == "human" and spec.peer != 1 and Net.roster.has(spec.peer):
			peers.append(spec.peer)
	return peers


## WAITING -> 255, RACING -> 0, COUNTDOWN -> remaining tenths (1-254).
func _phase_code() -> int:
	match round_node.phase:
		round_node.Phase.WAITING:
			return PHASE_WAITING
		round_node.Phase.COUNTDOWN:
			return clampi(ceili(round_node.countdown * 10.0), 1, 254)
	return 0


func _encode_bodies() -> PackedByteArray:
	var bodies: Array = [round_node.rig.truck, round_node.rig.trailer] if round_node.rig != null else []
	bodies.append_array(round_node.cars)
	var positions := PackedVector3Array()
	var rotations := PackedFloat32Array()
	var linear := PackedVector3Array()
	var angular := PackedVector3Array()
	var extras := PackedByteArray()
	for body: DHVehicle in bodies:
		var xf := body.global_transform
		positions.append(xf.origin)
		var q := xf.basis.get_rotation_quaternion()
		rotations.append_array([q.x, q.y, q.z, q.w])
		linear.append(body.linear_velocity)
		angular.append(body.angular_velocity)
		var gear := clampi(body.get_gear() + 2, 0, 15)
		var points: int = clampi(round_node.points(round_node.cars.find(body)), 0, 0xFFFF)
		extras.append_array([gear, clampi(roundi(body.get_engine_rpm() / RPM_STEP), 0, 255), points & 0xFF, points >> 8, 0, 0])
	return DHSnapshotCodec.encode(positions, rotations, linear, angular, extras)


func _last_seq_for(peer: int) -> int:
	for car in round_node.cars:
		var driver: Node = car.get_node_or_null("NetInputDriver")
		if driver != null and driver.peer == peer:
			return maxi(driver.last_seq, 0)
	return 0


func _on_host_impact(local_point: Vector3, local_normal: Vector3, impulse: float, damage: float, car_id: int) -> void:
	# Hits that dent go reliably; rubs that only mark the paint come about
	# ten times a second while they last, so losing one doesn't matter.
	var dents := damage > 0.0
	if not dents and impulse < DamageVisuals.SCRAPE_MIN_IMPULSE:
		return
	var data := StreamPeerBuffer.new()
	data.put_u8(EVENT_IMPACT)
	data.put_u8(round_node.round_id)
	data.put_u8(car_id)
	for v in [local_point, local_normal]:
		data.put_float(v.x)
		data.put_float(v.y)
		data.put_float(v.z)
	data.put_float(impulse)
	data.put_float(damage)
	for peer in _round_peers():
		Net.send_packet(peer, Net.Kind.EVENT, data.data_array, dents)


static func loading_news(round_id: int, done: float) -> PackedByteArray:
	return PackedByteArray([round_id, LOADING_MARK, clampi(int(done * 100.0), 0, 100)])


func _host_receive_loading(from_peer: int, data: PackedByteArray) -> void:
	if data[0] != round_node.round_id or data[1] != LOADING_MARK or data[2] > 100:
		return
	var now := _now_ms()
	var before: Dictionary = _loading_peers.get(from_peer, {"percent": -1, "moved": now})
	_loading_peers[from_peer] = {"percent": maxi(data[2], before.percent), "heard": now, "moved": now if data[2] > before.percent else before.moved}


func _host_receive_input(from_peer: int, data: PackedByteArray) -> void:
	if data.size() == 3:
		_host_receive_loading(from_peer, data)
		return
	if data.size() != 9 or data[0] != round_node.round_id:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	buf.get_u8()
	var seq := buf.get_u16()
	var throttle := buf.get_u8() / 255.0
	var brake := buf.get_u8() / 255.0
	var steer := clampf(buf.get_8() / 127.0, -1.0, 1.0)
	var flags := buf.get_u8()
	var gear := buf.get_8()  # checked by set_gear_request
	var rear := clampf(buf.get_8() / 127.0, -1.0, 1.0)
	if not _ready_peers.has(from_peer):
		_ready_peers[from_peer] = true
		if round_node.ruts() != null:
			round_node.ruts().ground.tell_ruts_anew()
		if _parts != null:
			_parts.tell_anew()
		for i in round_node.cars.size():
			if round_node.cars[i].get_roof_drop() > 0.0:
				_flatter[i] = true
	for i in round_node.cars.size():
		var driver: Node = round_node.cars[i].get_node_or_null("NetInputDriver")
		if driver == null or driver.peer != from_peer:
			continue
		var reset := (flags & 2) != 0 and Time.get_ticks_msec() - int(_last_reset.get(i, -RESET_COOLDOWN_MS)) >= RESET_COOLDOWN_MS
		if reset:
			_last_reset[i] = Time.get_ticks_msec()
		inputs_received += 1
		driver.receive(seq, throttle, brake, steer, (flags & 1) != 0, reset, gear, (flags & 4) == 0, (flags >> 3) & 3, (flags & 32) != 0, (flags & HORN_BIT) != 0, rear, (flags & AUTO_REAR_BIT) != 0)
		return


# --- Client -----------------------------------------------------------------

func _send_input() -> void:
	var input: PackedFloat32Array = round_node.player.get_driver_input()
	_input_seq = (_input_seq + 1) & 0xFFFF
	var flags := 1 if input[3] > 0.5 else 0
	if not round_node.player.get_driving_help():
		flags |= 4
	flags |= _uses << 3
	if _use_back:
		flags |= 32
	flags |= horn_bit(round_node.player)
	if round_node.player.get_auto_rear_steer():
		flags |= AUTO_REAR_BIT
	if _reset_pending > 0:
		flags |= 2
		_reset_pending -= 1
	var buf := StreamPeerBuffer.new()
	buf.put_u8(round_node.round_id)
	buf.put_u16(_input_seq)
	buf.put_u8(clampi(roundi(input[0] * 255.0), 0, 255))
	buf.put_u8(clampi(roundi(input[1] * 255.0), 0, 255))
	buf.put_8(clampi(roundi(input[2] * 127.0), -127, 127))
	buf.put_u8(flags)
	buf.put_8(round_node.player.get_gear_request())
	buf.put_8(clampi(roundi(round_node.player.get_rear_steer() * 127.0), -127, 127))
	Net.send_packet(1, Net.Kind.INPUT, buf.data_array)
	_sent[_input_seq] = _now_ms()
	_sent.erase((_input_seq - HISTORY_SIZE) & 0xFFFF)


func _client_receive_snapshot(data: PackedByteArray) -> void:
	var snap := _parse_snapshot(data)
	if snap.is_empty():
		return
	snapshots_received += 1
	var now := _now_ms()
	_heard_ms = now
	_clock.add(snap.tick, now)
	if not _newest.is_empty() and snap.tick <= _newest.tick:
		return  # stale or duplicate
	_measure_view(snap)
	_measure_round_trip(snap.ack, now)
	_ease_into(snap)
	_newest = snap
	_apply_round_state(snap)
	var me: int = round_node.player_id
	best_hold = maxf(best_hold, snap.hold[me])
	if (snap.bits[me] & 1) != 0 and not _was_holding:
		boardings += 1
	_was_holding = (snap.bits[me] & 1) != 0
	for i in round_node.cars.size():
		if i != me:  # its own pedals are right here
			round_node.cars[i].remote_braking = (snap.bits[i] & 32) != 0
			hear_horn(round_node.cars[i], snap.bits[i])
	_hear_engine(snap.extras.slice((me + _first) * EXTRAS), round_node.player)
	var points := PackedInt32Array()
	for i in round_node.cars.size():
		points.append(snap.extras[(i + _first) * EXTRAS + 2] | snap.extras[(i + _first) * EXTRAS + 3] << 8)
	round_node.replicated.points = points
	_unreconciled = snap


## What a body's extra bytes say about its engine (see _encode_bodies).
static func _hear_engine(extras: PackedByteArray, car: Car) -> void:
	car.told_gear = clampi(extras[0] - 2, -1, car.gear_ratios.size())
	car.told_rpm = extras[1] * RPM_STEP


func _parse_snapshot(data: PackedByteArray) -> Dictionary:
	var cars: Array = round_node.cars
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	var min_size := 1 + 1 + 4 + 2 + 1 + 4 + 1 + 1 + 1 + 1 + cars.size() * 3 + 1
	if data.size() < min_size or buf.get_u8() != VERSION or buf.get_u8() != round_node.round_id:
		return {}
	var snap := {"tick": buf.get_u32(), "ack": buf.get_u16(), "phase": buf.get_u8(), "truck_lap": buf.get_float()}
	snap.finished = buf.get_u8() != 0
	snap.winner = buf.get_8()
	snap.second = buf.get_8()
	if buf.get_u8() != cars.size():
		return {}
	var hold := PackedFloat32Array()
	var bits := PackedByteArray()
	var places := {}
	for i in cars.size():
		hold.append(buf.get_u8() / 255.0)
		bits.append(buf.get_u8())
		places[buf.get_u8()] = i
	places.erase(NO_PLACE)
	var taken := places.keys()
	taken.sort()
	snap.order = taken.map(func(place): return places[place])
	snap.hold = hold
	snap.bits = bits
	if buf.get_u8() != 0:
		var damage: Array = []
		for i in cars.size():
			var got: Array = buf.get_data(10)
			if got[0] != OK:
				return {}
			damage.append(got[1])
		snap.damage = damage
	var rest: Array = buf.get_data(data.size() - buf.get_position())
	if rest[0] != OK:
		return {}
	var bodies := DHSnapshotCodec.decode(rest[1])
	if bodies.is_empty() or (bodies.positions as PackedVector3Array).size() != cars.size() + _first:
		return {}
	snap.pos = bodies.positions
	snap.lin = bodies.linear
	snap.ang = bodies.angular
	snap.extras = bodies.extras
	var rot: Array[Quaternion] = []
	var r: PackedFloat32Array = bodies.rotations
	for i in cars.size() + _first:
		rot.append(Quaternion(r[i * 4], r[i * 4 + 1], r[i * 4 + 2], r[i * 4 + 3]).normalized())
	snap.rot = rot
	return snap


func _apply_round_state(snap: Dictionary) -> void:
	var code: int = snap.phase
	if code == PHASE_WAITING:
		round_node.phase = round_node.Phase.WAITING
	elif code == 0:
		round_node.phase = round_node.Phase.RACING
		round_node.countdown = 0.0
	else:
		round_node.phase = round_node.Phase.COUNTDOWN
		round_node.countdown = code / 10.0
	var rep: Dictionary = round_node.replicated
	rep.finished = snap.finished
	rep.winner = snap.winner if snap.winner < round_node.cars.size() else -1
	rep.second = snap.second if snap.second < round_node.cars.size() else -1
	rep.hold = snap.hold
	var holding := PackedByteArray()
	var lapped := PackedByteArray()
	var done := PackedByteArray()
	for b in snap.bits:
		holding.append(b & 1)
		lapped.append((b >> 1) & 1)
		done.append((b >> 4) & 1)
	rep.holding = holding
	rep.lapped = lapped
	rep.done = done
	rep.order = snap.order
	if snap.has("damage"):
		for i in round_node.cars.size():
			round_node.cars[i].set_damage_state(snap.damage[i])


func _reconcile(snap: Dictionary) -> void:
	var me: int = round_node.player_id
	var car: Car = round_node.player
	var on_trailer: bool = (snap.bits[me] & 8) != 0
	var alive: bool = (snap.bits[me] & 4) != 0
	# Ride (or lie wrecked) as a host-driven body; drive predicted otherwise.
	if on_trailer or not alive:
		_ride_off_count = 0
		if not _riding:
			_riding = true
			_hand_over(snap, me + _first)
			car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			car.freeze = true
		return
	if _riding:
		_ride_off_count += 1
		if _ride_off_count < RIDE_EXIT_SNAPSHOTS:
			return
		# Drive on from where the car is shown, which is already the present.
		_riding = false
		var xf := car.global_transform
		car.freeze = false
		_set_body(car, xf.origin, xf.basis.get_rotation_quaternion(), snap.lin[me + _first], snap.ang[me + _first])
		return

	# Compare with where we were when our clock showed the host's tick. Going
	# by the last input the host had applied instead would add the jitter of
	# both computers' frames, which the car then shivers with.
	var past := _own_state_at(snap.tick)
	if past.is_empty():
		return
	var error: Vector3 = snap.pos[me + _first] - past.pos
	corrections += 1
	correction_error_sum += error.length()
	correction_error_max = maxf(correction_error_max, error.length())
	# Correct by the measured offset (all of it if large, a fraction if not)
	# rather than jumping to the host's state, which is a round trip old.
	var gain := SOFT_GAIN
	if error.length() > SNAP_DISTANCE:
		hard_snaps += 1
		gain = 1.0
	var shift: Vector3 = error * gain
	var rot_error: Quaternion = snap.rot[me + _first] * (past.rot as Quaternion).inverse()
	var rot_shift := Quaternion.IDENTITY.slerp(rot_error.normalized(), gain).normalized()
	var vel_shift: Vector3 = (snap.lin[me + _first] - past.lin) * gain
	var xf := car.global_transform
	xf.origin += shift
	xf.basis = Basis((rot_shift * xf.basis.get_rotation_quaternion()).normalized())
	var rid := car.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, car.linear_velocity + vel_shift)
	if gain == 1.0:
		car.reset_physics_interpolation()
	# Keep the history consistent with the corrected trajectory, so the
	# same error isn't corrected again by the next snapshots.
	for h in _history:
		if h.at >= snap.tick - 1.0:
			h.pos += shift
			h.rot = (rot_shift * (h.rot as Quaternion)).normalized()
			h.lin += vel_shift


func _remember_own_car() -> void:
	if not _history.is_empty() and absf(_present - _history[-1].at) > SnapshotClock.JUMP_TICKS:
		_history.clear()  # the clock was reset; the old times mean nothing now
	var car: DHVehicle = round_node.player
	_history.append({"at": _present, "pos": car.global_position,
		"rot": car.global_transform.basis.get_rotation_quaternion(), "lin": car.linear_velocity})
	if _history.size() > HISTORY_SIZE:
		_history.pop_front()


## Our own car at the time the host's clock read `host_tick`, or {} if that
## isn't in the history.
func _own_state_at(host_tick: float) -> Dictionary:
	for i in range(_history.size() - 1, 0, -1):
		var a: Dictionary = _history[i - 1]
		var b: Dictionary = _history[i]
		if a.at <= host_tick and b.at >= host_tick:
			var t := clampf((host_tick - a.at) / maxf(b.at - a.at, 0.001), 0.0, 1.0)
			return {"pos": a.pos.lerp(b.pos, t), "rot": (a.rot as Quaternion).slerp(b.rot, t), "lin": a.lin.lerp(b.lin, t)}
	return {}


func _measure_round_trip(ack: int, now: float) -> void:
	if ack == _last_ack or not _sent.has(ack):
		return
	_last_ack = ack
	var sample: float = now - _sent[ack]
	_rtt_ms = sample if _rtt_ms < 0.0 else lerpf(_rtt_ms, sample, 0.03)


static func _set_body(body: DHVehicle, pos: Vector3, rot: Quaternion, lin: Vector3, ang: Vector3) -> void:
	var rid := body.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(rot), pos))
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, lin)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, ang)


func _body(index: int) -> DHVehicle:
	if index < _first:
		return round_node.rig.truck if index == 0 else round_node.rig.trailer
	return round_node.cars[index - _first]


## Seconds from a snapshot to the present, as far as body `index` may be
## carried. Riders go with the trailer so they stay put on the deck.
func _lead(snap: Dictionary, index: int) -> float:
	var on_rig: bool = index < _first or (snap.bits[index - _first] & 8) != 0
	return clampf((_present - snap.tick) * TICK_MS, 0.0, MAX_RIG_LEAD_MS if on_rig else MAX_CAR_LEAD_MS) / 1000.0


## Where a body will be `ahead` seconds after a snapshot if it holds its
## speed and keeps turning as it was.
static func carry_position(pos: Vector3, lin: Vector3, ang: Vector3, ahead: float) -> Vector3:
	return pos + lin * ahead + ang.cross(lin) * (0.5 * ahead * ahead)


static func carry_rotation(rot: Quaternion, ang: Vector3, ahead: float) -> Quaternion:
	var spin := ang * ahead
	if spin.length_squared() < 1e-8:
		return rot
	return (Quaternion(spin.normalized(), spin.length()) * rot).normalized()


## The new snapshot moves our guess of every body: remember the difference
## so the view keeps its place and slides over to the new guess.
func _ease_into(snap: Dictionary) -> void:
	if _newest.is_empty():
		return
	for index in _ease_pos.size():
		var was := _lead(_newest, index)
		var is_now := _lead(snap, index)
		var from: Vector3 = carry_position(_newest.pos[index], _newest.lin[index], _newest.ang[index], was) + _ease_pos[index]
		var to := carry_position(snap.pos[index], snap.lin[index], snap.ang[index], is_now)
		if from.distance_to(to) > EASE_LIMIT:
			_ease_pos[index] = Vector3.ZERO
			_ease_rot[index] = Quaternion.IDENTITY
			continue
		_ease_pos[index] = from - to
		var from_rot := _ease_rot[index] * carry_rotation(_newest.rot[index], _newest.ang[index], was)
		_ease_rot[index] = (from_rot * carry_rotation(snap.rot[index], snap.ang[index], is_now).inverse()).normalized()


## The local car stops being predicted: ease from where it was shown.
func _hand_over(snap: Dictionary, index: int) -> void:
	var ahead := _lead(snap, index)
	var xf := _body(index).global_transform
	var off := xf.origin - carry_position(snap.pos[index], snap.lin[index], snap.ang[index], ahead)
	var near := off.length() <= EASE_LIMIT
	_ease_pos[index] = off if near else Vector3.ZERO
	_ease_rot[index] = (xf.basis.get_rotation_quaternion() * carry_rotation(snap.rot[index], snap.ang[index], ahead).inverse()).normalized() \
		if near else Quaternion.IDENTITY


## Moves every host-driven body to where it should be drawn this tick.
func _apply_client_view() -> void:
	if _newest.is_empty():
		return
	_present = _clock.advance(_now_ms()) + ping_ms() / TICK_MS
	_remember_own_car()
	var keep := exp(-TICK_MS / 1000.0 / EASE_SECONDS)
	for index in _ease_pos.size():
		_ease_pos[index] *= keep
		_ease_rot[index] = Quaternion.IDENTITY.slerp(_ease_rot[index], keep)
		var body := _body(index)
		if body == round_node.player and not _riding:
			continue
		var ahead := _lead(_newest, index)
		var lin: Vector3 = _newest.lin[index]
		var ang: Vector3 = _newest.ang[index]
		var pos := carry_position(_newest.pos[index], lin, ang, ahead) + _ease_pos[index]
		var jumped := body.global_position.distance_squared_to(pos) > EASE_LIMIT * EASE_LIMIT
		_set_body(body, pos, (_ease_rot[index] * carry_rotation(_newest.rot[index], ang, ahead)).normalized(), lin, ang)
		if jumped:
			body.reset_physics_interpolation()
	if measure_view:
		var shown := PackedVector3Array()
		for index in _ease_pos.size():
			shown.append(_body(index).global_position)
		_view_log.append([_present, shown])
		if _view_log.size() > 90:
			_view_log.pop_front()


## Compares what was on screen for the snapshot's tick with what it says.
func _measure_view(snap: Dictionary) -> void:
	for i in range(_view_log.size() - 1, -1, -1):
		if _view_log[i][0] > snap.tick:
			continue
		for index in _ease_pos.size():
			if index - _first != round_node.player_id:
				view_error_sum += (_view_log[i][1][index] as Vector3).distance_to(snap.pos[index])
				view_errors += 1
		return


func _on_packet(from_peer: int, kind: int, data: PackedByteArray) -> void:
	if _is_host():
		if kind == Net.Kind.INPUT:
			_host_receive_input(from_peer, data)
	elif from_peer == 1:
		if kind == Net.Kind.SNAPSHOT:
			_client_receive_snapshot(data)
		elif kind == Net.Kind.EVENT:
			_client_receive_event(data)


func _client_receive_event(data: PackedByteArray) -> void:
	if round_node.arcade != null and not data.is_empty() and data[0] == ArcadeRace.EVENT_KIND:
		round_node.arcade.receive(data)
		return
	if data.size() > 2 and data[0] == EVENT_RUTS and data[1] == round_node.round_id:
		if round_node.ruts() != null:
			round_node.ruts().ground.hear_ruts(data.slice(2))
		return
	if data.size() > 2 and data[0] == EVENT_PARTS and data[1] == round_node.round_id:
		_parts.hear(data.slice(2))
		return
	if data.size() == 3 + FLAT_BYTES and data[0] == EVENT_FLAT and data[1] == round_node.round_id:
		if data[2] < round_node.cars.size() and FlatMetal.of(round_node.cars[data[2]]) != null:
			FlatMetal.of(round_node.cars[data[2]]).hear(data.slice(3))
		return
	if data.size() != 3 + 8 * 4 or data[0] != EVENT_IMPACT or data[1] != round_node.round_id:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	buf.seek(2)
	var car_id := buf.get_u8()
	if car_id >= round_node.cars.size():
		return
	var point := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var normal := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var impulse := buf.get_float()
	var damage := buf.get_float()
	if not DamageVisuals.is_hit(point, normal, impulse, damage):
		if not _bad_hit_told:
			_bad_hit_told = true
			push_warning("Host sent an impossible hit for car %d: at %s along %s, impulse %s, damage %s" % [car_id, point, normal, impulse, damage])
		return
	round_node.cars[car_id].impacted.emit(point.limit_length(5.0), normal, impulse, damage)
