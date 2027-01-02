# SPDX-License-Identifier: GPL-3.0-or-later
# A driver's left arm, out of the window with a finger up. The driver's own is
# part of the figure at the wheel; while this one shows, the figure's shader
# tucks that away. Three bones (upper arm, forearm, hand) put where joints()
# says: made only for drivers who get that far, and hidden the rest of the time.
# Everything's in the seat's space: origin at the hips, nose -Z, left -X.
class_name WindowArm
extends Skeleton3D

## Nobody can tell which finger it is from here.
const FAR := 70.0
## The pose it's built in, as in scripts/photoreal/build-window-arm.py.
const UPPER := Vector3(-0.84, 0.50, -0.19)
const FORE := Vector3(-0.75, 0.66, 0.0)
const HAND := Vector3(-0.20, 0.97, -0.06)
const PALM := Vector3(0.95, 0.0, 0.3)
## The hand at the wheel, where it starts from.
const HAND_AT_WHEEL := Vector3(0.3, 0.1, -1.0)
## How far round from straight out to the left the arm and the hand can turn to
## whoever it's for, degrees. Somebody on the right gets it over the roof.
const ARM_TURNS := 65.0
const HAND_TURNS := 105.0
## The door's top: how far above it the arm goes over.
const OVER_SILL := 0.06
enum { BODY, UPPER_ARM, FOREARM, HAND_BONE }

## {shoulder, elbow, wrist, hand, palm} as it's built, and {grip, bent}: wrist
## and elbow with the hand at the wheel.
var built := {}
## {sill: height of the door's top, side: how far to the left its outside is}.
var window := {}
var figure: MeshInstance3D


## `data` is a mesh's arrays with, in UV2.x, what each vertex goes with: 0 the
## body to 3 the hand, and between two whole numbers both.
## `uv2` is what's there instead once it's made.
static func rigged(data: Array, uv2 = null) -> ArrayMesh:
	var arrays := data.duplicate()
	var goes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for at in goes:
		var low := clampi(floori(at.x), BODY, FOREARM)
		var share := clampf(at.x - low, 0.0, 1.0)
		bones.append_array([low, low + 1, 0, 0])
		weights.append_array([1.0 - share, share, 0.0, 0.0])
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func make(mesh: ArrayMesh, material: Material, joints_built: Dictionary, opening: Dictionary) -> WindowArm:
	var arm := WindowArm.new()
	arm.name = "WindowArm"
	arm.built = joints_built
	arm.window = opening
	for bone in ["Body", "UpperArm", "Forearm", "Hand"]:
		arm.add_bone(bone)
	arm.figure = MeshInstance3D.new()
	arm.figure.name = "Arm"
	arm.figure.mesh = mesh
	arm.figure.material_override = material
	arm.figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arm.figure.visibility_range_end = FAR
	arm.figure.custom_aabb = AABB(Vector3(-1.3, 0.0, -0.9), Vector3(1.5, 1.4, 1.5))
	arm.figure.set_meta(RayScene.FINER, true)
	arm.add_child(arm.figure)
	arm.figure.skeleton = ^".."
	arm.visible = false
	return arm


## The window next to a driver, from the cab's layout (CabInterior.plan). Empty
## for a seat that isn't in one.
static func window_of(layout: Dictionary) -> Dictionary:
	if not layout.has("deck"):
		return {}
	return {"sill": layout.deck - layout.hip.y, "side": layout.get("half", 0.72) + 0.12 + layout.hip.x}


func reach(toward: Vector3, amount: float) -> void:
	visible = amount > 0.0
	if not visible:
		return
	var at := joints(built, window, toward, amount)
	var was_hinge := _hinge(built)
	var hinge := _hinge(at)
	_put(UPPER_ARM, built.shoulder, _frame(built.elbow - built.shoulder, was_hinge), at.shoulder, _frame(at.elbow - at.shoulder, hinge))
	_put(FOREARM, built.elbow, _frame(built.wrist - built.elbow, was_hinge), at.elbow, _frame(at.wrist - at.elbow, hinge))
	_put(HAND_BONE, built.wrist, _frame(built.hand, built.palm), at.wrist, _frame(at.hand, at.palm))


func _put(bone: int, from: Vector3, frame_was: Basis, to: Vector3, frame_now: Basis) -> void:
	var turned := frame_now * frame_was.transposed()
	set_bone_pose(bone, Transform3D(turned, to - turned * from))


## What the elbow turns about. An arm that's nearly straight has none to speak
## of: then as if it bent upwards, or it'd roll about at the least movement.
static func _hinge(at: Dictionary) -> Vector3:
	return (at.elbow - at.shoulder).cross((at.wrist - at.elbow).normalized() + Vector3.UP * 0.4)


static func _frame(along: Vector3, other: Vector3) -> Basis:
	var x := along.normalized()
	var y := (other - x * other.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


## Where shoulder, elbow and wrist are and which way the hand and its palm
## point, `amount` of the way from the wheel to `toward`.
static func joints(as_built: Dictionary, opening: Dictionary, toward: Vector3, amount: float) -> Dictionary:
	var shoulder: Vector3 = as_built.shoulder
	var upper: float = as_built.shoulder.distance_to(as_built.elbow)
	var fore: float = as_built.elbow.distance_to(as_built.wrist)
	var lean := _turned(toward, ARM_TURNS)
	var side: float = -opening.side
	# The elbow rests on the door, or as near as it gets.
	var over := Vector3(side, maxf(opening.sill + OVER_SILL, shoulder.y - 0.05), shoulder.z - 0.1 + lean.z * 0.14)
	var elbow := shoulder + (over - shoulder).normalized() * upper
	elbow.y = maxf(elbow.y, opening.sill + OVER_SILL)
	# Well outside, to be seen from behind and not go through the roof.
	var way := Vector3(minf(lean.x * 0.9, -0.65), 0.8, lean.z * 0.5).normalized()
	way.x = minf(way.x, clampf((side - 0.1 - elbow.x) / fore, -0.9, 0.0))
	var wrist := elbow + way.normalized() * fore
	var hand := (Vector3.UP + way * 0.15).normalized()
	var palm := -_turned(toward, HAND_TURNS)
	# In between, up over the door first and then out.
	var above := Vector3(shoulder.x - 0.05, maxf(opening.sill, shoulder.y) + 0.14, shoulder.z - 0.27)
	var grip: Vector3 = as_built.grip
	var wrist_now := grip.lerp(above, amount).lerp(above.lerp(wrist, amount), amount)
	var bent: Vector3 = as_built.bent
	var pole := (bent - shoulder).normalized().lerp((elbow - shoulder).normalized(), amount)
	var elbow_now := elbow_for(shoulder, wrist_now, upper, fore, pole)
	wrist_now = elbow_now + (wrist_now - elbow_now).normalized() * fore
	var from := _frame(HAND_AT_WHEEL, Vector3.RIGHT).get_rotation_quaternion()
	var turned := Basis(from.slerp(_frame(hand, palm).get_rotation_quaternion(), amount))
	return {"shoulder": shoulder, "elbow": elbow_now, "wrist": wrist_now, "hand": turned.x, "palm": turned.y}


## The direction to somebody, level, and no further round than `most` degrees
## from straight out of the window.
static func _turned(toward: Vector3, most: float) -> Vector3:
	var angle := atan2(-toward.z, -toward.x) if Vector2(toward.x, toward.z).length() > 0.01 else 0.0
	angle = clampf(angle, -deg_to_rad(most), deg_to_rad(most))
	return Vector3(-cos(angle), 0.0, -sin(angle))


static func elbow_for(shoulder: Vector3, wrist: Vector3, upper: float, fore: float, pole: Vector3) -> Vector3:
	var line := wrist - shoulder
	var far := clampf(line.length(), absf(upper - fore) + 0.01, (upper + fore) * 0.999)
	line = line.normalized()
	var along := (upper * upper - fore * fore + far * far) / (2.0 * far)
	var out := (pole - line * pole.dot(line)).normalized()
	return shoulder + line * along + out * sqrt(maxf(upper * upper - along * along, 0.0))


# --- The drawn driver's ------------------------------------------------------------

## Driver's left arm again, sculpted in the pose above.
static func sculpt(person: Dictionary, wheel: Vector3) -> Array:
	var shape := PersonShape.new(3)
	shape.palette = {PersonShape.Stuff.SKIN: person.skin}
	# It goes along with the chest it's on (see Driver._shape).
	shape.sway = func(_y: float) -> float: return 0.38
	var shoulder := Vector3(-0.182, 0.462, 0.066)
	var elbow := shoulder + UPPER.normalized() * 0.262
	var wrist := elbow + FORE.normalized() * 0.262
	shape.arm(shoulder, elbow, wrist, -1.0, 4.0, 1.06)
	var on_arm: int = shape.arrays()[Mesh.ARRAY_VERTEX].size()
	shape.hand(wrist, HAND, PALM, -1.0, 2.1, 0.0, 1)
	var data := shape.arrays()
	var along: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var goes := PackedVector2Array()
	for i in along.size():
		goes.append(Vector2(goes_with(along[i].y) if i < on_arm else 3.0, 0.0))
	var grip := wheel + Vector3(-0.172, 0.02, 0.0) - Vector3(0.1, 0.12, -1.0).normalized() * 0.074 - Vector3.RIGHT * 0.022
	return [data, goes, {"shoulder": shoulder, "elbow": elbow, "wrist": wrist, "hand": HAND.normalized(), "palm": PALM.normalized(), "grip": grip,
		"bent": shoulder + Vector3(-0.1, -0.24, -0.1)}]


## What a spot on the arm goes with, by how far along it is (0 to 1).
static func goes_with(along: float) -> float:
	return smoothstep(0.0, 0.14, along) + smoothstep(0.42, 0.58, along) + 0.5 * smoothstep(0.93, 1.0, along)
