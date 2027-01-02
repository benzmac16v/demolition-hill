# SPDX-License-Identifier: GPL-3.0-or-later
# Whether the photorealistic people are put together and move as people do:
# every row of every move the crowd and the crew have is read back as
# person.gdshader reads it, and the joints measured against what a healthy
# adult's reach (the American Academy of Orthopaedic Surgeons' and the CDC's
# normal ranges of motion).
extends "res://tests/test_base.gd"

## As in scripts/photoreal/crowd_poses.py and crowd_twist.py.
enum Bone {
	PELVIS, SPINE_1, SPINE_2, SPINE_3, NECK, HEAD, CLAVICLE_L, UPPER_ARM_L, LOWER_ARM_L, HAND_L, CLAVICLE_R, UPPER_ARM_R, LOWER_ARM_R, HAND_R,
	THIGH_L, CALF_L, FOOT_L, THIGH_R, CALF_R, FOOT_R, CUP, PHONE, UPPER_ARM_TWIST_L, UPPER_ARM_TWIST_R, LOWER_ARM_TWIST_L, LOWER_ARM_TWIST_R, THIGH_TWIST_L, THIGH_TWIST_R
}
## After every bone's own joint a cast is told where the two hands end.
const HAND_END_L := 20
const HAND_END_R := 21
const ARMS := [
	[Bone.UPPER_ARM_L, Bone.LOWER_ARM_L, Bone.HAND_L, Bone.UPPER_ARM_TWIST_L, Bone.LOWER_ARM_TWIST_L, HAND_END_L],
	[Bone.UPPER_ARM_R, Bone.LOWER_ARM_R, Bone.HAND_R, Bone.UPPER_ARM_TWIST_R, Bone.LOWER_ARM_TWIST_R, HAND_END_R]]
const LEGS := [[Bone.THIGH_L, Bone.CALF_L, Bone.FOOT_L], [Bone.THIGH_R, Bone.CALF_R, Bone.FOOT_R]]
## Degrees. An elbow flexes 150 and a knee 135 to 142; a wrist 80 one way and
## 70 the other; a forearm turns 80 to 90 each way from thumb up, which is how
## these were modelled, and the skin of a wrist gives a little more; an upper
## arm turns 70 in and 90 out.
const ELBOW_MOST := 150.0
const KNEE_MOST := 142.0
const WRIST_MOST := 80.0
const FOREARM_MOST := 105.0
const UPPER_ARM_MOST := 100.0
## A neck bends or turns 45 to 80 from straight, a back some 60 all told.
const NECK_MOST := 60.0
const BACK_MOST := 60.0
## Who is looked at: some of the summer cast, thin and stout, men and women.
const PEOPLE: Array[int] = [0, 5, 11, 17, 22, 26]

var _motions: Image
var _crowd := {}
var _joints: Array[PackedVector3Array] = []
var _rows := 0


func _load_motions() -> void:
	if _motions != null:
		return
	_motions = load(PhotorealCrowd.FOLDER + "moves_summer.res")
	_crowd = PhotorealCrowd.told(0)
	_rows = PhotorealCrowd.rows_of(_crowd)
	for person: Dictionary in _crowd.people:
		var joints := PackedVector3Array()
		for at: Array in person.joints:
			joints.append(Vector3(at[0], at[1], at[2]))
		_joints.append(joints)


## How a bone is turned in a row of someone's moves.
func _turn(person: int, bone: int, row: int) -> Quaternion:
	var dot := _motions.get_pixel((person % PhotorealCrowd.ABREAST * int(_crowd.bones) + bone) * 2, person / PhotorealCrowd.ABREAST * _rows + row)
	return Quaternion(dot.r, dot.g, dot.b, dot.a).normalized()


## Where that puts a point of the body as it was modelled.
func _put(person: int, bone: int, row: int, point: Vector3) -> Vector3:
	var dot := _motions.get_pixel((person % PhotorealCrowd.ABREAST * int(_crowd.bones) + bone) * 2 + 1, person / PhotorealCrowd.ABREAST * _rows + row)
	return _turn(person, bone, row) * point + Vector3(dot.r, dot.g, dot.b)


## Degrees a turn is about `axis`, either way, and degrees it swings `axis` aside.
static func _about_and_aside(turn: Quaternion, axis: Vector3) -> Vector2:
	var along := Vector3(turn.x, turn.y, turn.z).dot(axis)
	if absf(along) + absf(turn.w) < 1e-6:
		# Half a turn about something across it.
		return Vector2(0.0, 180.0)
	var about := Quaternion(axis.x * along, axis.y * along, axis.z * along, turn.w).normalized()
	var aside := turn * about.inverse()
	return Vector2(rad_to_deg(2.0 * atan2(absf(along), absf(turn.w))), rad_to_deg(2.0 * acos(clampf(absf(aside.w), 0.0, 1.0))))


## Degrees a joint is bent: between the limb above it and the limb below.
func _bent(person: int, row: int, above: int, below: int, end: int) -> float:
	var joints := _joints[person]
	var upper := _turn(person, above, row) * (joints[below] - joints[above])
	var lower := _turn(person, below, row) * (joints[end] - joints[below])
	return rad_to_deg(upper.angle_to(lower))


func _every_row() -> Array:
	var rows := []
	for move: Dictionary in _crowd.moves:
		for row in range(int(move.first), int(move.first + move.rows)):
			rows.append([move.name, row])
	return rows


func test_crowd_moves_every_row_elbows_and_knees_bend_as_far_as_a_persons() -> void:
	# Arrange
	_load_motions()
	var most := Vector2.ZERO
	var where := ""

	# Act
	for person in PEOPLE:
		for at: Array in _every_row():
			for arm: Array in ARMS:
				var elbow := _bent(person, at[1], arm[0], arm[1], arm[2])
				if elbow > most.x:
					most.x = elbow
					where = at[0]
			for leg: Array in LEGS:
				most.y = maxf(most.y, _bent(person, at[1], leg[0], leg[1], leg[2]))

	# Assert
	assert_true(most.x <= ELBOW_MOST, "an elbow is bent %.0f degrees in %s" % [most.x, where])
	assert_true(most.y <= KNEE_MOST, "a knee is bent %.0f degrees" % most.y)
	assert_true(most.x > 90.0 and most.y > 80.0, "nobody bends an arm or a leg: %s" % most)


func test_crowd_moves_every_row_wrists_and_forearms_stay_within_reach() -> void:
	# Arrange
	_load_motions()
	var most := Vector2.ZERO
	var where := ["", ""]

	# Act: the hand from the elbow end of its forearm.
	for person in PEOPLE:
		var joints := _joints[person]
		for at: Array in _every_row():
			for arm: Array in ARMS:
				var axis := (joints[arm[2]] - joints[arm[1]]).normalized()
				var hand := _turn(person, arm[1], at[1]).inverse() * _turn(person, arm[2], at[1])
				var turned := _about_and_aside(hand, axis).x
				if turned > most.x:
					most.x = turned
					where[0] = at[0]
				# The wrist, between where the forearm points and where the hand does.
				var bent := _bent(person, at[1], arm[1], arm[2], arm[5])
				if bent > most.y:
					most.y = bent
					where[1] = at[0]

	# Assert
	assert_true(most.x <= FOREARM_MOST, "a forearm is turned %.0f degrees in %s" % [most.x, where[0]])
	assert_true(most.y <= WRIST_MOST, "a wrist is bent %.0f degrees in %s" % [most.y, where[1]])


func test_crowd_moves_every_row_twist_bones_turn_about_their_limb_and_nothing_else() -> void:
	# Arrange
	_load_motions()
	var aside := 0.0
	var upper_most := 0.0
	var shared := Vector2(INF, -INF)

	# Act
	for person in PEOPLE:
		var joints := _joints[person]
		for at: Array in _every_row():
			for arm: Array in ARMS:
				var fore := (joints[arm[2]] - joints[arm[1]]).normalized()
				var wrist_end := _about_and_aside(_turn(person, arm[1], at[1]).inverse() * _turn(person, arm[4], at[1]), fore)
				var hand := _about_and_aside(_turn(person, arm[1], at[1]).inverse() * _turn(person, arm[2], at[1]), fore)
				var upper := _about_and_aside(_turn(person, arm[3], at[1]).inverse() * _turn(person, arm[0], at[1]), (joints[arm[1]] - joints[arm[0]]).normalized())
				aside = maxf(aside, maxf(wrist_end.y, upper.y))
				upper_most = maxf(upper_most, upper.x)
				if hand.x > 20.0:
					shared = Vector2(minf(shared.x, wrist_end.x / hand.x), maxf(shared.y, wrist_end.x / hand.x))

	# Assert: a wrung wrist or a broken arm is what these bones are there to stop.
	assert_true(aside < 1.5, "a twist bone is %.1f degrees out of line with its limb" % aside)
	assert_true(upper_most <= UPPER_ARM_MOST, "an upper arm is turned %.0f degrees" % upper_most)
	assert_true(shared.x > 0.7 and shared.y < 0.9, "the wrist end goes %.2f to %.2f of the way with the hand" % [shared.x, shared.y])


func test_crowd_moves_every_row_necks_and_backs_bend_as_far_as_a_persons() -> void:
	# Arrange
	_load_motions()
	var most := Vector2.ZERO

	# Act
	for person in PEOPLE:
		for at: Array in _every_row():
			var chest := _turn(person, Bone.SPINE_3, at[1])
			most.x = maxf(most.x, rad_to_deg((chest.inverse() * _turn(person, Bone.HEAD, at[1])).get_angle()))
			most.y = maxf(most.y, rad_to_deg((_turn(person, Bone.PELVIS, at[1]).inverse() * chest).get_angle()))

	# Assert
	assert_true(most.x <= NECK_MOST, "a neck is bent %.0f degrees" % most.x)
	assert_true(most.y <= BACK_MOST, "a back is bent %.0f degrees" % most.y)


func test_crowd_moves_every_row_no_bone_is_turned_inside_out_or_lost() -> void:
	# Arrange
	_load_motions()
	var worst := 0.0
	var size := Vector2(INF, -INF)

	# Act: every bone's quaternion as it's written, and the size of its skin.
	for person in PEOPLE:
		var x := person % PhotorealCrowd.ABREAST * int(_crowd.bones) * 2
		var top := person / PhotorealCrowd.ABREAST * _rows
		for row in _rows:
			for bone in int(_crowd.bones):
				var dot := _motions.get_pixel(x + bone * 2, top + row)
				worst = maxf(worst, absf(Quaternion(dot.r, dot.g, dot.b, dot.a).length() - 1.0))
				if bone != Bone.CUP and bone != Bone.PHONE:
					var place := _motions.get_pixel(x + bone * 2 + 1, top + row)
					size = Vector2(minf(size.x, place.a), maxf(size.y, place.a))

	# Assert
	assert_true(worst < 0.01, "a turn is %.3f off a whole one" % worst)
	assert_true(size == Vector2.ONE, "a bone's skin is %s of its size" % size)


func test_crowd_standing_loops_feet_stay_where_they_stand() -> void:
	# Arrange
	_load_motions()
	var slid := 0.0
	var where := ""

	# Act
	for person in PEOPLE:
		for move: Dictionary in _crowd.moves:
			if move.kind != "loop" or String(move.name).begins_with("sit"):
				continue
			for foot: int in [Bone.FOOT_L, Bone.FOOT_R]:
				var first := _put(person, foot, int(move.first), _joints[person][foot])
				for row in range(int(move.first), int(move.first + move.rows)):
					var off := _put(person, foot, row, _joints[person][foot]).distance_to(first)
					if off > slid:
						slid = off
						where = move.name

	# Assert
	assert_true(slid < 0.005, "a foot slides %.0f mm in %s" % [slid * 1000.0, where])


func test_crowd_stand_loop_weight_goes_from_one_foot_to_the_other() -> void:
	# Arrange
	_load_motions()
	var move: Dictionary = PhotorealCrowd.moves()["stand"]

	for person in PEOPLE:
		# Act
		var across := Vector2(INF, -INF)
		var fastest := 0.0
		var before := Vector3.INF
		for row in range(int(move.first), int(move.first + move.rows)):
			var hips := _put(person, Bone.PELVIS, row, _joints[person][Bone.PELVIS])
			across = Vector2(minf(across.x, hips.x), maxf(across.y, hips.x))
			if before.is_finite():
				fastest = maxf(fastest, hips.distance_to(before) / (move.seconds / (move.rows - 1.0)))
			before = hips

		# Assert: over on to a leg and back, and in no hurry.
		assert_true(across.y - across.x > 0.03 and across.y - across.x < 0.09, "person %d's hips go %.0f mm from side to side" % [person, (across.y - across.x) * 1000.0])
		assert_true(fastest < 0.12, "person %d's hips go %.2f m/s" % [person, fastest])


func test_crowd_sitting_loop_breathes_twelve_to_eighteen_times_a_minute() -> void:
	# Arrange
	_load_motions()
	var move: Dictionary = PhotorealCrowd.moves()["sit_lap"]

	for person in PEOPLE:
		# Act: a shoulder comes up with every breath in.
		var raised := PackedFloat32Array()
		for row in range(int(move.first), int(move.first + move.rows) - 1):
			raised.append((_turn(person, Bone.SPINE_3, row).inverse() * _turn(person, Bone.CLAVICLE_L, row)).get_angle())
		var breaths := 0
		for i in raised.size():
			var last := raised[posmod(i - 1, raised.size())]
			var next := raised[(i + 1) % raised.size()]
			breaths += int(raised[i] > last and raised[i] >= next)
		var a_minute: float = breaths * 60.0 / move.seconds

		# Assert
		assert_true(a_minute >= 12.0 and a_minute <= 18.0, "person %d breathes %.1f times a minute" % [person, a_minute])


func test_crowd_same_loop_two_people_sway_each_their_own_way() -> void:
	# Arrange
	_load_motions()
	var move: Dictionary = PhotorealCrowd.moves()["stand"]
	var sways: Array[PackedFloat32Array] = []

	# Act: where the hips are across, about their own middle.
	for person in PEOPLE:
		var sway := PackedFloat32Array()
		var middle := 0.0
		for row in range(int(move.first), int(move.first + move.rows) - 1):
			sway.append(_put(person, Bone.PELVIS, row, _joints[person][Bone.PELVIS]).x)
			middle += sway[-1] / (move.rows - 1.0)
		for i in sway.size():
			sway[i] -= middle
		sways.append(sway)

	# Assert: no two go the same way at the same time all through the loop.
	for a in sways.size():
		for b in range(a + 1, sways.size()):
			var alike := 0.0
			var sizes := Vector2.ZERO
			for i in sways[a].size():
				alike += sways[a][i] * sways[b][i]
				sizes += Vector2(sways[a][i] * sways[a][i], sways[b][i] * sways[b][i])
			assert_true(absf(alike) / sqrt(sizes.x * sizes.y) < 0.9, "people %d and %d sway in step" % [PEOPLE[a], PEOPLE[b]])


func test_people_meshes_limbs_are_shared_with_their_twist_bones() -> void:
	for which in PhotorealCrowd.CASTS.size():
		var bones: int = PhotorealCrowd.told(which).bones
		for one in PhotorealCrowd.cast(which):
			for mesh: Mesh in one.meshes:
				# Arrange
				var arrays := mesh.surface_get_arrays(0)
				var packed: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
				var shares: PackedColorArray = arrays[Mesh.ARRAY_COLOR]

				# Act
				var twisted := 0
				var highest := 0
				var least := INF
				for i in packed.size():
					var pair := (packed[i] * 1024.0).floor()
					for bone: int in [int(pair.x) % 32, int(pair.x) / 32, int(pair.y) % 32, int(pair.y) / 32]:
						highest = maxi(highest, bone)
						twisted += int(bone >= Bone.UPPER_ARM_TWIST_L)
					least = minf(least, shares[i].r + shares[i].g + shares[i].b + shares[i].a)

				# Assert
				assert_true(highest < bones, "person %d hangs on bone %d of %d" % [one.number, highest, bones])
				assert_true(twisted > packed.size() / 20, "person %d has %d corners of %d on a twist bone" % [one.number, twisted, packed.size()])
				assert_true(least > 0.98, "a corner of person %d is %.2f on its bones" % [one.number, least])
