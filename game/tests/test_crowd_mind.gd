# SPDX-License-Identifier: GPL-3.0-or-later
# How the photorealistic crowd moves. The poses are worked out here as
# person.gdshader does, from the same two textures, a sixtieth of a second at a
# time: nobody may jump, shrink or move in step.
extends "res://tests/test_base.gd"

const TICK := 1.0 / 60.0
## As in crowd_poses.py.
enum Bone { HEAD = 5, UPPER_ARM = 11, LOWER_ARM = 12, HAND = 13, THIGH = 17, CALF = 18, FOOT = 19 }
const LIMBS := [[Bone.UPPER_ARM, Bone.LOWER_ARM], [Bone.LOWER_ARM, Bone.HAND], [Bone.THIGH, Bone.CALF], [Bone.CALF, Bone.FOOT]]
## Metres a second: a fist thrown up, someone jumping to their feet.
const HAND_FASTEST := 5.5
const HEAD_FASTEST := 2.6

var _motions: Image
var _joints: Array[PackedVector3Array] = []
var _bones := 0
var _rows := 0


func _load_motions() -> void:
	if _motions != null:
		return
	_motions = load(PhotorealCrowd.FOLDER + "moves_summer.res")
	var crowd := PhotorealCrowd.told(0)
	_bones = crowd.bones
	_rows = PhotorealCrowd.rows_of(crowd)
	for person: Dictionary in crowd.people:
		var joints := PackedVector3Array()
		for at: Array in person.joints:
			joints.append(Vector3(at[0], at[1], at[2]))
		_joints.append(joints)


## A bone in a row of someone's moves, as the card reads it between two rows:
## a quaternion and then a place (crowd_poses.py's Body.packed).
func _bone(person: int, bone: int, row: float) -> Transform3D:
	var x := (person % PhotorealCrowd.ABREAST * _bones + bone) * 2
	var top := person / PhotorealCrowd.ABREAST * _rows
	var first := int(row)
	var dots: Array[Color] = []
	for i in 2:
		var a := _motions.get_pixel(x + i, top + first)
		dots.append(a if row == first else a.lerp(_motions.get_pixel(x + i, top + first + 1), row - first))
	return Transform3D(Basis(Quaternion(dots[0].r, dots[0].g, dots[0].b, dots[0].a).normalized()), Vector3(dots[1].r, dots[1].g, dots[1].b))


## Two of them mixed as person.gdshader's pose_of does.
static func _mixed(a: Transform3D, b: Transform3D, share: float) -> Transform3D:
	var from := a.basis.get_rotation_quaternion()
	var to := b.basis.get_rotation_quaternion()
	if from.dot(to) < 0.0:
		to = -to
	var turn := Quaternion(lerpf(from.x, to.x, share), lerpf(from.y, to.y, share), lerpf(from.z, to.z, share), lerpf(from.w, to.w, share)).normalized()
	return Transform3D(Basis(turn), a.origin.lerp(b.origin, share))


## Which row a move is at, as through() in crowd_common.gdshaderinc.
static func _row(move: Color, time: float) -> float:
	var gone := _since(time, move.b) * absf(move.a)
	return lerpf(move.r, move.g, fposmod(gone, 1.0) if move.a < 0.0 else clampf(gone, 0.0, 1.0))


static func _since(time: float, then: float) -> float:
	var over := ShaderClock.rollover()
	return fposmod(time - then + over * 0.5, over) - over * 0.5


## Where a bone of somebody with a mind is now.
func _bone_now(one: CrowdMind.Someone, person: int, bone: int, time: float) -> Transform3D:
	var change := CrowdMind._image.get_pixel(2, one.row)
	var over := smoothstep(0.0, maxf(change.g, 0.0001), _since(time, change.r))
	var now := _bone(person, bone, _row(CrowdMind._image.get_pixel(0, one.row), time)) if over < 1.0 else Transform3D.IDENTITY
	var next := _bone(person, bone, _row(CrowdMind._image.get_pixel(1, one.row), time)) if over > 0.0 else Transform3D.IDENTITY
	return now if over <= 0.0 else next if over >= 1.0 else _mixed(now, next, over)


## The shortest any limb gets, as a share of what it is.
func _shortest(person: int, bones: Callable) -> float:
	var least := 1.0
	for limb: Array in LIMBS:
		var held: Transform3D = bones.call(limb[0])
		var from := _joints[person][limb[0]]
		var to := _joints[person][limb[1]]
		least = minf(least, (held * to).distance_to(held * from) / to.distance_to(from))
	return least


func _mind_of(count: int, stands := false, time := 0.0) -> CrowdMind:
	var mind := CrowdMind.new(PhotorealCrowd.moves(), 7)
	for i in count:
		mind.add(Vector3(i * 0.62, 1.0, 0.0), stands, time)
	spawn(mind)
	mind.process_mode = Node.PROCESS_MODE_DISABLED
	return mind


func test_moves_from_row_to_row_nobody_jumps_or_shrinks() -> void:
	_load_motions()
	for person in [0, 9, 20]:
		for title: String in PhotorealCrowd.moves():
			var move: Dictionary = PhotorealCrowd.moves()[title]
			var seconds: float = move.seconds / (move.rows - 1.0)
			var hand := Vector3.INF
			var head := Vector3.INF
			var shortest := 1.0
			for row in range(int(move.first), int(move.first + move.rows) - 1):
				var hand_now := _bone(person, Bone.HAND, row) * _joints[person][Bone.HAND]
				var head_now := _bone(person, Bone.HEAD, row) * _joints[person][Bone.HEAD]
				if hand.is_finite():
					assert_true(hand.distance_to(hand_now) < HAND_FASTEST * seconds and head.distance_to(head_now) < HEAD_FASTEST * seconds, "person %d jumps in %s" % [person, title])
				hand = hand_now
				head = head_now
				shortest = minf(shortest, _shortest(person, func(bone: int) -> Transform3D: return _bone(person, bone, row + 0.5)))
			assert_true(shortest > 0.97, "person %d has a limb of %.2f its length in %s" % [person, shortest, title])


func test_moves_begin_and_end_where_the_next_ones_start() -> void:
	_load_motions()
	var moves := PhotorealCrowd.moves()
	var mind := CrowdMind.new(moves)
	for title: String in moves:
		if moves[title].kind == "loop":
			continue
		var step := CrowdMind.Step.new()
		step.title = title
		var after: String = mind._leads_to(step)
		step.backward = true
		var before: String = mind._leads_to(step)
		for person in [3, 12]:
			for bone in [Bone.HEAD, Bone.HAND, Bone.FOOT]:
				var joint := _joints[person][bone]
				var first: float = moves[title].first
				var starts := (_bone(person, bone, first) * joint).distance_to(_bone(person, bone, moves[before].first) * joint)
				var ends := (_bone(person, bone, first + moves[title].rows - 1.0) * joint).distance_to(_bone(person, bone, moves[after].first) * joint)
				assert_true(starts < 0.012 and ends < 0.012, "%s: bone %d is %.3f m off at the start, %.3f at the end" % [title, bone, starts, ends])
	mind.free()


func test_react_nobody_jumps_or_shrinks_on_the_way_up_or_down() -> void:
	# Arrange: near the hour, when TIME starts again.
	_load_motions()
	var time := ShaderClock.rollover() - 9.0
	var mind := _mind_of(24, false, time)
	var hands: Array[Vector3] = []
	var heads: Array[Vector3] = []
	hands.resize(24)
	heads.resize(24)
	var shortest := 1.0
	var fastest := Vector2.ZERO

	# Act
	for tick in 20 * 60:
		time += TICK
		if tick == 120:
			mind.react(1.0, Vector3(4.0, 0.0, -6.0), time)
		mind.step(time)
		for i in 24:
			var one := mind.people[i]
			var hand := _bone_now(one, i, Bone.HAND, time) * _joints[i][Bone.HAND]
			var head := _bone_now(one, i, Bone.HEAD, time) * _joints[i][Bone.HEAD]
			if tick > 0:
				fastest = fastest.max(Vector2(hand.distance_to(hands[i]), head.distance_to(heads[i])) / TICK)
			hands[i] = hand
			heads[i] = head
			if tick % 3 == 0:
				shortest = minf(shortest, _shortest(i, func(bone: int) -> Transform3D: return _bone_now(one, i, bone, time)))

	# Assert
	assert_true(fastest.x < HAND_FASTEST * 1.3, "a hand went %.1f m/s" % fastest.x)
	assert_true(fastest.y < HEAD_FASTEST * 1.3, "a head went %.1f m/s" % fastest.y)
	assert_true(shortest > 0.95, "a limb shrank to %.2f of its length" % shortest)


func test_react_spreads_and_dies_down_and_not_everyone_joins() -> void:
	# Arrange
	var mind := _mind_of(90)
	var starts: Array[float] = []
	starts.resize(90)
	starts.fill(INF)
	var most := 0

	# Act: at the left end, after two seconds.
	var busy := 0
	for tick in 40 * 60:
		var time := tick * TICK
		if tick == 120:
			mind.react(0.8, Vector3(0.0, 0.0, -6.0), time)
		mind.step(time)
		busy = 0
		for i in 90:
			var one := mind.people[i]
			var cheers := CrowdMind.is_cheer(one.now.title.get_slice(">", 1)) or one.now.title.ends_with(">stand")
			busy += int(cheers)
			if cheers and starts[i] == INF:
				starts[i] = one.now.start - 2.0
		most = maxi(most, busy)

	# Assert
	var joined := starts.filter(func(at: float) -> bool: return at < 8.0)
	assert_true(joined.size() > 25 and joined.size() < 75, "%d of 90 took part" % joined.size())
	assert_true(joined.min() > 0.1 and joined.max() - joined.min() > 1.0, "they start from %.2f to %.2f s" % [joined.min(), joined.max()])
	var near: float = joined.reduce(func(sum: float, at: float) -> float: return sum + at, 0.0) / joined.size()
	assert_true(near > 0.4, "up within %.2f s on average" % near)
	assert_true(most > 12 and busy < 6, "%d at the height of it, %d half a minute on" % [most, busy])


func test_react_wreck_rouses_those_who_just_cheered_at_a_knock_and_a_knock_does_not() -> void:
	# Arrange
	var roused := {}

	for strength: float in [0.5, 1.0]:
		var mind := _mind_of(200)
		mind.react(0.5, Vector3(60.0, 0.0, -6.0), 1.0)
		for tick in 120:
			mind.step(1.0 + tick * TICK)
		var busy := mind.people.filter(func(one: CrowdMind.Someone) -> bool: return one.calm_until > 3.0)
		var until := busy.map(func(one: CrowdMind.Someone) -> float: return one.calm_until)

		# Act
		mind.react(strength, Vector3(60.0, 0.0, -6.0), 3.0)
		for tick in 30:
			mind.step(3.0 + tick * TICK)
		roused[strength] = range(busy.size()).filter(func(i: int) -> bool: return busy[i].calm_until != until[i]).size()
		assert_true(busy.size() > 20, "only %d cheered at the knock" % busy.size())

	# Assert
	assert_true(roused[0.5] == 0, "%d got up twice for the same kind of knock" % roused[0.5])
	assert_true(roused[1.0] > 10, "only %d had eyes for the wreck" % roused[1.0])


func test_step_calm_crowd_is_mostly_still_and_out_of_step() -> void:
	# Arrange
	var mind := _mind_of(200)
	var still := 0
	var seen := 0
	var together := 0

	# Act
	for tick in 60 * 20:
		mind.step(tick * TICK)
		if tick % 30 == 0:
			for i in 200:
				var one := mind.people[i]
				still += int(one.now.is_loop())
				seen += 1
				if i > 0 and absf(one.next.start - mind.people[i - 1].next.start) < 0.1:
					together += 1

	# Assert
	var share := still / float(seen)
	assert_true(share > 0.7 and share < 0.97, "%.0f%% of them sit still" % (share * 100.0))
	assert_true(together / float(seen) < 0.04, "%.1f%% move with their neighbour" % (together * 100.0 / seen))


func test_idle_loops_are_small() -> void:
	_load_motions()
	for title: String in PhotorealCrowd.moves():
		var move: Dictionary = PhotorealCrowd.moves()[title]
		if move.kind != "loop" or CrowdMind.is_cheer(title):
			continue
		for bone in [Bone.HEAD, Bone.HAND]:
			var box := AABB(_bone(5, bone, move.first) * _joints[5][bone], Vector3.ZERO)
			for row in range(int(move.first), int(move.first + move.rows), 2):
				box = box.expand(_bone(5, bone, row) * _joints[5][bone])
			assert_true(box.size.length() < 0.07, "%s: bone %d wanders %.2f m" % [title, bone, box.size.length()])


func test_wake_same_person_same_mind_near_and_far() -> void:
	# Arrange
	var seats: Array[Transform3D] = []
	var along := PackedFloat32Array()
	for i in 40:
		seats.append(Transform3D(Basis.IDENTITY, Vector3(i * 0.62, 1.0, 0.0)))
		along.append(i * 0.62)
	var places: Dictionary = PhotorealCrowd.seating(seats, along).places

	# Act
	PhotorealCrowd._wake(spawn(Node3D.new()), places)

	# Assert: whoever is at a place has one row, whatever they're drawn as.
	var near := {}
	for here: Array in places.values():
		for one: Array in here:
			near[one[0].origin] = floori(one[1].r)
	var far := {}
	for here: Array in PhotorealCrowd._far_places(places).values():
		for one: Array in here:
			far[one[0].origin] = floori(one[1].r)
	assert_true(near.size() > 8 and near == far, "people change their minds with distance")
	var rows := {}
	for row: int in near.values():
		rows[row] = true
	assert_true(rows.size() == near.size() and not rows.has(0), "%d people share %d minds" % [near.size(), rows.size()])
	for material: ShaderMaterial in [PhotorealCrowd.people()[0].material, PhotorealCrowd.far_material(0)]:
		assert_true(material.get_shader_parameter("minds") == CrowdMind.texture(), "near and far read different minds")


func test_add_over_the_last_row_starts_again_after_the_mindless_one() -> void:
	var mind := CrowdMind.new(PhotorealCrowd.moves())
	var before := CrowdMind._taken
	CrowdMind._taken = CrowdMind.ROOM - 1
	assert_true(mind.add(Vector3.ZERO, false, 0.0) == CrowdMind.ROOM - 1, "the last row stays empty")
	assert_true(mind.add(Vector3.ZERO, false, 0.0) == 1, "nobody may have row 0")
	CrowdMind._taken = before
	mind.free()


func test_spectators_react_reaches_the_stand_with_where_it_was() -> void:
	# Arrange
	var before := PhotorealCrowd._stand
	var mind := _mind_of(3)
	PhotorealCrowd._stand = mind

	# Act
	Spectators.react(0.7, Vector3(3.0, 0.0, -8.0))
	Spectators.set_excitement(0.4)

	# Assert
	assert_true(mind._news.size() == 1 and mind._news[0][0] == 0.7 and mind._news[0][1] == Vector3(3.0, 0.0, -8.0), "the stand heard %s" % [mind._news])
	assert_almost(mind.tension, 0.4, "tension", 0.001)
	PhotorealCrowd._stand = before
	Spectators.set_excitement(0.0)


func test_shader_clock_adds_up_each_frame_drawn_once() -> void:
	# Arrange: started twice, by mistake.
	ShaderClock.start()
	ShaderClock.start()
	var frame := tree.root.get_process_delta_time()
	var before := ShaderClock.now()

	# Act
	for i in 3:
		RenderingServer.frame_pre_draw.emit()

	# Assert
	assert_almost(ShaderClock.now() - before, frame * 3.0, "three frames", 0.0001)


func test_shader_clock_told_what_time_is_follows_it() -> void:
	# Arrange
	var before := ShaderClock.now()
	var painted := PackedByteArray()
	painted.resize(8)
	painted.encode_half(0, 3.0)
	painted.encode_half(2, 17.0)
	painted.encode_half(4, 0.25)

	# Act
	var told := ShaderClock.read(painted)
	ShaderClock.set_right(before + 1.625, before)

	# Assert
	assert_almost(told, 209.25, "read off the picture", 0.001)
	assert_almost(ShaderClock.now() - before, 1.625, "behind by a long frame", 0.0001)


func test_shader_clock_time_rolled_over_goes_on() -> void:
	# Arrange: TIME began again, this didn't.
	var before := ShaderClock.now()

	# Act
	ShaderClock.set_right(fposmod(before + 0.5, ShaderClock.rollover()), before + ShaderClock.rollover())

	# Assert
	assert_almost(ShaderClock.now() - before, 0.5, "jumped", 0.0001)
