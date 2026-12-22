# SPDX-License-Identifier: GPL-3.0-or-later
# Network replication for a hill round (child of the round in HOST/CLIENT).
#
# Host: every SNAPSHOT_INTERVAL ticks sends each client a snapshot:
#   header (round state, that client's last applied input sequence), damage
#   bytes every DAMAGE_EVERY snapshots, then every body via DHSnapshotCodec
#   (truck, trailer, cars in id order). Applies validated client inputs.
#   Impacts are sent reliably so clients can crush their meshes too.
#
# Client: buffers snapshots and shows remote bodies INTERP_MS in the past,
#   extrapolating briefly on loss. The truck and trailer are drawn *ahead*
#   by roughly the interpolation delay plus half the round trip, so the deck
#   you drive onto is about where the host has it. The local car is
#   predicted: it runs real physics locally and is nudged toward the host's
#   state, compared against our own history at the input the host last
#   applied (soft reconciliation, no rollback). While riding the trailer the
#   local car instead follows the host like a remote car: riding is mostly
#   holding still, and this avoids prediction sliding it around the deck.
extends Node

const VERSION := 2
const PHASE_WAITING := 255
const NET_INPUT_DRIVER := preload("res://scripts/net/net_input_driver.gd")
const SNAPSHOT_INTERVAL := 4        # physics ticks -> 30 Hz at 120 Hz
const DAMAGE_EVERY := 10            # snapshots
const INPUT_INTERVAL := 2           # physics ticks -> 60 Hz
const INTERP_MS := 100.0
const MAX_EXTRAPOLATE_MS := 250.0
const SNAP_DISTANCE := 4.0          # m; beyond this the local car is snapped
const SOFT_GAIN := 0.2              # fraction of the error corrected per snapshot
const RIDE_EXIT_SNAPSHOTS := 3
const HISTORY_SIZE := 256
const TICK_MS := 1000.0 / 120.0
const EVENT_IMPACT := 1
const RESET_REPEATS := 6
const RESET_COOLDOWN_MS := 2000

var round_node: Node
var tick := 0

# Client state.
var _buffer: Array = []          # snapshots, oldest first
var _clock_offset := INF         # local msec - server tick time (min-filtered)
var _input_seq := 0
var _history := {}               # seq -> {pos, rot, lin, ang, sent}
var _rtt_ms := 100.0
var _riding := false
var _ride_off_count := 0
var _reset_pending := 0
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
var inputs_received := 0

# Host state.
var _snapshot_count := 0
var _last_reset := {}            # car id -> msec
var _ready_peers := {}           # peers that have sent input (round loaded)


func setup(round_ref: Node) -> void:
	round_node = round_ref
	Net.packet_received.connect(_on_packet)
	if _is_host():
		for i in round_node.cars.size():
			round_node.cars[i].impacted.connect(_on_host_impact.bind(i))


## Host: every client with a car in this round (and still connected) has
## loaded it and started sending input.
func all_clients_ready() -> bool:
	for spec in round_node.car_specs:
		if spec.kind == "human" and spec.peer != 1 and Net.roster.has(spec.peer) and not _ready_peers.has(spec.peer):
			return false
	return true


func request_reset() -> void:
	_reset_pending = RESET_REPEATS


func _is_host() -> bool:
	return round_node.mode == round_node.Mode.HOST


func _physics_process(_delta: float) -> void:
	tick += 1
	if _is_host():
		if tick % SNAPSHOT_INTERVAL == 0:
			_send_snapshots()
	else:
		if tick % INPUT_INTERVAL == 0:
			_send_input()
		_apply_client_view()


# --- Host -------------------------------------------------------------------

func _send_snapshots() -> void:
	_snapshot_count += 1
	var bodies := _encode_bodies()
	var cars: Array = round_node.cars
	var common := StreamPeerBuffer.new()
	common.put_u8(_phase_code())
	common.put_float(round_node.truck_lap_total())
	common.put_u8(1 if round_node.is_finished() else 0)
	common.put_8(round_node.winner())
	common.put_8(round_node.second())
	common.put_u8(cars.size())
	for i in cars.size():
		common.put_u8(clampi(roundi(round_node.hold_progress(i) * 255.0), 0, 255))
		var bits := 0
		bits |= 1 if round_node.is_holding(i) else 0
		bits |= 2 if round_node.is_lapped(i) else 0
		bits |= 4 if cars[i].is_alive() else 0
		bits |= 8 if round_node.rig.trailer.carries(cars[i]) else 0
		common.put_u8(bits)
	var with_damage := _snapshot_count % DAMAGE_EVERY == 0
	common.put_u8(1 if with_damage else 0)
	if with_damage:
		for car in cars:
			common.put_data(car.get_damage_state())
	common.put_data(bodies)
	var tail := common.data_array

	for peer in Net.roster:
		if peer == 1:
			continue
		var header := StreamPeerBuffer.new()
		header.put_u8(VERSION)
		header.put_u32(tick)
		header.put_u16(_last_seq_for(peer) & 0xFFFF)
		var packet := header.data_array
		packet.append_array(tail)
		Net.send_packet(peer, Net.Kind.SNAPSHOT, packet)


## WAITING -> 255, RACING -> 0, COUNTDOWN -> remaining tenths (1-254).
func _phase_code() -> int:
	match round_node.phase:
		round_node.Phase.WAITING:
			return PHASE_WAITING
		round_node.Phase.COUNTDOWN:
			return clampi(ceili(round_node.countdown * 10.0), 1, 254)
	return 0


func _encode_bodies() -> PackedByteArray:
	var bodies: Array = [round_node.rig.truck, round_node.rig.trailer]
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
		extras.append_array([gear, clampi(int(body.get_engine_rpm() / 40.0), 0, 255), 0, 0, 0, 0])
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
	data.put_u8(car_id)
	for v in [local_point, local_normal]:
		data.put_float(v.x)
		data.put_float(v.y)
		data.put_float(v.z)
	data.put_float(impulse)
	data.put_float(damage)
	for peer in Net.roster:
		if peer != 1:
			Net.send_packet(peer, Net.Kind.EVENT, data.data_array, dents)


func _host_receive_input(from_peer: int, data: PackedByteArray) -> void:
	if data.size() != 6:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	var seq := buf.get_u16()
	var throttle := buf.get_u8() / 255.0
	var brake := buf.get_u8() / 255.0
	var steer := clampf(buf.get_8() / 127.0, -1.0, 1.0)
	var flags := buf.get_u8()
	_ready_peers[from_peer] = true
	for i in round_node.cars.size():
		var driver: Node = round_node.cars[i].get_node_or_null("NetInputDriver")
		if driver == null or driver.peer != from_peer:
			continue
		var reset := (flags & 2) != 0 and Time.get_ticks_msec() - int(_last_reset.get(i, -RESET_COOLDOWN_MS)) >= RESET_COOLDOWN_MS
		if reset:
			_last_reset[i] = Time.get_ticks_msec()
		inputs_received += 1
		driver.receive(seq, throttle, brake, steer, (flags & 1) != 0, reset)
		return


# --- Client -----------------------------------------------------------------

func _send_input() -> void:
	var input: PackedFloat32Array = round_node.player.get_driver_input()
	_input_seq = (_input_seq + 1) & 0xFFFF
	var flags := 1 if input[3] > 0.5 else 0
	if _reset_pending > 0:
		flags |= 2
		_reset_pending -= 1
	var buf := StreamPeerBuffer.new()
	buf.put_u16(_input_seq)
	buf.put_u8(clampi(roundi(input[0] * 255.0), 0, 255))
	buf.put_u8(clampi(roundi(input[1] * 255.0), 0, 255))
	buf.put_8(clampi(roundi(input[2] * 127.0), -127, 127))
	buf.put_u8(flags)
	Net.send_packet(1, Net.Kind.INPUT, buf.data_array)
	var car: DHVehicle = round_node.player
	_history[_input_seq] = {
		"pos": car.global_position, "rot": car.global_transform.basis.get_rotation_quaternion(),
		"lin": car.linear_velocity, "ang": car.angular_velocity, "sent": Time.get_ticks_msec(),
	}
	_history.erase((_input_seq - HISTORY_SIZE) & 0xFFFF)


func _client_receive_snapshot(data: PackedByteArray) -> void:
	var snap := _parse_snapshot(data)
	if snap.is_empty():
		return
	snapshots_received += 1
	var now := float(Time.get_ticks_msec())
	var sample: float = now - snap.tick * TICK_MS
	# Min filter with slow upward drift so a one-off fast packet doesn't stick.
	_clock_offset = sample if sample < _clock_offset else _clock_offset + 0.02
	if not _buffer.is_empty() and snap.tick <= _buffer[-1].tick:
		return  # stale or duplicate
	_buffer.append(snap)
	while _buffer.size() > 40:
		_buffer.pop_front()
	_apply_round_state(snap)
	var me: int = round_node.player_id
	best_hold = maxf(best_hold, snap.hold[me])
	if (snap.bits[me] & 1) != 0 and not _was_holding:
		boardings += 1
	_was_holding = (snap.bits[me] & 1) != 0
	_reconcile(snap)


func _parse_snapshot(data: PackedByteArray) -> Dictionary:
	var cars: Array = round_node.cars
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	var min_size := 1 + 4 + 2 + 1 + 4 + 1 + 1 + 1 + 1 + cars.size() * 2 + 1
	if data.size() < min_size or buf.get_u8() != VERSION:
		return {}
	var snap := {"tick": buf.get_u32(), "ack": buf.get_u16(), "phase": buf.get_u8(), "truck_lap": buf.get_float()}
	snap.finished = buf.get_u8() != 0
	snap.winner = buf.get_8()
	snap.second = buf.get_8()
	if buf.get_u8() != cars.size():
		return {}
	var hold := PackedFloat32Array()
	var bits := PackedByteArray()
	for i in cars.size():
		hold.append(buf.get_u8() / 255.0)
		bits.append(buf.get_u8())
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
	if bodies.is_empty() or (bodies.positions as PackedVector3Array).size() != cars.size() + 2:
		return {}
	snap.bodies = bodies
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
	for b in snap.bits:
		holding.append(b & 1)
		lapped.append((b >> 1) & 1)
	rep.holding = holding
	rep.lapped = lapped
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
			car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			car.freeze = true
		return
	if _riding:
		_ride_off_count += 1
		if _ride_off_count < RIDE_EXIT_SNAPSHOTS:
			return
		_riding = false
		car.freeze = false
		_set_body(car, _body_at(snap, me + 2))
		return

	var ack: int = snap.ack
	if ack == _last_ack or not _history.has(ack):
		return
	_last_ack = ack
	var past: Dictionary = _history[ack]
	_rtt_ms = lerpf(_rtt_ms, Time.get_ticks_msec() - past.sent, 0.1)
	var server := _body_at(snap, me + 2)
	var error: Vector3 = server.pos - past.pos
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
	var rot_error: Quaternion = server.rot * (past.rot as Quaternion).inverse()
	var rot_shift := Quaternion.IDENTITY.slerp(rot_error.normalized(), gain).normalized()
	var vel_shift: Vector3 = (server.lin - past.lin) * gain
	var xf := car.global_transform
	xf.origin += shift
	xf.basis = Basis((rot_shift * xf.basis.get_rotation_quaternion()).normalized())
	var rid := car.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, car.linear_velocity + vel_shift)
	# Keep the history consistent with the corrected trajectory, so the
	# same error isn't corrected again by the next snapshots.
	for seq in _history:
		if NET_INPUT_DRIVER.is_newer(seq, ack) or seq == ack:
			var h: Dictionary = _history[seq]
			h.pos += shift
			h.rot = (rot_shift * (h.rot as Quaternion)).normalized()
			h.lin += vel_shift


func _body_at(snap: Dictionary, index: int) -> Dictionary:
	var b: Dictionary = snap.bodies
	var r: PackedFloat32Array = b.rotations
	return {
		"pos": (b.positions as PackedVector3Array)[index],
		"rot": Quaternion(r[index * 4], r[index * 4 + 1], r[index * 4 + 2], r[index * 4 + 3]).normalized(),
		"lin": (b.linear as PackedVector3Array)[index],
		"ang": (b.angular as PackedVector3Array)[index],
		"extra": (b.extras as PackedByteArray).slice(index * 6, index * 6 + 6),
	}


func _set_body(body: DHVehicle, state: Dictionary) -> void:
	var rid := body.get_rid()
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(state.rot), state.pos))
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, state.lin)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, state.ang)


## Moves every host-driven body to where it should be drawn this tick.
func _apply_client_view() -> void:
	if _buffer.is_empty() or _clock_offset == INF:
		return
	var now := float(Time.get_ticks_msec())
	var remote_tick := (now - _clock_offset - INTERP_MS) / TICK_MS
	var rig_tick := (now - _clock_offset + _rtt_ms * 0.5) / TICK_MS
	var bodies: Array = [round_node.rig.truck, round_node.rig.trailer]
	bodies.append_array(round_node.cars)
	for index in bodies.size():
		var body: DHVehicle = bodies[index]
		if body == round_node.player and not _riding:
			continue
		# Riders are drawn on the rig's clock so they sit on the deck.
		var on_rig: bool = index < 2 or (_buffer[-1].bits[index - 2] & 8) != 0
		_place(body, index, rig_tick if on_rig else remote_tick)


func _place(body: DHVehicle, index: int, at_tick: float) -> void:
	var newest: Dictionary = _buffer[-1]
	var state: Dictionary
	if at_tick >= newest.tick:
		state = _body_at(newest, index)
		var ahead := minf((at_tick - newest.tick) * TICK_MS, MAX_EXTRAPOLATE_MS) / 1000.0
		state.pos += state.lin * ahead
		var spin: Vector3 = state.ang * ahead
		if spin.length_squared() > 1e-8:
			state.rot = (Quaternion(spin.normalized(), spin.length()) * state.rot).normalized()
	else:
		var older: Dictionary = _buffer[0]
		var newer: Dictionary = newest
		for i in range(_buffer.size() - 1, 0, -1):
			if _buffer[i - 1].tick <= at_tick:
				older = _buffer[i - 1]
				newer = _buffer[i]
				break
		var a := _body_at(older, index)
		var b := _body_at(newer, index)
		var span := float(newer.tick - older.tick)
		var t := clampf((at_tick - older.tick) / span, 0.0, 1.0) if span > 0.0 else 1.0
		state = {"pos": a.pos.lerp(b.pos, t), "rot": (a.rot as Quaternion).slerp(b.rot, t), "lin": a.lin.lerp(b.lin, t), "ang": a.ang.lerp(b.ang, t)}
	_set_body(body, state)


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
	if data.size() != 2 + 8 * 4 or data[0] != EVENT_IMPACT:
		return
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	buf.get_u8()
	var car_id := buf.get_u8()
	if car_id >= round_node.cars.size():
		return
	var point := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var normal := Vector3(buf.get_float(), buf.get_float(), buf.get_float())
	var impulse := buf.get_float()
	var damage := buf.get_float()
	if not (is_finite(impulse) and is_finite(damage) and point.is_finite() and normal.is_finite()):
		return
	round_node.cars[car_id].impacted.emit(point.limit_length(5.0), normal, impulse, damage)
