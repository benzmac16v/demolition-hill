# SPDX-License-Identifier: GPL-3.0-or-later
# Particle effects for one car: clay dust kicked up behind the wheels (more
# when sliding or spinning), tyre smoke on asphalt, and sparks where metal hits metal. The
# particles are lit, so dust glows under the tower lamps and fades into the
# dark between them.
class_name CarEffects
extends Node3D

const SURFACE_PACKED_DIRT := 1
const SURFACE_LOOSE_DIRT := 0
const SURFACE_ASPHALT := 7
const DUST_COLOR := Color(0.52, 0.42, 0.33, 0.5)
const SMOKE_COLOR := Color(0.78, 0.78, 0.8, 0.32)

static var _puff_texture: Texture2D
static var _dust_mesh: QuadMesh
static var _spark_mesh: BoxMesh

## Scales particle counts (Settings lowers it on the Deck preset).
static var density := 1.0

var _car: DHVehicle
var _dust: GPUParticles3D
var _sparks: GPUParticles3D
var _smoking := false


## Soft, lumpy round puff used by dust and smoke.
static func puff_texture() -> Texture2D:
	if _puff_texture == null:
		var size := 64
		var noise := FastNoiseLite.new()
		noise.frequency = 0.09
		noise.seed = 7
		var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var d := Vector2(x - size * 0.5 + 0.5, y - size * 0.5 + 0.5).length() / (size * 0.5)
				var lump := 0.75 + 0.25 * noise.get_noise_2d(x, y)
				var a := clampf((1.0 - d) * 1.6, 0.0, 1.0) * lump
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
		image.generate_mipmaps()
		_puff_texture = ImageTexture.create_from_image(image)
	return _puff_texture


## Lit, soft-edged billboard material for dust and smoke.
static func puff_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = puff_texture()
	material.roughness = 1.0
	material.proximity_fade_enabled = true
	material.proximity_fade_distance = 0.8
	material.disable_receive_shadows = true
	return material


func _ready() -> void:
	_car = get_parent() as DHVehicle
	if _car == null:
		return
	_dust = _make_dust()
	add_child(_dust)
	_sparks = _make_sparks()
	add_child(_sparks)
	_car.impacted.connect(_on_impacted)


const UPDATE_INTERVAL := 1.0 / 20.0
# Staggered so the cars don't all update on the same frame (from the
# instance id, so effects never draw from the gameplay RNG).
var _update_timer := fposmod(get_instance_id() * 0.618034, 1.0) * UPDATE_INTERVAL


func _process(delta: float) -> void:
	if _car == null:
		return
	_update_timer -= delta
	if _update_timer > 0.0:
		return
	_update_timer = UPDATE_INTERVAL
	# Dust: speed on dirt, plus a lot more when the tyres slide.
	var on_dirt := 0
	var on_asphalt := 0
	var slide := 0.0
	for wheel in 4:
		if _car.is_wheel_in_contact(wheel):
			var surface := _car.get_wheel_surface(wheel)
			if surface == SURFACE_PACKED_DIRT or surface == SURFACE_LOOSE_DIRT:
				on_dirt += 1
				var slip := _car.get_wheel_slip(wheel)
				slide = maxf(slide, absf(slip.x) * 0.8 + absf(slip.y) * 2.0)
			elif surface == SURFACE_ASPHALT:
				on_asphalt += 1
				var slip := _car.get_wheel_slip(wheel)
				slide = maxf(slide, absf(slip.x) * 0.8 + absf(slip.y) * 1.5)
	var speed := _car.linear_velocity.length()
	var amount := 0.0
	if on_dirt > 0:
		amount = clampf(speed / 22.0, 0.0, 0.7) + clampf(slide, 0.0, 1.0) * 0.6
		amount *= on_dirt / 4.0
	elif on_asphalt > 0 and speed > 1.0:
		# Rubber only smokes when it's really sliding.
		amount = clampf((slide - 0.35) * 1.4, 0.0, 1.0)
	if amount > 0.05 and _smoking != (on_dirt == 0):
		_smoking = on_dirt == 0
		(_dust.process_material as ParticleProcessMaterial).color_ramp = _fade(SMOKE_COLOR if _smoking else DUST_COLOR)
	# Only touch the emitter on real changes: setting emitting re-arms it
	# every time, which starves the emission.
	amount = snappedf(clampf(amount, 0.0, 1.0), 0.1)
	if not is_equal_approx(_dust.amount_ratio, amount):
		_dust.amount_ratio = amount
	var want := amount > 0.05
	if _dust.emitting != want:
		_dust.emitting = want


static func _fade(color: Color) -> GradientTexture1D:
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	fade.add_point(0.15, color)
	var texture := GradientTexture1D.new()
	texture.gradient = fade
	return texture


func _make_dust() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "Dust"
	particles.amount = maxi(4, int(56 * density))
	particles.lifetime = 2.4
	particles.local_coords = false
	particles.emitting = false
	particles.position = Vector3(0.0, -0.55, 1.6)  # behind the rear axle
	particles.visibility_aabb = AABB(Vector3(-12, -3, -12), Vector3(24, 10, 24))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.9, 0.1, 0.4)
	process.direction = Vector3(0.0, 0.6, 1.0)
	process.spread = 35.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 2.5
	process.inherit_velocity_ratio = 0.25
	process.gravity = Vector3(0.0, 0.25, 0.0)
	process.damping_min = 1.2
	process.damping_max = 2.0
	process.scale_min = 0.8
	process.scale_max = 1.4
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	process.color_ramp = _fade(DUST_COLOR)
	process.angle_min = -180.0
	process.angle_max = 180.0
	particles.process_material = process
	if _dust_mesh == null:
		_dust_mesh = QuadMesh.new()
		_dust_mesh.size = Vector2(2.2, 2.2)
		_dust_mesh.material = puff_material()
	particles.draw_pass_1 = _dust_mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


func _make_sparks() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "Sparks"
	particles.amount = maxi(8, int(40 * density))
	particles.lifetime = 0.6
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.local_coords = false
	particles.emitting = false
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 75.0
	process.initial_velocity_min = 4.0
	process.initial_velocity_max = 11.0
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.particle_flag_align_y = true
	process.scale_min = 0.6
	process.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.85, 0.5))
	fade.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	process.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	process.collision_bounce = 0.3
	particles.process_material = process
	particles.collision_base_size = 0.02
	if _spark_mesh == null:
		_spark_mesh = BoxMesh.new()
		_spark_mesh.size = Vector3(0.015, 0.14, 0.015)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(4.0, 2.4, 1.0)  # HDR so it blooms
		_spark_mesh.material = material
	particles.draw_pass_1 = _spark_mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


func _on_impacted(local_point: Vector3, local_normal: Vector3, impulse: float, _damage: float) -> void:
	# Only real metal-on-metal hits throw sparks, scaled by how hard.
	if impulse < 6000.0:
		return
	_sparks.global_position = _car.to_global(local_point)
	var away := (_car.global_basis * -local_normal).normalized()
	var process := _sparks.process_material as ParticleProcessMaterial
	process.direction = (away + Vector3.UP * 0.8).normalized()
	_sparks.amount_ratio = clampf(impulse / 30000.0, 0.3, 1.0)
	_sparks.restart()


## A short burst where something drags on the ground (a hanging bumper or
## tailpipe), car local.
func drag_sparks(local_point: Vector3) -> void:
	_sparks.global_position = _car.to_global(local_point)
	var process := _sparks.process_material as ParticleProcessMaterial
	process.direction = Vector3.UP
	_sparks.amount_ratio = 0.3
	_sparks.restart()
