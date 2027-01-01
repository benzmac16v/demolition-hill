# SPDX-License-Identifier: GPL-3.0-or-later
# Steam from a holed radiator and smoke from a hurt engine for the photoreal
# look (see DamageVisuals): thin, torn wisps that leak out along the nose, come
# in gusts and go with the wind. The pictures are computed by
# scripts/photoreal/build-dust.py.
class_name PhotoPlume
extends GPUParticles3D

const VAPOR := preload("res://shaders/photoreal/vapor.gdshader")
## A breath of wind (m/s²), the same one that carries the dust.
const WIND := Vector3(0.7, 0.0, 0.4)
## Radiator health at which it starts to weep.
const WEEPS_BELOW := 35.0
## Seconds between a gust and the next, about.
const GUST := 0.9
const STEAM := Color(0.78, 0.79, 0.8, 0.85)

static var _steam_look: ShaderMaterial
static var _smoke_look: ShaderMaterial

## How much comes out, 0 to 1, before the gusts.
var flow := 0.0
var _time := 0.0
var _gusts: FastNoiseLite


static func steam(nose: Vector3, clear_to: float) -> PhotoPlume:
	if _steam_look == null:
		_steam_look = _look(3.4, 0.45, clear_to)
	return PhotoPlume.new(nose, _steam_look, 30, 1.4, Vector2(0.5, 1.5))


static func smoke(nose: Vector3, clear_to: float) -> PhotoPlume:
	if _smoke_look == null:
		_smoke_look = _look(5.5, 0.15, clear_to)
	return PhotoPlume.new(nose, _smoke_look, 32, 2.2, Vector2(0.4, 1.1))


## How much steam: a weep, then all of it once the radiator is gone, and more
## the worse the nose is crushed (both healths 0 to 100).
static func steam_flow(radiator: float, front: float) -> float:
	if radiator >= WEEPS_BELOW:
		return 0.0
	if radiator > 0.0:
		return lerpf(0.3, 0.12, radiator / WEEPS_BELOW)
	return lerpf(1.0, 0.5, clampf(front / 100.0, 0.0, 1.0))


static func _look(gone_at: float, onward: float, clear_to: float) -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = VAPOR
	look.set_shader_parameter("right_left_up_cover", load(PhotoDust.FOLDER + "wisps_right_left_up_cover.png"))
	look.set_shader_parameter("down_front_back", load(PhotoDust.FOLDER + "wisps_down_front_back.png"))
	look.set_shader_parameter("gone_at", gone_at)
	look.set_shader_parameter("onward", onward)
	look.set_shader_parameter("clear_to", clear_to)
	return look


func _init(nose: Vector3, look: ShaderMaterial, puffs: int, life: float, speed: Vector2) -> void:
	amount = puffs
	lifetime = life
	emitting = false
	local_coords = false
	position = nose
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-7, -2, -7), Vector3(14, 9, 14))
	_gusts = FastNoiseLite.new()
	_gusts.frequency = 1.0 / GUST
	# Every car's comes in its own time (not from the gameplay's random numbers).
	_gusts.seed = int(get_instance_id() & 0xffff)
	var process := ParticleProcessMaterial.new()
	# It leaks out all along the gap round the hood, not from one hole.
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.55, 0.04, 0.28)
	process.direction = Vector3(0.0, 1.0, -0.25)
	process.spread = 38.0
	process.initial_velocity_min = speed.x
	process.initial_velocity_max = speed.y
	# Under the hood the air goes along with the car; outside it's left behind.
	process.inherit_velocity_ratio = 0.55
	process.damping_min = 1.0
	process.damping_max = 2.4
	process.gravity = WIND + Vector3.UP * 0.9
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.9
	process.turbulence_noise_scale = 1.8
	process.turbulence_influence_min = 0.03
	process.turbulence_influence_max = 0.11
	process.particle_flag_align_y = true
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.anim_speed_min = 1.0
	process.anim_speed_max = 1.0
	process.scale_min = 0.55
	process.scale_max = 1.25
	var grow := Curve.new()
	grow.max_value = 2.0
	grow.add_point(Vector2(0.0, 0.4))
	grow.add_point(Vector2(0.3, 1.0))
	grow.add_point(Vector2(1.0, 1.6))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	process.color = STEAM
	process.color_ramp = _thinning()
	process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(1.9, 1.9)  # the wisp fills the middle third of its picture
	quad.material = look
	draw_pass_1 = quad


func _process(delta: float) -> void:
	emitting = flow > 0.0
	if not emitting:
		return
	_time += delta
	amount_ratio = clampf(flow * (0.75 + 0.6 * _gusts.get_noise_1d(_time)), 0.05, 1.0)
	set_instance_shader_parameter("leak", get_global_transform_interpolated().origin)


## Comes up softly, and is thinnest for most of its life.
static func _thinning() -> GradientTexture1D:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.1, 0.45, 1.0])
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var texture := GradientTexture1D.new()
	texture.gradient = ramp
	return texture
