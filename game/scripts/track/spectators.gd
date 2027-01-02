# SPDX-License-Identifier: GPL-3.0-or-later
# The people in the grandstand: a cast of a dozen regulars built from
# PersonShape, drawn as MultiMeshes and dressed by spectator.gdshader so no two
# match. Their hips are at the origin and they face -Z.
class_name Spectators
extends RefCounted

const SHADER := preload("res://shaders/spectator.gdshader")
## As in the shader.
const HEAD := Vector3(0.0, 0.668, 0.0)
const SHOULDER := Vector3(0.182, 0.462, 0.012)
const ELBOW := Vector3(0.23, 0.195, 0.035)
const CIGARETTE := Vector3(0.35, -0.22, -1.0)
## UV.x of the arm that holds something; the other is 2.
const HOLDING := 5.0
const WAVING := 6.0
enum Hold { NONE, CAN, CUP, SODA, CIGARETTE, FLAG }

## `odds` are how often each turns up.
const CAST := [
	{"odds": 14, "hair": PersonShape.Hair.MULLET, "beard": PersonShape.Beard.MOUSTACHE, "hold": Hold.CAN},
	{"odds": 13, "hair": PersonShape.Hair.SHORT, "hat": PersonShape.Hat.CAP, "beard": PersonShape.Beard.FULL, "stout": 1.0, "hold": Hold.CAN},
	{"odds": 9, "hair": PersonShape.Hair.SHORT},
	{"odds": 11, "woman": true, "hair": PersonShape.Hair.LONG, "hold": Hold.SODA},
	{"odds": 9, "hair": PersonShape.Hair.MULLET, "hat": PersonShape.Hat.CAP_BACK, "beard": PersonShape.Beard.HORSESHOE, "smokes": true, "stout": 0.3},
	{"odds": 9, "woman": true, "hair": PersonShape.Hair.PONYTAIL, "shades": true},
	{"odds": 8, "hair": PersonShape.Hair.BALDING, "beard": PersonShape.Beard.GOATEE, "stout": 0.8, "hold": Hold.CUP},
	{"odds": 6, "hair": PersonShape.Hair.SHORT, "hat": PersonShape.Hat.COWBOY, "beard": PersonShape.Beard.MOUSTACHE, "hold": Hold.CIGARETTE},
	{"odds": 5, "hair": PersonShape.Hair.MULLET, "hat": PersonShape.Hat.BEER_HELMET, "stout": 0.5},
	{"odds": 5, "standing": true, "hair": PersonShape.Hair.PERM_MULLET, "beard": PersonShape.Beard.MOUSTACHE, "shades": true, "hold": Hold.CAN},
	{"odds": 5, "standing": true, "hair": PersonShape.Hair.MULLET, "hat": PersonShape.Hat.CAP, "stout": 0.9, "beard": PersonShape.Beard.GOATEE, "smokes": true, "hold": Hold.CUP},
	{"odds": 4, "standing": true, "woman": true, "hair": PersonShape.Hair.LONG, "hat": PersonShape.Hat.COWBOY},
	{"odds": 5, "standing": true, "hair": PersonShape.Hair.SHORT, "hat": PersonShape.Hat.CAP_BACK, "beard": PersonShape.Beard.GOATEE, "hold": Hold.FLAG},
]

static var _material: ShaderMaterial
static var _figures := {}


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


## 0-1: how much of the crowd is on its feet with its arms up.
static func set_excitement(amount: float) -> void:
	material().set_shader_parameter("excitement", clampf(amount, 0.0, 1.0))
	PhotorealCrowd.set_excitement(amount)


## Something happened at `where`, `strength` 0-1. Who sees it, and how long it
## takes them, is up to them.
static func react(strength: float, where: Vector3) -> void:
	PhotorealCrowd.react(strength, where)


## Turns every head to `at`; `rush`, 0-1, is how fast things are going there.
## `late`: where things were a moment ago, for those who are slow to follow.
static func watch(at: Vector3, rush: float, late := at) -> void:
	RenderingServer.global_shader_parameter_set("dh_watched_late", Vector4(late.x, late.y, late.z, 1.0 + rush))
	RenderingServer.global_shader_parameter_set("dh_watched", Vector4(at.x, at.y, at.z, 1.0 + rush))


## Which of the cast a roll of 0-1 lands on.
static func pick(roll: float) -> int:
	var total := 0.0
	for one: Dictionary in CAST:
		total += one.odds
	roll *= total
	for i in CAST.size():
		roll -= CAST[i].odds
		if roll < 0.0:
			return i
	return CAST.size() - 1


## The lit end of a cigarette in the mouth, from the hips; zero for the rest.
static func smoke_from(character: int) -> Vector3:
	if not CAST[character].get("smokes", false):
		return Vector3.ZERO
	return HEAD + PersonShape.face_at(0.014, -0.0705) + CIGARETTE.normalized() * 0.075


static func figure(character: int, near: bool) -> ArrayMesh:
	var key := Vector2i(character, int(near))
	if not _figures.has(key):
		_figures[key] = _build(CAST[character], 2 if near else 1)
	return _figures[key]


static func _build(one: Dictionary, detail: int) -> ArrayMesh:
	var shape := PersonShape.new(detail)
	var standing: bool = one.get("standing", false)
	shape.woman = one.get("woman", false)
	shape.stout = one.get("stout", 0.0)
	var hold: Hold = one.get("hold", Hold.NONE)
	shape.torso()
	var narrow := 0.88 if shape.woman else 1.0
	for side: float in [-1.0, 1.0]:
		var across := Vector3(side * narrow, 1.0, 1.0)
		var shoulder := SHOULDER * across
		var elbow := ELBOW * across
		var part := 2.0
		if side > 0.0 and hold != Hold.NONE:
			part = WAVING if hold == Hold.FLAG else HOLDING
		var wrist := Vector3(side * 0.14, 0.125 + 0.02 * shape.stout, -0.2)
		var reach := Vector3(-side * 0.35, -0.3, -1.0).normalized()
		var palm := Vector3(0.0, -1.0, 0.1)
		var curl := 0.35
		if part != 2.0:
			# Whatever it is, level in front of them.
			wrist = Vector3(0.2, 0.2, -0.21)
			reach = Vector3(-0.3, 0.1, -1.0).normalized()
			palm = Vector3(-1.0, 0.0, 0.3).normalized()
			curl = 0.95 if hold != Hold.CIGARETTE else 0.5
		elif standing:
			wrist = Vector3(side * 0.235, -0.045, -0.06)
			reach = Vector3(-side * 0.05, -1.0, -0.2).normalized()
			palm = Vector3(-side, 0.0, 0.0)
		shape.arm(shoulder, elbow, wrist, side, part)
		shape.hand(wrist, reach, palm, side, curl, 0.066)
		if part != 2.0:
			match hold:
				Hold.CAN:
					shape.can(PersonShape.held(wrist, reach, palm, 0.033, 0.122), Color(0.42, 0.03, 0.025) if shape.stout > 0.0 else Color(0.03, 0.08, 0.3))
				Hold.CUP, Hold.SODA:
					shape.cup(PersonShape.held(wrist, reach, palm, 0.037, 0.118), Color(0.5, 0.02, 0.02) if hold == Hold.CUP else Color(0.55, 0.53, 0.48), hold == Hold.SODA)
				Hold.FLAG:
					shape.flag(PersonShape.held(wrist, reach, palm, 0.01, 0.0))
				Hold.CIGARETTE:
					shape.cigarette(wrist + reach * 0.135 + palm * 0.034, Vector3(0.35, 0.55, -0.6), HOLDING)
		shape.along = 0.0
		var hip := Vector3(side * 0.085, 0.0, 0.0)
		var knee := Vector3(side * 0.13, 0.03, -0.44)
		var ankle := Vector3(side * 0.125, -0.385, -0.41)
		if standing:
			knee = Vector3(side * 0.1, -0.42, -0.02)
			ankle = Vector3(side * 0.115, -0.805, 0.03)
		shape.leg(hip, knee, ankle)
		shape.shoe(ankle)
	shape.place = Transform3D(Basis.from_scale(Vector3(0.93, 0.95, 0.95) if shape.woman else Vector3.ONE), HEAD)
	var hat: PersonShape.Hat = one.get("hat", PersonShape.Hat.NONE)
	shape.head()
	shape.neck(Vector3(0.0, -0.13, 0.018), 0.05 if shape.woman else 0.06)
	shape.hair(one.hair, hat)
	shape.beard(one.get("beard", PersonShape.Beard.NONE))
	if hat == PersonShape.Hat.BEER_HELMET:
		shape.hat(hat, Color(0.6, 0.38, 0.02), Color(0.42, 0.03, 0.025))
	else:
		# The shader has the colours: red is the first, green the second,
		# and blue is for felt.
		var felt := 1.0 if hat == PersonShape.Hat.COWBOY else 0.0
		shape.hat(hat, Color(1, 0, felt, 0), Color(0, 1, felt, 0))
	if one.get("shades", false):
		shape.shades(not shape.woman)
	if one.get("smokes", false):
		shape.cigarette(PersonShape.face_at(0.014, -0.0705, -0.003), CIGARETTE)
	return shape.mesh()
