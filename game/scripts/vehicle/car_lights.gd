# SPDX-License-Identifier: GPL-3.0-or-later
# Headlights of one car: a spotlight per lamp (one for both on the cars you
# don't drive), with no shadows, so sixteen
# cars stay cheap (that also rules out a projected pattern, which needs
# them), and a card at each lens glares at whoever looks into it. The left lamp breaks first, then the
# right; both go out when the car dies.
#
# The Ultra preset aims the beams from higher up so the road shows them,
# burns the tail lamps brighter (brighter still under braking) and lets them
# colour what's behind the car red.
class_name CarLights
extends Node3D

const COLOR := Color(1.0, 0.86, 0.66)  # tired old sealed beams
const ENERGY := 6.0
## Share of that for everyone but the followed car. Sixteen pairs shine on the
## same bit of road, and at full strength they burn it out white.
const PACK_SHARE := 0.22
const RANGE := 42.0
## Degrees from the middle of a beam to its edge.
const SPREAD := 30.0
## Each lamp looks this far outward.
const TOED_OUT := deg_to_rad(3.0)
## Ultra's sealed beams: yellower, and brighter.
const ULTRA_COLOR := Color(1.0, 0.8, 0.55)
const ULTRA_BOOST := 5.5
## A real lamp is so much brighter than anything else that the road shows it
## even at a grazing angle. Ours isn't, so Ultra's light comes from this far
## above the lens and looks further down; without shadows nobody can tell.
const ULTRA_LIFT := 1.8
const ULTRA_DIP := deg_to_rad(10.0)
const DIP := deg_to_rad(4.5)
## Ultra's beams die away faster, or fifteen of them burn out the far wall.
const ULTRA_RANGE := 34.0
const ULTRA_FALLOFF := 0.9
const FALLOFF := 0.28
const ULTRA_SOFTNESS := 1.8
const SOFTNESS := 2.2
## Glow of a red lens on Ultra, as a multiple of what it is elsewhere.
const TAIL_RUNNING := 2.5
const TAIL_BRAKING := 6.0
const TAIL_COLOR := Color(1.0, 0.06, 0.02)
const TAIL_SPILL := 0.5
const BRAKE_SPILL := 1.8
const GLARE_SHADER := preload("res://shaders/lamp_glare.gdshader")

## Whether it's dark enough to need them (set by FairDressing).
static var lit := true
## How much rain or fog there is for them to light up, 0-1 (ditto).
static var haze := 0.0
## The car the camera is behind (set by ChaseCamera). On the Low and Deck
## presets it's the only one to light the road: thirty-two moving lights cost
## a Deck 2 ms a frame.
static var followed: Node3D
static var _glare_material: ShaderMaterial

var _car: DHVehicle
var _beams: Array[SpotLight3D] = []
var _glare: MeshInstance3D
var _right_lamp: Vector3
var _shown := -1.0
var _beaming := false
var _leading := false
var _braking := false
var _ultra := false
## Where the beams sit on a car without Ultra's lift.
var _mounts: Array[Vector3] = []
var _tail: Vector3
var _tail_spill: SpotLight3D


func _ready() -> void:
	_car = get_parent() as DHVehicle
	var lamps := lamps_of(_car.get_node_or_null(^"Details/Lamps") as MeshInstance3D)
	for i in 2:
		var beam := SpotLight3D.new()
		beam.name = ["BeamLeft", "BeamRight"][i]
		beam.light_color = COLOR
		beam.light_energy = ENERGY
		beam.light_volumetric_fog_energy = 0.8
		# Next to nothing: on wet road the reflections pile up as well.
		beam.light_specular = 0.02
		beam.spot_range = RANGE
		# A bright middle that falls away softly.
		beam.spot_angle = SPREAD
		beam.spot_angle_attenuation = SOFTNESS
		# Falls off slower than real light, or a car close ahead turns white
		# before the road beyond it shows anything.
		beam.spot_attenuation = FALLOFF
		beam.distance_fade_enabled = true
		beam.distance_fade_begin = 75.0
		beam.distance_fade_length = 25.0
		beam.position = lamps[i] + Vector3(0.0, 0.05, -0.15)
		# Dipped, and turned out a little so they make two pools.
		beam.rotation = Vector3(deg_to_rad(-4.5), [TOED_OUT, -TOED_OUT][i], 0.0)
		add_child(beam)
		_beams.append(beam)
		_mounts.append(beam.position)
	_right_lamp = _mounts[1]
	_tail = tail_of(_car.get_node_or_null(^"Details/Lamps") as MeshInstance3D)
	_glare = MeshInstance3D.new()
	_glare.name = "Glare"
	_glare.mesh = _cards(lamps)
	_glare.material_override = _glare_look()
	_glare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glare.extra_cull_margin = 2.0
	_glare.visibility_range_end = 160.0
	_glare.set_meta(RayScene.APART, true)  # only a glow, not a thing
	add_child(_glare)


func _process(_delta: float) -> void:
	var left := strength(_car.get_zone_health(Car.Zone.FRONT), _car.is_alive())
	var beaming := lit and (_car == followed or Settings.headlights())
	var leading := _car == followed
	var ultra := Settings.ultra()
	var braking := ultra and _car.is_alive() and is_braking(_car)
	if left == _shown and beaming == _beaming and leading == _leading and ultra == _ultra and braking == _braking:
		return
	if ultra != _ultra:
		_dress(ultra)
	_shown = left
	_beaming = beaming
	_leading = leading
	_ultra = ultra
	_braking = braking
	# The pools of both lamps run into one a few metres on, and every light
	# costs: the rest of the pack makes do with one for the two.
	var joined := not leading and left >= 1.0
	var lift := Vector3(0.0, ULTRA_LIFT if ultra else 0.0, 0.0)
	var energy := ENERGY * (ULTRA_BOOST if ultra else 1.0)
	_beams[0].visible = beaming and left >= 1.0 and not joined
	_beams[1].visible = beaming and left > 0.0
	_beams[0].position = _mounts[0] + lift
	_beams[1].position = ((_mounts[0] + _right_lamp) * 0.5 if joined else _right_lamp) + lift
	_beams[1].rotation.y = 0.0 if joined else -TOED_OUT
	_beams[1].spot_angle = SPREAD + (rad_to_deg(TOED_OUT) if joined else 0.0)
	_beams[0].light_energy = energy
	_beams[1].light_energy = energy * (1.0 if leading else PACK_SHARE) * (2.0 if joined else 1.0)
	_glare.set_instance_shader_parameter("burning", Vector2(1.0 if left >= 1.0 else 0.0, 1.0 if left > 0.0 else 0.0))
	var lenses := _car.get_node_or_null(^"Details/Lamps") as MeshInstance3D
	if lenses != null:
		# The lamp that's left is as bright as ever; the shader breaks the other.
		lenses.set_instance_shader_parameter("headlight", 1.0 if left > 0.0 else 0.0)
		lenses.set_instance_shader_parameter("tail", tail_glow(lit, braking, _car.is_alive()) if ultra else 1.0)
	_glare.visible = lit and left > 0.0
	if _tail_spill != null:
		_tail_spill.visible = ultra and lit and _car.is_alive()
		_tail_spill.light_energy = BRAKE_SPILL if braking else TAIL_SPILL


## Gives the beams Ultra's aim and colour, or takes them back.
func _dress(ultra: bool) -> void:
	for beam in _beams:
		beam.light_color = ULTRA_COLOR if ultra else COLOR
		beam.rotation.x = -(ULTRA_DIP if ultra else DIP)
		beam.spot_range = ULTRA_RANGE if ultra else RANGE
		beam.spot_attenuation = ULTRA_FALLOFF if ultra else FALLOFF
		beam.spot_angle_attenuation = ULTRA_SOFTNESS if ultra else SOFTNESS
	if ultra and _tail_spill == null:
		_tail_spill = SpotLight3D.new()
		_tail_spill.name = "TailSpill"
		_tail_spill.light_color = TAIL_COLOR
		_tail_spill.light_specular = 0.02
		_tail_spill.light_volumetric_fog_energy = 0.0
		_tail_spill.spot_range = 7.0
		_tail_spill.spot_angle = 72.0
		_tail_spill.spot_angle_attenuation = 1.4
		_tail_spill.distance_fade_enabled = true
		_tail_spill.distance_fade_begin = 45.0
		_tail_spill.distance_fade_length = 15.0
		# Just behind the lamps and facing away, so the car's own tail stays as it is.
		_tail_spill.position = _tail + Vector3(0.0, 0.0, 0.12)
		_tail_spill.rotation = Vector3(deg_to_rad(-22.0), PI, 0.0)
		add_child(_tail_spill)


## Whether a car's brake lamps are on. Held at a standstill the pedal lights
## them; once the car backs away it is the reverse gear's pedal.
static func is_braking(car: Car) -> bool:
	if car.remote_braking:
		return true
	var pedals := car.get_driver_input()
	return braking_from(pedals[1], -car.global_basis.z.dot(car.linear_velocity))


## `pedal` is 0-1, `forward` the speed the way the nose points, m/s.
static func braking_from(pedal: float, forward: float) -> bool:
	return pedal > 0.1 and forward > -1.0


## How bright the red lamps burn on Ultra, as a multiple of the lens's own glow.
static func tail_glow(dark: bool, braking: bool, alive: bool) -> float:
	if not alive:
		return 0.0
	if braking:
		return TAIL_BRAKING
	return TAIL_RUNNING if dark else 1.0


## Share of full brightness left for this much nose health (0-100): one lamp
## goes first, then the other.
static func strength(front_health: float, alive: bool) -> float:
	if not alive or front_health < 12.0:
		return 0.0
	return 0.5 if front_health < 45.0 else 1.0


## Where the left and right headlamps are in a car's lamp mesh: the middle
## of the white lenses in front.
static func lamps_of(lenses: MeshInstance3D) -> Array[Vector3]:
	var found: Array[Vector3] = [Vector3(-0.65, -0.05, -2.7), Vector3(0.65, -0.05, -2.7)]
	if lenses == null or lenses.mesh == null or lenses.mesh.get_surface_count() == 0:
		return found
	var arrays := lenses.mesh.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_COLOR] == null:
		return found
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in 2:
		var sum := Vector3.ZERO
		var count := 0
		for v in vertices.size():
			var at := vertices[v]
			if at.z < -1.0 and (at.x > 0.0) == (i == 1) and colors[v].g > 0.8 and colors[v].a > 0.3:
				sum += at
				count += 1
		if count > 0:
			found[i] = sum / count
	return found


## The middle of the red lenses at the back of a car's lamp mesh.
static func tail_of(lenses: MeshInstance3D) -> Vector3:
	var found := Vector3(0.0, 0.0, 2.7)
	if lenses == null or lenses.mesh == null or lenses.mesh.get_surface_count() == 0:
		return found
	var arrays := lenses.mesh.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_COLOR] == null:
		return found
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var sum := Vector3.ZERO
	var count := 0
	var back := 0.0
	for v in vertices.size():
		var at := vertices[v]
		if at.z > 1.0 and colors[v].r > 0.6 and colors[v].g < 0.2 and colors[v].a > 0.2:
			sum += at
			count += 1
			back = maxf(back, at.z)
	if count > 0:
		found = Vector3(0.0, sum.y / count, back)
	return found


static func _glare_look() -> ShaderMaterial:
	if _glare_material == null:
		_glare_material = ShaderMaterial.new()
		_glare_material.shader = GLARE_SHADER
		_glare_material.set_shader_parameter("color", COLOR)
	_glare_material.set_shader_parameter("haze", haze)
	return _glare_material


## A card per lamp, all four corners at the lamp: the shader spreads them.
static func _cards(lamps: Array[Vector3]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lamp in lamps:
		for uv: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_uv(uv)
			st.add_vertex(lamp)
	return st.commit()
