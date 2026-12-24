# SPDX-License-Identifier: GPL-3.0-or-later
# Rain: streaks that fall wherever you're looking from, the splashes they make
# on the ground nearby, and the sound of it. Unlit, so it stays cheap; the
# caller says how bright the light behind it is.
class_name Rainfall
extends Node3D

const DROPS := 3200
const SPLASHES := 700
## Half the size of the box of rain round the camera.
const BOX := Vector3(17.0, 6.5, 17.0)
const FALL_SPEED := 13.0
const LOUDNESS_DB := -15.0

var _drops: GPUParticles3D
var _splashes: GPUParticles3D


## `brightness` 0-1: night to day.
func build(brightness: float) -> void:
	name = "Rain"
	_drops = _particles("Drops", DROPS, 2.0 * BOX.y / FALL_SPEED)
	var process := _drops.process_material as ParticleProcessMaterial
	process.emission_box_extents = BOX
	process.direction = Vector3(0.12, -1.0, 0.05)
	process.spread = 1.5
	process.initial_velocity_min = FALL_SPEED * 0.9
	process.initial_velocity_max = FALL_SPEED * 1.1
	_drops.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	_drops.draw_pass_1 = _quad(Vector2(0.014, 0.6), Color(0.62, 0.68, 0.76, lerpf(0.24, 0.4, brightness)), false)
	_splashes = _particles("Splashes", SPLASHES, 0.16)
	process = _splashes.process_material as ParticleProcessMaterial
	process.emission_box_extents = Vector3(BOX.x * 0.8, 0.02, BOX.z * 0.8)
	process.direction = Vector3.UP
	process.spread = 20.0
	process.initial_velocity_min = 0.4
	process.initial_velocity_max = 0.9
	process.scale_min = 0.5
	_splashes.draw_pass_1 = _quad(Vector2(0.075, 0.05), Color(0.62, 0.68, 0.76, lerpf(0.3, 0.45, brightness)), true)
	var sound := AudioStreamPlayer.new()
	sound.name = "Sound"
	sound.stream = SoundBank.loop("rain")
	sound.volume_db = LOUDNESS_DB
	sound.bus = &"Effects"
	sound.autoplay = true
	add_child(sound)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _drops == null:
		return
	# A little ahead, where the camera is looking.
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	var at := camera.global_position + ahead * BOX.x * 0.5
	_drops.global_position = at + Vector3.UP * BOX.y * 0.8
	_splashes.global_position = Vector3(at.x, 0.05, at.z)


func _particles(title: String, count: int, lifetime: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = title
	particles.amount = maxi(100, int(count * CarEffects.density))
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.local_coords = false
	particles.visibility_aabb = AABB(-BOX * 2.0, BOX * 4.0)
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.gravity = Vector3.ZERO
	particles.process_material = process
	add_child(particles)
	return particles


static func _quad(size: Vector2, color: Color, billboard: bool) -> QuadMesh:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if billboard:
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.albedo_texture = CarEffects.puff_texture()
	material.albedo_color = color
	# One in the driver's eye would fill the view.
	material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	material.distance_fade_min_distance = 0.5
	material.distance_fade_max_distance = 1.8
	var quad := QuadMesh.new()
	quad.size = size
	quad.material = material
	return quad
