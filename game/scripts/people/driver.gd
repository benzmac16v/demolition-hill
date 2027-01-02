# SPDX-License-Identifier: GPL-3.0-or-later
# Whoever is behind the wheel: a county-fair regular in whatever they turned up
# in. No crash helmets here; the only hard hats have a beer can on each side
# and a straw. Built from PersonShape, dressed by driver.gdshader, and separate
# from the cab so crushing the car never has to work through a face.
class_name Driver
extends Node3D

const SHADER := preload("res://shaders/driver.gdshader")
const SMOKE_SHADER := preload("res://shaders/cigarette_smoke.gdshader")
## Middle of the head above the hips.
const HEAD := Vector3(0.0, 0.706, 0.038)
## The simpler figure takes over this far off.
const FAR := 13.0
## Nobody can see a cigarette from here.
const SMOKE_FAR := 30.0
enum Drink { NONE, HAND }
enum Smoke { NONE, LIT }

const SKINS := [Color(0.62, 0.38, 0.28), Color(0.56, 0.33, 0.23), Color(0.66, 0.36, 0.27), Color(0.42, 0.24, 0.155), Color(0.24, 0.13, 0.08), Color(0.12, 0.062, 0.04)]
const HAIRS := [Color(0.085, 0.045, 0.02), Color(0.16, 0.085, 0.035), Color(0.36, 0.23, 0.09), Color(0.23, 0.075, 0.022), Color(0.3, 0.28, 0.26)]
const DARK_HAIRS := [Color(0.014, 0.011, 0.01), Color(0.022, 0.015, 0.011)]
const CLOTHS := [Color(0.42, 0.4, 0.37), Color(0.018, 0.018, 0.02), Color(0.33, 0.03, 0.025), Color(0.04, 0.08, 0.2), Color(0.06, 0.13, 0.05), Color(0.4, 0.24, 0.04), Color(0.13, 0.13, 0.14)]
const TROUSERS := [Color(0.05, 0.085, 0.17), Color(0.035, 0.055, 0.11), Color(0.02, 0.02, 0.022), Color(0.17, 0.125, 0.075)]
const CAPS := [[Color(0.03, 0.1, 0.05, 0.05), Color(0.55, 0.53, 0.48, 0.05)], [Color(0.3, 0.025, 0.02, 0.05), Color(0.5, 0.49, 0.45, 0.05)], [Color(0.015, 0.03, 0.1, 0.05), Color(0.5, 0.3, 0.03, 0.05)], [Color(0.02, 0.02, 0.02, 0.05), Color(0.25, 0.05, 0.03, 0.05)]]
const FELTS := [[Color(0.23, 0.15, 0.08, 0.02), Color(0.04, 0.025, 0.015, 0.2)], [Color(0.025, 0.022, 0.02, 0.02), Color(0.3, 0.28, 0.24, 0.3)]]
const BANDANAS := [Color(0.33, 0.025, 0.02, 0.04), Color(0.025, 0.05, 0.18, 0.04), Color(0.02, 0.02, 0.02, 0.04)]
const HARD_HATS := [Color(0.6, 0.38, 0.02), Color(0.42, 0.03, 0.02), Color(0.55, 0.54, 0.5), Color(0.05, 0.12, 0.35)]
## Beers nobody makes.
const CANS := [Color(0.42, 0.03, 0.025), Color(0.03, 0.08, 0.3), Color(0.5, 0.33, 0.04), Color(0.03, 0.2, 0.08)]

static var _material: ShaderMaterial
static var _smoke_material: ShaderMaterial

## Who this is; see cast().
var who := {}
var figures: Array[MeshInstance3D] = []
var _smoke: MeshInstance3D
var _wind := Vector3.ZERO
var _sculpting := -1
## From the shoulder to where the wheel's arm is out of sight, when it's away.
const TUCKED := Vector3(0.07, -0.02, 0.0)

var _arm: WindowArm
## The window beside them (WindowArm.window_of); empty for a driver who can't
## put an arm out of it.
var _window := {}
var _hip := Vector3.ZERO
var _wheel := Vector3.ZERO
var _sculpted := []  # the detailed figure's data, once it's done


## Someone at random: hair, hat, beard, clothes and vices.
static func cast(rng: RandomNumberGenerator) -> Dictionary:
	var hat: int = _weighted(rng, {PersonShape.Hat.NONE: 30, PersonShape.Hat.BEER_HELMET: 24, PersonShape.Hat.CAP: 20, PersonShape.Hat.CAP_BACK: 9, PersonShape.Hat.BANDANA: 9, PersonShape.Hat.COWBOY: 8})
	var hair: int = _weighted(rng, {PersonShape.Hair.MULLET: 46, PersonShape.Hair.PERM_MULLET: 14, PersonShape.Hair.SHORT: 14, PersonShape.Hair.LONG: 10, PersonShape.Hair.PONYTAIL: 6, PersonShape.Hair.BALDING: 6, PersonShape.Hair.FLATTOP: 4})
	var beard: int = _weighted(rng, {PersonShape.Beard.NONE: 26, PersonShape.Beard.MOUSTACHE: 26, PersonShape.Beard.HORSESHOE: 18, PersonShape.Beard.GOATEE: 10, PersonShape.Beard.FULL: 20})
	var skin: Color = SKINS[_weighted(rng, {0: 25, 1: 22, 2: 18, 3: 15, 4: 11, 5: 9})]
	var tones := DARK_HAIRS if skin.r < 0.3 or (skin.r < 0.5 and rng.randf() < 0.7) else HAIRS
	# T-shirt, flannel, open flannel, print, tank, waistcoat, dungarees, stripes.
	var cut: int = _weighted(rng, {0: 12, 1: 18, 2: 8, 3: 17, 4: 17, 5: 12, 6: 12, 7: 4})
	var sleeve: float = {1: [0.62, 0.95, 0.17][rng.randi() % 3], 2: 0.62, 4: 0.0, 5: 0.0, 6: [0.0, 0.36][rng.randi() % 2]}.get(cut, 0.36)
	var cloth: Color = CLOTHS[rng.randi() % CLOTHS.size()]
	if cut == 1 or cut == 2:
		cloth = [CLOTHS[2], CLOTHS[3], CLOTHS[4], CLOTHS[5]][rng.randi() % 4]
	elif cut == 5:
		cloth = [CLOTHS[0], CLOTHS[1], CLOTHS[6]][rng.randi() % 3]
	elif cut == 6 and sleeve == 0.0:
		cloth = skin  # nothing under the bib
	var helmet: bool = hat == PersonShape.Hat.BEER_HELMET
	return {
		"hat": hat, "hair": hair, "beard": beard, "skin": skin, "hair_color": tones[rng.randi() % tones.size()],
		"cut": cut, "sleeve": sleeve, "cloth": cloth, "second": [Color(0.5, 0.48, 0.43), Color(0.5, 0.3, 0.03), Color(0.3, 0.03, 0.025), Color(0.02, 0.02, 0.022)][rng.randi() % (4 if cloth.get_luminance() > 0.1 else 2)],
		"trousers": TROUSERS[rng.randi() % TROUSERS.size()], "hat_colors": rng.randi(), "can": CANS[rng.randi() % CANS.size()],
		"stout": clampf(rng.randf_range(-0.35, 1.0), 0.0, 1.0), "stubble": rng.randf_range(0.0, 0.65), "age": rng.randf(),
		"ink": 1.0 if rng.randf() < 0.3 else 0.0, "shades": rng.randf() < 0.3, "aviators": rng.randf() < 0.65,
		"smoke": Smoke.LIT if not helmet and rng.randf() < 0.42 else Smoke.NONE,
		"drink": Drink.NONE if helmet else _weighted(rng, {Drink.NONE: 60, Drink.HAND: 40}),
	}


static func _weighted(rng: RandomNumberGenerator, odds: Dictionary) -> int:
	var total := 0
	for share: int in odds.values():
		total += share
	var roll := rng.randi_range(0, total - 1)
	for choice: int in odds:
		roll -= odds[choice]
		if roll < 0:
			return choice
	return 0


## `at` is the cab's layout; `wheel` the middle of its steering wheel.
static func seat(at: Dictionary, wheel: Vector3, belted: bool, person: Dictionary) -> Driver:
	var driver := Driver.new()
	driver.name = "Driver"
	driver.who = person
	for detail in [3, 2]:
		var figure := MeshInstance3D.new()
		figure.name = "Near" if detail == 3 else "Far"
		if detail == 2:
			figure.mesh = build(at, wheel, belted, person, detail)
		figure.material_override = _shared_material()
		figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if detail == 3:
			figure.visibility_range_end = FAR
			figure.set_meta(RayScene.FINER, true)
		driver.add_child(figure)
		driver.figures.append(figure)
	driver._window = WindowArm.window_of(at)
	driver._hip = at.hip
	driver._wheel = wheel - at.hip
	driver.pose("wheel_pivot", wheel)
	driver.pose("head_pivot", at.hip + HEAD)
	for key in ["skin", "cloth", "second", "ink"]:
		driver.pose(key, _plain(person[key]))
	driver.pose("hair", _plain(person.hair_color))
	driver.pose("look", Vector4(person.stubble, person.age, person.cut, person.sleeve))
	if person.smoke != Smoke.NONE:
		driver._light_up(at.hip + HEAD + PersonShape.face_at(0.014, -0.0705) + CIGARETTE.normalized() * 0.075)
	# A face takes a while to sculpt; until it's done the simple one stands in.
	# Only sums in there, and nothing of the driver's: making the mesh needs the
	# main thread, which would be waiting for this if the round's left early.
	var sculpted := driver._sculpted
	driver._sculpting = WorkerThreadPool.add_task(func() -> void: sculpted.append(_shape(at, wheel, belted, person, 3).arrays()))
	return driver


func _process(_delta: float) -> void:
	if WorkerThreadPool.is_task_completed(_sculpting):
		finish()


## Waits for the detailed figure and puts it in.
func finish() -> void:
	if _sculpting < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_sculpting)
	_sculpting = -1
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _sculpted[0])
	_sculpted.clear()
	figures[0].mesh = mesh
	figures[1].visibility_range_begin = FAR
	set_process(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _sculpting >= 0:
		WorkerThreadPool.wait_for_task_completion(_sculpting)


static func _plain(value: Variant) -> Variant:
	return Vector3(value.r, value.g, value.b) if value is Color else value


const CIGARETTE := Vector3(0.35, -0.22, -1.0)


func pose(parameter: StringName, value: Variant) -> void:
	for figure in figures:
		figure.set_instance_shader_parameter(parameter, value)
	if _arm != null and parameter == &"sway":
		_arm.figure.set_instance_shader_parameter(parameter, value)


## Puts the left arm out of the window and gives whoever's that way the finger.
## `toward_local` is the direction to them in the car's own axes, `amount` how
## far out the arm is: 0 on the wheel, 1 all the way. See WindowGesture.
func gesture_out_of_window(toward_local: Vector3, amount: float) -> void:
	if _window.is_empty():
		return
	if _arm == null:
		if amount <= 0.0:
			return
		_arm = _window_arm()
		_arm.position = _hip
		add_child(_arm)
		for parameter in _arm_wears():
			_arm.figure.set_instance_shader_parameter(parameter, figures[0].get_instance_shader_parameter(parameter))
		_arm.figure.set_instance_shader_parameter("head_pivot", HEAD)
	_arm.reach(toward_local, amount)
	# The one at the wheel shrinks into the shoulder.
	var shoulder: Vector3 = _arm.built.shoulder + TUCKED + (_hip if figures[0].position == Vector3.ZERO else Vector3.ZERO)
	pose("arm_away", Vector4(shoulder.x, shoulder.y, shoulder.z, 1.0 if amount > 0.0 else 0.0))


func _window_arm() -> WindowArm:
	var made := WindowArm.sculpt(who, _wheel)
	var data: Array = made[0]
	# The shader wants its own things in UV2: bones first, then those back.
	var own: PackedVector2Array = data[Mesh.ARRAY_TEX_UV2]
	data[Mesh.ARRAY_TEX_UV2] = made[1]
	return WindowArm.make(WindowArm.rigged(data, own), _shared_material(), made[2], _window)


func _arm_wears() -> Array:
	return ["skin", "cloth", "second", "ink", "hair", "look"]


## Smoke trails out behind as the car gets going.
func blow(velocity: Vector3, delta: float) -> void:
	if _smoke == null:
		return
	_wind = _wind.lerp((-velocity * 0.05).limit_length(0.5), 1.0 - exp(-4.0 * delta))
	_smoke.set_instance_shader_parameter("wind", _wind)


func _light_up(tip: Vector3) -> void:
	_smoke = MeshInstance3D.new()
	_smoke.name = "Smoke"
	_smoke.mesh = wisp()
	_smoke.material_override = smoke_material()
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.visibility_range_end = SMOKE_FAR
	_smoke.position = tip
	add_child(_smoke)


## A quad standing on its foot, tall enough to wander.
static func wisp() -> ArrayMesh:
	const STEPS := 6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in STEPS:
		for corner in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
			var up := float(i + corner[1]) / STEPS
			st.set_uv(Vector2(corner[0], up))
			st.add_vertex(Vector3((corner[0] - 0.5) * 0.09, up * 0.42, 0.0))
	st.index()
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-0.6, -0.1, -0.6), Vector3(1.2, 0.8, 1.2))
	return mesh


static func smoke_material() -> ShaderMaterial:
	if _smoke_material == null:
		_smoke_material = ShaderMaterial.new()
		_smoke_material.shader = SMOKE_SHADER
		_smoke_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _smoke_material


static func _shared_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	return _material


# --- Building ----------------------------------------------------------------------

static func build(at: Dictionary, wheel: Vector3, belted: bool, person: Dictionary, detail: int) -> ArrayMesh:
	return _shape(at, wheel, belted, person, detail).mesh()


static func _shape(at: Dictionary, wheel: Vector3, belted: bool, person: Dictionary, detail: int) -> PersonShape:
	var hip: Vector3 = at.hip
	var ground: float = at.floor - hip.y
	var shape := PersonShape.new(detail)
	shape.palette = {PersonShape.Stuff.SKIN: person.skin, PersonShape.Stuff.HAIR: person.hair_color, PersonShape.Stuff.TOP: person.cloth, PersonShape.Stuff.TROUSERS: person.trousers, PersonShape.Stuff.SHOES: Color(0.05, 0.032, 0.02, 0.15)}
	shape.stout = person.stout
	shape.lean = 0.07
	var still := func(_y: float) -> float: return 0.0
	# The hips are belted in; the chest gives a little and the head the most.
	var chest := func(y: float) -> float: return 0.45 * smoothstep(0.05, 0.55, y - hip.y)
	shape.place = Transform3D(Basis.IDENTITY, hip)
	shape.sway = chest
	shape.torso()
	if belted:
		_belts(shape, at, person)
	shape.sway = still
	for side: float in [-1.0, 1.0]:
		var ankle := Vector3(side * 0.11, ground + 0.1, -0.74)
		var knee := Vector3(side * 0.15, maxf(0.14, ground + 0.44), -0.42)
		shape.leg(Vector3(side * 0.09, 0.0, 0.0), knee, ankle)
		shape.shoe(ankle)
	var rim := wheel - hip
	for side: float in [-1.0, 1.0]:
		var shoulder := Vector3(side * 0.182, 0.462, 0.066)
		var drinking: bool = side > 0.0 and person.drink == Drink.HAND
		var grip := rim + Vector3(side * 0.172, 0.02, 0.0)
		var reach := Vector3(-side * 0.1, 0.12, -1.0).normalized()
		var palm := Vector3(-side, 0.0, 0.0)
		var wrist := grip - reach * 0.074 - palm * 0.022
		if drinking:
			# One hand's enough for steering.
			reach = Vector3(-0.55, 0.3, -0.8).normalized()
			palm = Vector3(-0.8, 0.0, 0.55).normalized()
			wrist = Vector3(0.19, 0.27, -0.16)
		# On the wheel the shader takes hands along with the rim: they
		# mustn't sway off it, however far the shoulders go.
		var middle := shoulder.lerp(wrist, 0.5)
		var span := shoulder.distance_to(wrist) * 0.5
		var out := Vector3(side * 0.5, -1.0, 0.25).normalized()
		var elbow := middle + out * sqrt(maxf(0.0036, 0.27 * 0.27 - span * span))
		shape.sway = chest
		if not drinking:
			shape.sway = func(y: float) -> float: return 0.4 * smoothstep(wrist.y + 0.02, shoulder.y, y - hip.y)
		shape.arm(shoulder, elbow, wrist, side, 4.0 if drinking else 2.0, 1.06)
		if drinking:
			# Whatever is in the hand sways as one piece with it.
			shape.sway = func(_y: float) -> float: return 0.25
			var foot := PersonShape.held(wrist, reach, palm, 0.033, 0.122)
			shape.hand(wrist, reach, palm, side, 0.95, 0.066)
			shape.can(foot, person.can)
		else:
			shape.sway = still
			shape.hand(wrist, reach, palm, side, 1.6, 0.026)
	# The head goes round its own middle.
	shape.sway = func(y: float) -> float: return lerpf(0.45, 1.0, smoothstep(0.55, 0.8, y - hip.y))
	shape.place = Transform3D(Basis.IDENTITY, hip + HEAD)
	shape.along = 0.0
	shape.head()
	shape.neck(Vector3(0.0, -0.166, 0.044), 0.061 + 0.006 * person.stout)
	shape.hair(person.hair, person.hat)
	shape.beard(person.beard)
	var picked: int = person.hat_colors
	match person.hat:
		PersonShape.Hat.CAP, PersonShape.Hat.CAP_BACK:
			shape.hat(person.hat, CAPS[picked % CAPS.size()][0], CAPS[picked % CAPS.size()][1])
		PersonShape.Hat.COWBOY:
			shape.hat(person.hat, FELTS[picked % FELTS.size()][0], FELTS[picked % FELTS.size()][1])
		PersonShape.Hat.BANDANA:
			shape.hat(person.hat, BANDANAS[picked % BANDANAS.size()], Color.WHITE)
		PersonShape.Hat.BEER_HELMET:
			shape.hat(person.hat, HARD_HATS[picked % HARD_HATS.size()], person.can)
	if person.shades:
		shape.shades(person.aviators)
	if person.smoke != Smoke.NONE:
		shape.cigarette(PersonShape.face_at(0.014, -0.0705, -0.003), CIGARETTE)
	return shape


## Harness over the shoulders and across the lap, lying on the shirt.
static func _belts(shape: PersonShape, at: Dictionary, person: Dictionary) -> void:
	var hip: Vector3 = at.hip
	shape.stuff = PersonShape.Stuff.GEAR
	shape.limb = 4.0
	shape.color = Color(0.36, 0.025, 0.02, 0.06) if person.hat_colors % 2 == 0 else Color(0.02, 0.04, 0.2, 0.06)
	var wide := Vector3(0.024, 0, 0)
	for side: float in [-1.0, 1.0]:
		var strap := []
		for q in [[0.03, 0.06], [0.05, 0.16], [0.064, 0.25], [0.074, 0.33], [0.081, 0.4], [0.086, 0.45], [0.088, 0.49]]:
			strap.append([shape.chest_at(side * q[0], q[1], 0.005), wide, Vector3(0, 0.001, 0.004)])
		strap.append([Vector3(side * 0.09, 0.533, 0.05), wide, Vector3(0, 0.004, 0.002)])
		strap.append([Vector3(side * 0.09, 0.53, 0.13), wide, Vector3(0, 0.004, -0.001)])
		# Back to the bar behind the seat.
		strap.append([Vector3(side * 0.1, at.harness + 0.02 - hip.y, at.hoop - 0.005 - hip.z), wide, Vector3(0, 0.004, -0.001)])
		shape.loft(strap, 6, true, 4.0)
		shape.loft([[Vector3(side * 0.205, -0.02, 0.05), Vector3(0, 0.024, 0), Vector3(0.006, 0, 0.003)], [shape.chest_at(side * 0.15, 0.03, 0.008), Vector3(0, 0.024, 0), Vector3(0.004, 0, 0.006)],
			[shape.chest_at(side * 0.08, 0.05, 0.007), Vector3(0, 0.024, 0), Vector3(0.001, 0, 0.005)], [shape.chest_at(0.0, 0.06, 0.007), Vector3(0, 0.024, 0), Vector3(0, 0, 0.005)]], 6, true, 4.0)
	shape.color = Color(0.5, 0.5, 0.5, 0.8)
	shape.loft([[shape.chest_at(0, 0.035, 0.012), Vector3(0.028, 0, 0), Vector3(0, 0, 0.011)], [shape.chest_at(0, 0.088, 0.012), Vector3(0.028, 0, 0), Vector3(0, 0, 0.011)]], 8, true, 6.0)
	shape.color = Color.WHITE
