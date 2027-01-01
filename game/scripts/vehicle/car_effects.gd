# SPDX-License-Identifier: GPL-3.0-or-later
# Particle effects for one car: clods and spatter flung off the tyres on wet
# clay (more when sliding or spinning), a little dust off the dry cushion,
# clumps, grains and a little powder off the snow, tyre smoke on asphalt, and sparks where metal hits metal. The particles are
# lit, so they catch the tower lamps and fade into the dark between them.
class_name CarEffects
extends Node3D

const SURFACE_PACKED_DIRT := 1
const SURFACE_LOOSE_DIRT := 0
const SURFACE_DAMP := 2
const SURFACE_ASPHALT := 7
const SURFACE_WET_ASPHALT := 11
## How much each kind of snow gives up.
const POWDER := {8: 0.55, 9: 1.0}
## How much mud each kind of clay gives up; the track is watered, so even the
## packed groove throws plenty.
const MUDDINESS := {SURFACE_LOOSE_DIRT: 0.4, SURFACE_PACKED_DIRT: 0.85, SURFACE_DAMP: 1.0}
const WHEELS := 4
const FRONT_WHEELS := 2
## m/s. The body stops most of what comes off faster, so mud stays about
## roof height at most instead of raining from the sky.
const FASTEST_THROW := 17.0
const DUST_COLOR := Color(0.36, 0.27, 0.2, 0.17)
const SMOKE_COLOR := Color(0.78, 0.78, 0.8, 0.32)
const PUFF_BACKLIGHT := Color(0.75, 0.75, 0.75)
const SPRAY_COLOR := Color(0.62, 0.66, 0.72, 0.2)
const SNOW_COLOR := Color(0.84, 0.94, 1.0, 0.14)
## Snow is ice: most of it flies in clumps and grains and drops straight back.
## This much of it is fine enough to hang, and not for long.
const HANGING_SNOW := 0.2
const SNOW_LIFETIME := 1.1
## Share of the tread's speed that loose snow leaves with: it crumbles off the
## tyre, and the air under the car carries it along for a bit.
const SNOW_DRAG := 0.4
## Snow is looser than clay: this much more of it comes off.
const SNOW_CLUMPS := 1.7
const HAZE_CARRIED := 0.25
const SNOW_CARRIED := 0.6
const SNOW_SINKS := Vector3(0.0, -1.8, 0.0)
const SNOW_SHADES := [Color(0.62, 0.68, 0.76), Color(0.92, 0.95, 1.0)]
const BIGGEST_CLOD := 2.3
const CLOD_SHADES := [Color(0.02, 0.011, 0.006), Color(0.075, 0.04, 0.022)]
const SPATTER_SHADES := [Color(0.055, 0.033, 0.021, 1.0), Color(0.13, 0.08, 0.052, 0.95)]

static var _puff_texture: Texture2D
static var _dust_mesh: QuadMesh
static var _spark_mesh: BoxMesh
static var _clod_mesh: ArrayMesh
static var _shard_mesh: ArrayMesh
static var _spatter_mesh: QuadMesh
static var _spatter_texture: Texture2D
static var _snow_mesh: QuadMesh

## Scales particle counts (Settings lowers it on the Deck preset).
static var density := 1.0
## Rain keeps the dust down (set by FairDressing).
static var raining := false

var _car: DHVehicle
var _dust: GPUParticles3D
var _sparks: GPUParticles3D
var _clods: GPUParticles3D
var _spatter: GPUParticles3D
var _glass: GPUParticles3D
## Lamps broken so far: nose, tail.
var _broken := Vector2i.ZERO
var _battered := Vector2.ZERO
## What the haze behind the car is made of just now.
var _haze_color := DUST_COLOR
var _throws_snow := false
## Where the tyres throw from, and which way: driving on, and in reverse.
var _points: ImageTexture
var _aims: Array[ImageTexture] = []
var _reversing := false
## Whether the points were read with the car standing on its wheels: until
## then they hang at the end of their springs.
var _standing := false
## Seconds dust hangs, and what lifts it.
var _dust_lifetime := 0.0
var _dust_lift := Vector3.ZERO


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
	# Lamps behind it shine through, so a plume glows against the floodlights.
	material.backlight_enabled = true
	material.backlight = PUFF_BACKLIGHT
	return material


func _ready() -> void:
	_car = get_parent() as DHVehicle
	if _car == null:
		return
	_read_tyres()
	_dust = _make_dust()
	add_child(_dust)
	_dust_lifetime = _dust.lifetime
	_dust_lift = (_dust.process_material as ParticleProcessMaterial).gravity
	_clods = _make_mud("Clods", 180, 1.0, _clod_draw_mesh())
	add_child(_clods)
	_spatter = _make_mud("Spatter", 260, 0.6, _spatter_draw_mesh())
	add_child(_spatter)
	_sparks = _make_sparks()
	add_child(_sparks)
	_glass = _make_glass()
	add_child(_glass)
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
	_update_lamps()
	var mud := 0.0
	var dust := 0.0
	var smoke := 0.0
	var spin := 0.0
	var snowy := false
	var spray := false
	var speed := _car.linear_velocity.length()
	for wheel in WHEELS:
		if not _car.is_wheel_in_contact(wheel):
			continue
		var slip := _car.get_wheel_slip(wheel)
		var surface := _car.get_wheel_surface(wheel)
		snowy = snowy or POWDER.has(surface)
		spray = spray or surface == SURFACE_WET_ASPHALT
		var thrown := thrown_up(surface, speed, slip, raining)
		mud += thrown.x / WHEELS
		dust += thrown.y / WHEELS
		if surface == SURFACE_PACKED_DIRT and not raining and Photoreal.on("dust"):
			dust += thrown.x * PhotoDust.OFF_PACKED_CLAY / WHEELS
		smoke = maxf(smoke, thrown.z)
		spin = maxf(spin, absf(slip.x))
	if snowy:
		mud = maxf(mud, dust * SNOW_CLUMPS)
		dust *= HANGING_SNOW
	if not _standing and range(WHEELS).all(_car.is_wheel_in_contact):
		_standing = true
		_read_tyres()
	if mud > 0.05 and snowy != _throws_snow:
		_throw_snow(snowy)
	if mud > 0.05:
		# Mud leaves the tread at the speed the tread is turning.
		var tread := clampf(maxf(speed * (1.0 + minf(spin, 1.0)), minf(spin, 1.5) * 6.0), 1.5, FASTEST_THROW)
		_face(_car.get_forward_speed() < -0.5)
		if snowy:
			tread *= SNOW_DRAG
		_aim_mud(_clods, tread, 0.2, 0.75)
		_aim_mud(_spatter, tread, 0.15, 1.3 if snowy else 0.7)
	_run(_clods, mud)
	_run(_spatter, mud)
	var haze := maxf(dust, smoke)
	var color := SMOKE_COLOR if smoke > dust else (SNOW_COLOR if snowy else (SPRAY_COLOR if spray else DUST_COLOR))
	if Photoreal.on("dust"):
		color = PhotoDust.color_of(color)
	if haze > 0.05 and _haze_color != color:
		_haze_color = color
		(_dust.process_material as ParticleProcessMaterial).color_ramp = fade(color)
	_run(_dust, haze)


## Snow or mud off the tyres from now on.
func _throw_snow(snow: bool) -> void:
	_throws_snow = snow
	# Snow crumbles: no lumps as big as clay's.
	(_clods.process_material as ParticleProcessMaterial).scale_max = 1.5 if snow else BIGGEST_CLOD
	(_clods.process_material as ParticleProcessMaterial).color_initial_ramp = _between(SNOW_SHADES if snow else CLOD_SHADES)
	(_spatter.process_material as ParticleProcessMaterial).color_initial_ramp = _between(SNOW_SHADES if snow else SPATTER_SHADES)
	if Photoreal.on("dust"):
		_spatter.draw_pass_1 = _snow_draw_mesh() if snow else _spatter_draw_mesh()
	(_dust.process_material as ParticleProcessMaterial).inherit_velocity_ratio = SNOW_CARRIED if snow else HAZE_CARRIED
	_dust.lifetime = SNOW_LIFETIME if snow else _dust_lifetime
	(_dust.process_material as ParticleProcessMaterial).gravity = SNOW_SINKS if snow else _dust_lift


static func _between(shades: Array) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.set_color(0, shades[0])
	gradient.set_color(1, shades[1])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


## Cracks and breaks the lamps as the ends of the car get hammered.
func _update_lamps() -> void:
	var battered := Vector2(1.0 - _car.get_zone_health(Car.Zone.FRONT) / 100.0, 1.0 - _car.get_zone_health(Car.Zone.REAR) / 100.0)
	if battered.is_equal_approx(_battered):
		return
	_battered = battered
	var lenses := _car.get_node_or_null(^"Details/Lamps") as MeshInstance3D
	if lenses == null:
		return
	lenses.set_instance_shader_parameter("battered", battered)
	var broken := Vector2i(lamps_broken(battered.x), lamps_broken(battered.y))
	var bounds := lenses.get_aabb()
	if broken.x > _broken.x:
		_burst_glass(Vector3(0.0, bounds.get_center().y, bounds.position.z))
	if broken.y > _broken.y:
		_burst_glass(Vector3(0.0, bounds.get_center().y, bounds.end.z))
	_broken = broken


## How many of the two lamps at one end are gone when it's this battered
## (0-1). The lamp shader and CarLights.strength go by the same figures.
static func lamps_broken(battered: float) -> int:
	return 2 if battered > 0.88 else (1 if battered > 0.55 else 0)


func _burst_glass(at: Vector3) -> void:
	_glass.position = at
	(_glass.process_material as ParticleProcessMaterial).direction = Vector3(0.0, 0.7, signf(at.z))
	_glass.restart()


## Splinters of lamp glass that glint as they turn.
func _make_glass() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "Glass"
	particles.amount = maxi(8, int(48 * density))
	particles.lifetime = 1.3
	particles.one_shot = true
	particles.explosiveness = 0.97
	particles.local_coords = false
	particles.emitting = false
	particles.visibility_aabb = AABB(Vector3(-6, -3, -6), Vector3(12, 8, 12))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.75, 0.06, 0.03)
	process.spread = 55.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 5.0
	process.inherit_velocity_ratio = 0.7
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.particle_flag_rotate_y = true
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.angular_velocity_min = -900.0
	process.angular_velocity_max = 900.0
	process.scale_min = 0.4
	process.scale_max = 1.3
	process.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	process.collision_bounce = 0.25
	process.collision_friction = 0.4
	particles.process_material = process
	particles.collision_base_size = 0.015
	if _shard_mesh == null:
		_shard_mesh = _make_shards()
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.85, 0.9, 0.92)
		material.metallic = 0.85
		material.roughness = 0.12
		material.emission_enabled = true
		material.emission = Color(0.5, 0.55, 0.6)
		material.emission_energy_multiplier = 0.25
		_shard_mesh.surface_set_material(0, material)
	particles.draw_pass_1 = _shard_mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


## Three uneven slivers a little apart, each lying its own way.
static func _make_shards() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var prism := PrismMesh.new()
		prism.left_to_right = [0.1, 0.8, 0.45][i]
		prism.size = [Vector3(0.016, 0.034, 0.003), Vector3(0.026, 0.018, 0.003), Vector3(0.012, 0.022, 0.003)][i]
		var lie := Basis.from_euler([Vector3(1.1, 0.4, 0.7), Vector3(-0.5, 2.0, 2.3), Vector3(0.3, 4.1, -1.4)][i])
		st.append_from(prism, 0, Transform3D(lie, [Vector3(0.05, 0.02, 0.0), Vector3(-0.04, 0.05, 0.03), Vector3(0.0, -0.05, -0.05)][i]))
	return st.commit()


## What one tyre throws up, each 0-1: (mud, dust, powder or spray, rubber smoke).
static func thrown_up(surface: int, speed: float, slip: Vector2, rain := false) -> Vector3:
	var slide := absf(slip.x) * 0.8 + absf(slip.y) * 1.8
	if surface == SURFACE_ASPHALT:
		# Rubber only smokes when it's really sliding.
		return Vector3(0.0, 0.0, clampf((slide - 0.35) * 1.4, 0.0, 1.0) if speed > 1.0 else 0.0)
	if surface == SURFACE_WET_ASPHALT:
		# Water off the tread, whether it slides or not.
		return Vector3(0.0, clampf((speed - 4.0) / 16.0, 0.0, 1.0), 0.0)
	var work := clampf(speed / 22.0, 0.0, 0.7) + clampf(slide, 0.0, 1.0) * 0.7
	if POWDER.has(surface):
		return Vector3(0.0, minf(work * POWDER[surface], 1.0), 0.0)
	if not MUDDINESS.has(surface):
		return Vector3.ZERO
	var dry := 1.0 if surface == SURFACE_LOOSE_DIRT and not rain else 0.0
	return Vector3(minf(work * MUDDINESS[surface], 1.0), minf(work * dry, 1.0) * 0.6, 0.0)


static func _aim_mud(particles: GPUParticles3D, tread: float, slowest: float, fastest: float) -> void:
	var process := particles.process_material as ParticleProcessMaterial
	process.initial_velocity_min = tread * slowest
	process.initial_velocity_max = tread * fastest


## Only touches the emitter on real changes: setting emitting re-arms it every
## time, which starves the emission.
static func _run(particles: GPUParticles3D, amount: float) -> void:
	amount = snappedf(clampf(amount, 0.0, 1.0), 0.1)
	if not is_equal_approx(particles.amount_ratio, amount):
		particles.amount_ratio = amount
	var want := amount > 0.05
	if particles.emitting != want:
		particles.emitting = want


## Comes on quickly and thins out to nothing.
static func fade(color: Color) -> GradientTexture1D:
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	fade.add_point(0.15, color)
	var texture := GradientTexture1D.new()
	texture.gradient = fade
	return texture


const POINTS := 48


## Where mud and snow leave the car: the trailing half of each tyre, a little
## more off the driven rears. Half of it is squeezed out sideways where the
## tread meets the ground, in plain sight; the rest flies back under the car.
func _read_tyres() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var places := Image.create(POINTS, 1, false, Image.FORMAT_RGBF)
	var onward := Image.create(POINTS, 1, false, Image.FORMAT_RGBF)
	var reverse := Image.create(POINTS, 1, false, Image.FORMAT_RGBF)
	for i in POINTS:
		var wheel := i % WHEELS
		if wheel < FRONT_WHEELS and i % 16 < WHEELS:
			wheel += FRONT_WHEELS
		var hub: Vector3 = _car.get_wheel_transform(wheel).origin
		# Off the back of the tread, clear of the ground it would stick to.
		var turn := rng.randf_range(0.5, 1.5)
		var across := rng.randf_range(-1.0, 1.0)
		var at := hub + Vector3(across * 0.11, -cos(turn) * _car.wheel_radius, sin(turn) * _car.wheel_radius)
		var outward := signf(hub.x)
		var out := outward * (0.15 + 0.7 * maxf(across * outward, 0.0))
		if (i / WHEELS) % 2 == 0:
			at = hub + Vector3(outward * rng.randf_range(0.13, 0.19), -_car.wheel_radius * 0.9, rng.randf_range(0.0, 0.8) * _car.wheel_radius)
			out = outward * rng.randf_range(0.7, 1.4)
		places.set_pixel(i, 0, Color(at.x, at.y, at.z))
		for way: Array in [[onward, 1.0], [reverse, -1.0]]:
			var aim := Vector3(out, 0.3, way[1]).normalized()
			(way[0] as Image).set_pixel(i, 0, Color(aim.x, aim.y, aim.z))
	if _points != null:
		_points.update(places)
		return
	_points = ImageTexture.create_from_image(places)
	_aims = [ImageTexture.create_from_image(onward), ImageTexture.create_from_image(reverse)]


## Throws from the tyres, the way each bit of tread flings it.
func _throw_from_tyres(process: ParticleProcessMaterial) -> void:
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_DIRECTED_POINTS
	process.emission_point_texture = _points
	process.emission_normal_texture = _aims[0]
	process.emission_point_count = POINTS
	process.direction = Vector3.BACK  # along each point's own aim


func _face(reversing: bool) -> void:
	if reversing == _reversing:
		return
	_reversing = reversing
	for particles in [_clods, _spatter, _dust]:
		(particles.process_material as ParticleProcessMaterial).emission_normal_texture = _aims[1 if reversing else 0]


func _make_mud(title: String, count: int, lifetime: float, mesh: Mesh) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = title
	particles.amount = maxi(4, int(count * density))
	particles.lifetime = lifetime
	particles.fixed_fps = 0  # at 30 a second it starts metres behind the tyre
	particles.randomness = 0.6
	particles.local_coords = false
	particles.emitting = false
	particles.visibility_aabb = AABB(Vector3(-12, -3, -12), Vector3(24, 10, 24))
	var process := ParticleProcessMaterial.new()
	_throw_from_tyres(process)
	process.spread = 13.0
	process.inherit_velocity_ratio = 1.0
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.angle_min = -180.0
	process.angle_max = 180.0
	if mesh == _clod_mesh:
		process.scale_min = 0.3
		process.scale_max = BIGGEST_CLOD
		process.color_initial_ramp = _between(CLOD_SHADES)
		process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		particles.collision_base_size = 0.02
	else:
		process.scale_min = 0.5
		process.scale_max = 1.3
		process.color_initial_ramp = _between(SPATTER_SHADES)
		process.damping_min = 0.5
		process.damping_max = 2.0
		process.color_ramp = fade(Color.WHITE)
		var grow := Curve.new()
		grow.add_point(Vector2(0.0, 0.6))
		grow.add_point(Vector2(1.0, 1.0))
		var grow_texture := CurveTexture.new()
		grow_texture.curve = grow
		process.scale_curve = grow_texture
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


## A torn lump of clay: a faceted ball with its corners pushed about.
static func _clod_draw_mesh() -> ArrayMesh:
	if _clod_mesh == null and Photoreal.on("dust"):
		_clod_mesh = PhotoDust.clod()
	if _clod_mesh == null:
		var ball := SphereMesh.new()
		ball.radius = 0.03
		ball.height = 0.05
		ball.radial_segments = 6
		ball.rings = 3
		var arrays := ball.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			var at := points[index]
			# From the position, so shared corners move together.
			st.add_vertex(at * (1.0 + 0.35 * sin(at.x * 310.0 + at.y * 170.0 + at.z * 230.0)))
		st.generate_normals()
		_clod_mesh = st.commit()
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.8
		material.metallic_specular = 0.2
		_fade_at_the_lens(material)
		_clod_mesh.surface_set_material(0, material)
	return _clod_mesh


## Mud flying right past the camera would fill the view.
static func _fade_at_the_lens(material: StandardMaterial3D) -> void:
	material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	material.distance_fade_min_distance = 1.0
	material.distance_fade_max_distance = 2.5


## A burst of droplets on one card. It faces the camera: cards laid along
## their flight vanish edge-on from behind, where the player looks from.
static func _spatter_draw_mesh() -> QuadMesh:
	if _spatter_mesh == null and Photoreal.on("dust"):
		_spatter_mesh = PhotoDust.spatter()
	if _spatter_mesh == null:
		_spatter_mesh = QuadMesh.new()
		_spatter_mesh.size = Vector2(0.55, 0.55)
		var material := puff_material()
		material.albedo_texture = spatter_texture()
		_fade_at_the_lens(material)
		material.metallic_specular = 0.08
		material.disable_receive_shadows = false
		material.proximity_fade_distance = 0.15
		_spatter_mesh.material = material
	return _spatter_mesh


static func _snow_draw_mesh() -> QuadMesh:
	if _snow_mesh == null:
		_snow_mesh = PhotoDust.spatter(true)
	return _snow_mesh


static func spatter_texture() -> Texture2D:
	if _spatter_texture == null:
		const SIZE := 192
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var alpha := PackedFloat32Array()
		alpha.resize(SIZE * SIZE)
		for drop in 70:
			# Thick in the middle; mostly fine, a few bigger.
			var out := Vector2.from_angle(rng.randf() * TAU) * pow(rng.randf(), 0.7) * 0.42
			var center := (out + Vector2.ONE * 0.5) * SIZE
			var radius := 1.2 + 4.5 * pow(rng.randf(), 4.0)
			var length := radius * rng.randf_range(1.0, 2.0)
			for y in range(maxi(0, int(center.y - length - 1)), mini(SIZE, int(center.y + length + 2))):
				for x in range(maxi(0, int(center.x - radius - 1)), mini(SIZE, int(center.x + radius + 2))):
					var from_center := Vector2((x - center.x) / radius, (y - center.y) / length).length()
					var edge := (1.0 - from_center) * radius + 0.5
					alpha[y * SIZE + x] = maxf(alpha[y * SIZE + x], clampf(edge, 0.0, 1.0) * 0.9)
		var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for y in SIZE:
			for x in SIZE:
				# A breath of fine spray behind the drops.
				var d := Vector2(x - SIZE * 0.5, y - SIZE * 0.5).length() / (SIZE * 0.5)
				var mist := 0.3 * clampf(1.0 - d * 1.1, 0.0, 1.0)
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, maxf(alpha[y * SIZE + x], mist)))
		image.generate_mipmaps()
		_spatter_texture = ImageTexture.create_from_image(image)
	return _spatter_texture


func _make_dust() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = "Dust"
	particles.amount = maxi(4, int(56 * density))
	particles.lifetime = 2.4
	particles.fixed_fps = 0
	particles.local_coords = false
	particles.emitting = false
	particles.visibility_aabb = AABB(Vector3(-12, -3, -12), Vector3(24, 10, 24))
	var process := ParticleProcessMaterial.new()
	_throw_from_tyres(process)
	process.spread = 30.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 2.5
	process.inherit_velocity_ratio = HAZE_CARRIED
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
	process.color_ramp = fade(DUST_COLOR)
	process.angle_min = -180.0
	process.angle_max = 180.0
	particles.process_material = process
	if _dust_mesh == null:
		_dust_mesh = QuadMesh.new()
		_dust_mesh.size = Vector2(2.2, 2.2)
		_dust_mesh.material = PhotoDust.material() if Photoreal.on("dust") else puff_material()
	if Photoreal.on("dust"):
		PhotoDust.billow(particles, density)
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
