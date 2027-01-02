# SPDX-License-Identifier: GPL-3.0-or-later
# The county fair, built around a RaceTrack: the sky and sun or moon for the
# time of day and weather (see Conditions),
# light towers over the track, a grandstand with a crowd, string lights on
# the wall, tyre stacks, an infield, food booths and a turning Ferris wheel.
# Purely visual: no collision except what the track itself provides.
# Repeated things are MultiMeshes so this stays cheap (120 fps target, and a
# Steam Deck as a client).
class_name FairDressing
extends Node3D

@export var track_path := NodePath("../Track")
@export var environment_path := NodePath("../WorldEnvironment")
@export var moon_path := NodePath("../Sun")
## Light towers around the track.
@export var tower_count := 8

const BULB_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float brightness = 3.0;
void fragment() {
	ALBEDO = COLOR.rgb * brightness;
}
"""

var daytime := Conditions.Daytime.NIGHT
## The track's.
var weather := Conditions.Weather.CLEAR
## What that looks like: Conditions.look().
var _look := {}
var _track: RaceTrack
var _wheel: Node3D
## The photoreal trial's, where there is an infield.
var _infield: PhotorealInfield
## For shadows too small for the engine's own (PhotoGround.light).
var _toward_sun := Vector3.UP
var _sun_share := 0.0
var _bulb_material: ShaderMaterial
var _gondolas: Array[MultiMeshInstance3D] = []


static func bulb_shader() -> Shader:
	var shader := Shader.new()
	shader.code = BULB_SHADER
	return shader


func _ready() -> void:
	_track = get_node_or_null(track_path) as RaceTrack
	if _track == null:
		return
	_bulb_material = ShaderMaterial.new()
	_bulb_material.shader = PhotorealFairground.BULB if PhotorealFair.on() else bulb_shader()
	weather = _track.weather
	_look = Conditions.look(daytime, weather)
	if _snowy():
		_look.sun_energy = minf(_look.sun_energy, _look.get("snow_sun", INF))
	CarLights.lit = not Conditions.is_light(daytime, weather)
	CarLights.haze = [0.0, 0.4, 1.0][weather]
	CarEffects.raining = _track.is_raining() and not _snowy()
	RenderingServer.global_shader_parameter_set("dh_wet", 1.0 if CarEffects.raining else 0.0)
	PhotorealCar.under_lamps(_look.lamps)
	_set_sky()
	# Ground for sparks and debris particles to bounce on.
	var floor_collision := GPUParticlesCollisionBox3D.new()
	floor_collision.size = Vector3(800.0, 2.0, 800.0)
	floor_collision.position = Vector3(0.0, -1.0, 0.0)
	add_child(floor_collision)
	_build_infield()
	if weather != Conditions.Weather.FOG:  # nobody would see it
		var countryside := Countryside.new()
		add_child(countryside)
		countryside.build(_track, _look, _snowy(), _light_budget() >= 64)
		if PhotoSky.wanted() and Photoreal.on("ground"):
			countryside.deepen(daytime, weather, _snowy(), panorama_direction(_look.sun))
	PhotorealCrowd.season = PhotorealCrowd.Season.WINTER if _snowy() else (PhotorealCrowd.Season.RAIN if _track.is_raining() else PhotorealCrowd.Season.SUMMER)
	_build_towers()
	_build_catch_fence()
	_build_string_lights()
	_build_parking()
	_build_tyre_stacks()
	_build_grandstand()
	if Photoreal.on("light") and _look.lamps > 0.0:
		_light_the_straight()
	if Photoreal.on("light") and weather == Conditions.Weather.CLEAR and daytime != Conditions.Daytime.NIGHT:
		_light_from_the_track()
	_build_booths()
	_build_props()
	_build_ferris_wheel()
	if PhotorealFair.on():
		PhotorealFair.set_winter(_snowy())
		if _infield != null:
			_infield.furnish(self, _look.lamps if _light_budget() >= 16 else 0.0)
		_build_clutter()
		if daytime == Conditions.Daytime.NIGHT:
			_spare_the_lamps()
	if _snowy():
		_build_christmas()
	elif _track.is_raining():
		var rain := Rainfall.new()
		add_child(rain)
		rain.build(1.0 - _look.lamps)
	_build_reflections()


func _snowy() -> bool:
	return _track.paving == RaceTrack.Paving.SNOW


func _build_christmas() -> void:
	var christmas := ChristmasDressing.new()
	christmas.name = "Christmas"
	christmas.lit_by_lamps = _look.lamps > 0.0
	add_child(christmas)
	# Dimmer than the summer ones, or red and green both burn out to white.
	_set_bulbs(2.0)
	christmas.build(_track, _bulb_material, _light_budget() >= 16, _track.is_raining())
	for booth in find_children("Booth*", "Node3D", false, false):
		christmas.add_slab(booth, Vector3(4.3, 0.16, 3.2), Transform3D(Basis.IDENTITY, Vector3(0.0, 2.68, 0.1)))
	var stand := _track.stand()
	var along: Vector3 = (stand.back as Vector3).cross(Vector3.UP)
	christmas.add_slab(christmas, Vector3(STAND_TIERS * 1.2 + 2.1, 0.18, stand.length + 2.1), Transform3D(
		Basis.looking_at(along, Vector3.UP), stand.front + stand.back * STAND_TIERS * 0.6 + Vector3.UP * (_seat_height(STAND_TIERS) + (3.72 if PhotorealFair.on() else 3.64))))


func _process(delta: float) -> void:
	if _wheel != null:
		_wheel.rotate_object_local(Vector3.FORWARD, delta * 0.08)
		if not _gondolas.is_empty():
			PhotorealFairground.hang_gondolas(_gondolas, _wheel.rotation.z)


# --- Sky and light ---------------------------------------------------------------

## How thick the air round the lamps is, by weather. Neither the sky nor the
## ground shows it, so much of it cuts everything far off out in pale grey.
const LAMPLIT_HAZE := [0.0004, 0.0004, 0.006]
const PHOTOREAL_HAZE := [0.00006, 0.00012, 0.006]
## How much light spills round whatever burns out white: a soft edge, no halo.
const GLOW := 0.16
## Share of their light the sun and the floodlights mirror in paint and wet
## clay. Each is one point to the engine, where a real one is a wide source
## whose mirror image is spread out and far dimmer.
## Where the glare round the moon starts in the photo of the night sky.
const MOON_BLOT := 0.05
## The darker photoreal sky shows more of the haze round the moon.
const PHOTOREAL_MOON_BLOT := 0.012
const SUN_SHINE := 0.5
const TOWER_SHINE := 0.22


func _set_sky() -> void:
	var panorama: Texture2D = load(_look.sky)
	var world := get_node_or_null(environment_path) as WorldEnvironment
	if world != null and world.environment != null:
		var env := world.environment.duplicate() as Environment
		var sky := Sky.new()
		sky.sky_material = Countryside.sky(panorama, _look.sky_energy, _look.lowered)
		if weather == Conditions.Weather.CLEAR and daytime == Conditions.Daytime.NIGHT:
			(sky.sky_material as ShaderMaterial).set_shader_parameter("blot", PHOTOREAL_MOON_BLOT if Photoreal.on("light") else MOON_BLOT)
		sky.radiance_size = Sky.RADIANCE_SIZE_256
		if PhotoSky.wanted() and Photoreal.on("light"):
			PhotoSky.dress(sky.sky_material, daytime, weather, panorama_direction(_look.sun))
			add_child(PhotoSky.Drift.new(sky.sky_material))
		if Photoreal.on("light") and weather == Conditions.Weather.CLEAR:
			(sky.sky_material as ShaderMaterial).set_shader_parameter("ground", _ground_light())
			(sky.sky_material as ShaderMaterial).set_shader_parameter("brightest", 65504.0 if daytime == Conditions.Daytime.NIGHT else 8.0)
		env.sky = sky
		env.background_mode = Environment.BG_SKY
		# Image-based ambient and reflections from the real sky.
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = _look.ambient
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.0
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_light_color = _look.fog_color
		env.fog_density = _look.fog
		env.fog_sky_affect = _look.fog_over_sky
		env.fog_aerial_perspective = 0.5
		if weather == Conditions.Weather.FOG:
			# Thick enough to hide the sky, which still lights the place.
			env.background_mode = Environment.BG_COLOR
			env.background_color = env.fog_light_color
			env.fog_aerial_perspective = 0.0
		var ground := SurfaceMaterials.fairground(_snowy())
		ground.set_shader_parameter("horizon_energy", 0.0)  # Countryside is out there
		var grounds: Array[ShaderMaterial] = [ground, SurfaceMaterials.infield()]
		if Photoreal.on("ground") and not _snowy():
			grounds.append(PhotoGround.embankment())
			# The wall's material outlives the round: no clay on it beside asphalt.
			SurfaceMaterials.wall().set_shader_parameter("dust", PhotoGround.DRY_CLAY * 0.8 if PhotoGround.covers(_track.paving) else Vector3.ZERO)
		for material in grounds:
			if material.shader != null:
				SurfaceMaterials.fog_over(material, weather == Conditions.Weather.FOG)
			material.set_shader_parameter("fog_color", env.fog_light_color)
			material.set_shader_parameter("fog_density", env.fog_density)
			material.set_shader_parameter("fog_sky_affect", env.fog_sky_affect)
		# Haze around the tower lamps (Settings turns it off on lower presets).
		env.volumetric_fog_enabled = _look.lamps >= 0.5
		env.volumetric_fog_density = LAMPLIT_HAZE[weather]
		if Photoreal.on("light"):
			# A glow round the lamps, not a veil over what's far off. It adds
			# up over a whole infield: four times this much turned the stand
			# and the barns beyond it into one pale grey.
			env.volumetric_fog_density = PHOTOREAL_HAZE[weather]
		env.volumetric_fog_albedo = Color(0.85, 0.85, 0.85)
		env.volumetric_fog_anisotropy = 0.55
		env.volumetric_fog_length = 160.0
		env.volumetric_fog_ambient_inject = 0.0
		if Photoreal.on("light") and weather == Conditions.Weather.FOG and daytime != Conditions.Daytime.NIGHT:
			# Fog hides the sky but is lit by it, or it's black away from the lamps.
			env.volumetric_fog_ambient_inject = 1.0
		# Lamplit fog hides the sky as well, or it would stay black over pale ground.
		env.volumetric_fog_sky_affect = 1.0 if weather == Conditions.Weather.FOG else 0.0
		env.glow_enabled = true
		env.glow_intensity = GLOW
		env.glow_hdr_threshold = 1.0
		env.glow_bloom = 0.0
		env.ssao_enabled = true
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
		if Photoreal.on("light"):
			# Deeper under the cars and along the walls, or they seem to float.
			env.ssao_radius = 1.6
			env.ssao_intensity = 2.8
			env.ssao_light_affect = 0.1
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.ssil_enabled = true
		env.adjustment_enabled = true
		env.adjustment_contrast = _look.contrast
		env.adjustment_saturation = _look.get("saturation", 1.04)
		world.environment = env
	var sun := get_node_or_null(moon_path) as DirectionalLight3D
	if sun != null:
		sun.light_color = _look.sun_color
		sun.light_energy = _look.sun_energy
		sun.light_specular = SUN_SHINE
		# Behind cloud there's nothing sharp enough to cast one.
		sun.shadow_enabled = weather == Conditions.Weather.CLEAR
		if Photoreal.on("light"):
			# As wide as the real sun: shadows blur with the distance they fall.
			sun.light_angular_distance = 0.53
		# Only the lamps should light the haze; moonlit fog builds a grey wall.
		sun.light_volumetric_fog_energy = 0.0
		var toward := panorama_direction(_look.sun)
		sun.global_basis = Basis.looking_at(-toward, Vector3.UP if absf(toward.y) < 0.99 else Vector3.FORWARD)
		if Photoreal.on("ground"):
			PhotoGround.spill(_track, NIGHT_SPILL if daytime == Conditions.Daytime.NIGHT else 0.0)
		_toward_sun = toward
		_sun_share = 1.0 if sun.shadow_enabled and _look.lamps < 1.0 else 0.0
		if PhotoGround.covers(_track.paving):
			var clay := (_track.get_node("TrackSurface") as MeshInstance3D).material_override as ShaderMaterial
			PhotoGround.light(clay, _toward_sun, _sun_share)


## What the sunlit ground round the track throws back up. Shadows, ruts and
## wet patches keep it to GROUND_SHARE of what bare flat ground would. (Not a
## Color: Godot would take it for sRGB on its way to the shader.)
func _ground_light() -> Vector4:
	const GROUND_SHARE := 0.6
	var bare: Color = {RaceTrack.Paving.SNOW: Color(0.75, 0.77, 0.8), RaceTrack.Paving.PAVED: Color(0.12, 0.12, 0.12)}.get(_track.paving, Color(0.225, 0.18, 0.142))
	var height := maxf(panorama_direction(_look.sun).y, 0.0)
	var light: Color = (_look.sun_color as Color).srgb_to_linear() * _look.sun_energy * height * GROUND_SHARE
	# The blue sky lights the ground as well, not the sun alone.
	light = light.lerp(Color.WHITE * light.get_luminance(), 0.35)
	return Vector4(bare.r * light.r, bare.g * light.g, bare.b * light.b, 0.0 if daytime == Conditions.Daytime.NIGHT else 1.0)


## The string lights, wheel and stand lamps at `level` when they're lit; in
## daylight they're coloured glass.
func _set_bulbs(level: float) -> void:
	_bulb_material.set_shader_parameter("brightness", level * lerpf(0.13, 1.0, _look.lamps))


## World direction of a point (u, v) in an equirectangular sky panorama, as
## Godot maps it (u = atan(x, -z) / TAU wrapped to 0-1, v = acos(y) / PI).
static func panorama_direction(uv: Vector2) -> Vector3:
	var azimuth := uv.x * TAU
	var polar := uv.y * PI
	return Vector3(sin(azimuth) * sin(polar), cos(polar), -cos(azimuth) * sin(polar))


# --- Ground ---------------------------------------------------------------------

func _build_infield() -> void:
	const CELL := 3.0
	var bounds := _track.bounds()
	var columns := ceili(bounds.size.x / CELL)
	var rows := ceili(bounds.size.y / CELL)
	var corners: Array[Vector3] = []
	var depths: Array[float] = []
	for row in rows + 1:
		for column in columns + 1:
			var at := Vector3(bounds.position.x + column * CELL, 0.0, bounds.position.y + row * CELL)
			var depth := _track.infield_depth(at)
			if depth < 0.0:
				# Under the wall or the track: pull it back to the infield's edge.
				var coords := _track.track_coords(at)
				var edge := _track.track_width * 0.5 + 0.6
				for side in [-1.0, 1.0]:
					if not _track.faces_out(coords.x, side) and absf(coords.y - side * edge) < CELL * 1.5:
						at = _track.point_at(coords.x, side * edge)
						depth = 0.0
						break
			corners.append(Vector3(at.x, 0.02, at.z))
			depths.append(depth)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var any := false
	for row in rows:
		for column in columns:
			var a := row * (columns + 1) + column
			for triangle in [[a, a + 1, a + columns + 1], [a + 1, a + columns + 2, a + columns + 1]]:
				if triangle.any(func(k): return depths[k] < 0.0) or triangle.all(func(k): return depths[k] == 0.0):
					continue
				any = true
				for k in triangle:
					# UV.x: 1 at the track's edge, where the grass wears away.
					st.set_uv(Vector2(1.0 - clampf(depths[k] / 40.0, 0.0, 1.0), 0.0))
					st.add_vertex(corners[k])
	if any and (Photoreal.on("ground") or PhotorealFair.on()):
		_infield = PhotorealInfield.of(_track, _snowy())
	if Photoreal.on("ground") and _light_budget() >= 16:
		var cover := PhotoCover.new()
		cover.name = "Grass"
		add_child(cover)
		cover.build(_track, _snowy(), _infield)
	if not any:
		return  # an arena has no infield
	st.generate_tangents()
	var mesh := MeshInstance3D.new()
	mesh.name = "Infield"
	mesh.mesh = st.commit()
	mesh.material_override = SurfaceMaterials.fairground(true) if _snowy() else SurfaceMaterials.infield()
	if Photoreal.on("ground"):
		_infield.show_on(mesh.material_override)
		PhotoGround.light(mesh.material_override, _toward_sun, _sun_share)
	add_child(mesh)
	if _light_budget() >= 16 and not _snowy() and not Photoreal.on("ground"):  # not on the Low and Deck presets
		var grass := InfieldGrass.new()
		grass.name = "Grass"
		add_child(grass)
		grass.build(_track)


# --- Reflections ----------------------------------------------------------------

## The venue itself in the paint and puddles (lamps, stand, wheel) instead of
## only the sky. Captured once.
func _build_reflections() -> void:
	var bounds := _track.bounds()
	var half := Vector3(bounds.size.x * 0.5 + 40.0, 40.0, bounds.size.y * 0.5 + 40.0)
	var probe := ReflectionProbe.new()
	probe.name = "VenueReflections"
	probe.size = half * 2.0
	probe.position = Vector3(bounds.get_center().x, 4.0, bounds.get_center().y)
	probe.origin_offset = Vector3.ZERO
	if Photoreal.on("car"):
		# Seen from the road: from the middle of the infield all there is below
		# is grass, and chrome looked like brass.
		probe.origin_offset = _track.point_at(_track.lap_length() * 0.25, 0.0) + Vector3.UP * 1.6 - probe.position
	probe.max_distance = 400.0
	probe.box_projection = false
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	add_child(probe)


# --- Light towers ---------------------------------------------------------------

const NIGHT_SPILL := 0.22
const TOWER_SPACING := 75.0
const MOST_LIT_TOWERS := 16
const MOST_TOWERS := 32
## Ultra's floodlights make pools of light, each brightest round its own tower
## with darker track between them, where headlights and shadows show. Half
## angle of the cone in degrees; the engine's edge exponent, under 1 so that the
## light dies away all the way out instead of near the rim; how far it reaches
## in metres, which is what keeps the pools apart, as the engine fades light out
## smoothly towards that; how fast it dies away with distance; times as bright at
## the lamp; and how far to the tower's own side of the centre line it's aimed
## (which leaves the infield darker). A narrower cone ended in an edge across
## the track that looked like a shadow, and left the ground under the farther
## towers black.
const ULTRA_TOWER_ANGLE := 68.0
const ULTRA_TOWER_EDGE := 0.7
const ULTRA_TOWER_REACH := 62.0
const ULTRA_TOWER_FALLOFF := 0.9
const ULTRA_TOWER_BOOST := 1.6
const ULTRA_TOWER_AIM := 3.0


func _build_towers() -> void:
	var settings := get_node_or_null("/root/Settings")
	var shadowed: int = settings.shadowed_lights() if settings != null else 0
	var ultra: bool = settings != null and settings.ultra()
	# A long lap needs more of them.
	tower_count = clampi(ceili(_track.lap_length() / TOWER_SPACING), tower_count, MOST_TOWERS)
	# So many that only the near ones are lit, on every preset.
	var fading := tower_count > MOST_LIT_TOWERS
	for i in tower_count:
		var spot_on_lap := _tower_place(_track.lap_length() * (i + 0.5) / tower_count - RaceTrack.RUN_UP)
		var distance := spot_on_lap.x
		var base := _track.point_at(distance, spot_on_lap.y)
		var toward_track := (_track.point_at(distance, 0.0) - base).normalized()
		var tower := Node3D.new()
		tower.name = "Tower%d" % i
		tower.position = base
		add_child(tower)
		if not PhotorealFair.on():
			_box(tower, Vector3(0.4, 18.0, 0.4), Vector3(0, 9.0, 0), Color(0.3, 0.3, 0.32))
		var head := Node3D.new()
		head.position = Vector3(0, 18.2, 0)
		tower.add_child(head)
		head.look_at(head.global_position + toward_track, Vector3.UP)
		if PhotorealFair.on():
			PhotorealFairground.tower(tower, head, 14.0 * _look.lamps)
		else:
			var panel := _box(head, Vector3(3.2, 1.4, 0.3), Vector3.ZERO, Color(0.2, 0.2, 0.2))
			panel.rotation = Vector3(deg_to_rad(-30.0), 0, 0)
			panel.add_child(_lamp_rack())
		var spot := SpotLight3D.new()
		spot.light_color = Color(1.0, 0.94, 0.82)
		spot.light_energy = 30.0 * _look.lamps
		var aim := -2.0
		spot.light_specular = TOWER_SHINE
		spot.light_volumetric_fog_energy = 3.0
		spot.spot_range = 95.0
		spot.spot_angle = 58.0
		spot.spot_attenuation = 0.8
		if ultra:
			spot.light_energy *= ULTRA_TOWER_BOOST
			# The haze round the lamps stays as it was: no bigger halos.
			spot.light_volumetric_fog_energy /= ULTRA_TOWER_BOOST
			spot.spot_range = ULTRA_TOWER_REACH
			spot.spot_angle = ULTRA_TOWER_ANGLE
			spot.spot_angle_attenuation = ULTRA_TOWER_EDGE
			spot.spot_attenuation = ULTRA_TOWER_FALLOFF
			aim = ULTRA_TOWER_AIM
		# Spread round the lap when only some of them cast shadows.
		spot.shadow_enabled = (i % maxi(tower_count / maxi(shadowed, 1), 1) == 0) and shadowed > 0
		spot.shadow_bias = 0.04
		spot.shadow_normal_bias = 1.2
		spot.shadow_blur = 1.3
		# Low and Deck presets light every other tower (the lamps still glow).
		spot.visible = _look.lamps > 0.0 and (fading or tower_count <= _light_budget() or i % 2 == 0)
		spot.distance_fade_enabled = fading
		spot.distance_fade_begin = 130.0
		spot.distance_fade_shadow = 90.0
		spot.distance_fade_length = 40.0
		if Photoreal.on("light") and not fading:
			# All stay lit; only the near ones' shadows can be made out, and
			# each one that casts any draws every car again.
			spot.distance_fade_enabled = true
			spot.distance_fade_begin = 1000.0
			spot.distance_fade_shadow = 55.0
			spot.distance_fade_length = 25.0
		tower.add_child(spot)
		spot.position = Vector3(0, 17.5, 0)
		spot.look_at(_track.point_at(distance, aim * signf(spot_on_lap.y)), Vector3.UP)


## What the sunlit track throws back up under the stand's roof.
func _light_from_the_track() -> void:
	const OUT := 22.0
	const SHARE := 0.2
	var stand := _track.stand()
	var bounce := SpotLight3D.new()
	bounce.name = "TrackBounce"
	# Warm, but only just: in the shade shirts keep their own colours.
	bounce.light_color = (_look.sun_color as Color).lerp(Color.WHITE, 0.65) * Color(1.0, 0.96, 0.9)
	bounce.light_energy = _look.sun_energy * SHARE
	bounce.light_specular = 0.0
	bounce.light_volumetric_fog_energy = 0.0
	bounce.spot_range = 48.0
	bounce.spot_attenuation = 0.0
	bounce.spot_angle = 60.0
	bounce.spot_angle_attenuation = 0.4
	add_child(bounce)
	bounce.global_position = stand.front - stand.back * OUT + Vector3.UP
	bounce.look_at(stand.front + Vector3.UP * 4.0, Vector3.UP)


## Nobody sees the shadows of what stands in the dark behind the fence, but
## every floodlight would draw them again each frame.
func _spare_the_lamps() -> void:
	for node in find_children("*", "GeometryInstance3D", true, false):
		for unseen: String in ["Back_", "ParkedCars", "CoveredCars", "FairPickups", "Barns"]:
			if node.name.begins_with(unseen):
				(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Lamps along the edge of the stand's roof, for the track in front of it: the
## roof keeps the towers' light behind it off.
func _light_the_straight() -> void:
	const APART := 16.0
	const REACH := 52.0
	var stand := _track.stand()
	var along: Vector3 = (stand.back as Vector3).cross(Vector3.UP)
	var count := maxi(roundi(stand.length / APART), 2)
	for i in count:
		var edge: Vector3 = stand.front + along * stand.length * ((i + 0.5) / count - 0.5) - stand.back * 0.9 \
			+ Vector3.UP * (_seat_height(STAND_TIERS) + 3.1)
		var lamp := SpotLight3D.new()
		lamp.name = "StandLamp%d" % i
		lamp.light_color = Color(1.0, 0.94, 0.82)
		lamp.light_energy = 7.0 * _look.lamps
		lamp.light_volumetric_fog_energy = 0.6
		lamp.spot_range = REACH
		lamp.spot_angle = 62.0
		lamp.spot_attenuation = 0.9
		add_child(lamp)
		lamp.global_position = edge
		lamp.look_at(edge - stand.back * 9.0 - Vector3.UP * 6.0, Vector3.UP)
		var housing := _box(lamp, Vector3(0.5, 0.32, 0.2), Vector3(0.0, 0.0, 0.16), Color(0.16, 0.16, 0.17))
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var glass := _box(lamp, Vector3(0.42, 0.24, 0.02), Vector3(0.0, 0.0, 0.05), Color.WHITE)
		glass.material_override = _glow_material(Color(1.0, 0.95, 0.85), 6.0 * _look.lamps)
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


const RACK := Vector2i(4, 2)
const RACK_SIZE := Vector2(2.9, 1.1)

static var _rack_faces: Array[ImageTexture] = []


## The front of a floodlight: two rows of round lamps in their reflectors.
func _lamp_rack() -> MeshInstance3D:
	if _rack_faces.is_empty():
		_rack_faces = _paint_rack()
	var rack := MeshInstance3D.new()
	rack.name = "Lamps"
	var face := QuadMesh.new()
	face.size = RACK_SIZE
	rack.mesh = face
	rack.position.z = -0.17
	rack.rotation.y = PI
	var material := _material(Color.WHITE, 0.5)
	material.albedo_texture = _rack_faces[0]
	material.emission_enabled = _look.lamps > 0.0
	material.emission = Color(1.0, 0.93, 0.8)
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission_texture = _rack_faces[1]
	material.emission_energy_multiplier = 16.0 * _look.lamps
	rack.material_override = material
	return rack


## What the rack looks like switched off, and where it shines.
static func _paint_rack() -> Array[ImageTexture]:
	const CELL := 48
	var face := Image.create(RACK.x * CELL, RACK.y * CELL, false, Image.FORMAT_RGB8)
	var shine := Image.create(RACK.x * CELL, RACK.y * CELL, false, Image.FORMAT_RGB8)
	var stretch := RACK_SIZE / Vector2(RACK)
	for y in face.get_height():
		for x in face.get_width():
			var at := (Vector2(x % CELL, y % CELL) + Vector2(0.5, 0.5)) / CELL - Vector2(0.5, 0.5)
			var out := (at * stretch).length() / 0.25  # round on the panel
			var inside := smoothstep(1.0, 0.94, out)
			face.set_pixel(x, y, Color(0.05, 0.05, 0.055).lerp(Color(0.62, 0.63, 0.64) * lerpf(1.0, 0.6, out), inside))
			# The bulb, and the reflector round it.
			var light := inside * (0.3 + 0.7 * exp(-out * out * 5.0))
			shine.set_pixel(x, y, Color(light, light, light))
	var made: Array[ImageTexture] = []
	for image: Image in [face, shine]:
		image.generate_mipmaps()
		made.append(ImageTexture.create_from_image(image))
	return made


## The nearest place from `distance` on with room for a tower outside the
## track: Vector2(m along the lap, lateral).
func _tower_place(distance: float) -> Vector2:
	for step in int(_track.lap_length() * 0.5):
		var d := distance + step * 2.0
		for side in [1.0, -1.0]:
			for out in [7.0, 17.0]:  # behind the stand if it's in the way
				var lateral: float = side * (_track.track_width * 0.5 + out)
				var base := _track.point_at(d, lateral)
				if _track.faces_out(d, side) and _track.is_clear(base, d, 3.0) and not _in_stand(base):
					return Vector2(d, lateral)
	return Vector2(distance, _track.track_width * 0.5 + 7.0)


func _in_stand(point: Vector3) -> bool:
	var stand := _track.stand()
	var from: Vector3 = point - stand.front
	var back: float = from.dot(stand.back)
	return back > -1.5 and back < 10.0 and (from - back * stand.back).length() < stand.length * 0.5 + 1.5


# --- String lights along the outer wall -----------------------------------------

func _build_string_lights() -> void:
	# Festoon bulbs on a wire along the top rail of the catch fence, sagging
	# between the posts.
	var top := _track.wall_height + FENCE_HEIGHT - 0.05
	var colors: Array[Color] = [Color(1, 0.3, 0.2), Color(1, 0.78, 0.35), Color(0.35, 0.9, 0.4), Color(0.35, 0.55, 1.0), Color(1, 0.5, 0.85)]
	if _snowy():
		colors = ChristmasDressing.LIGHTS
	var sphere := SphereMesh.new()
	sphere.radius = 0.045
	sphere.height = 0.1
	sphere.radial_segments = 8
	sphere.rings = 4
	var wire_mesh := BoxMesh.new()
	wire_mesh.size = Vector3(0.012, 0.012, 1.0)
	const PER_BAY := 3
	var bays := _fence_bays()
	var bulbs := _multimesh(sphere, bays.size() * PER_BAY, true)
	var wires := _multimesh(wire_mesh, bays.size() * PER_BAY, false)
	for i in bays.size():
		for k in PER_BAY:
			var points: Array[Vector3] = []
			for t in [float(k) / PER_BAY, float(k + 1) / PER_BAY]:
				points.append(bays[i][0].lerp(bays[i][1], t) + Vector3.UP * (top - 0.32 * sin(PI * t)))
			var p := points[0]
			var q := points[1]
			var index := i * PER_BAY + k
			bulbs.set_instance_transform(index, Transform3D(Basis.IDENTITY, p + Vector3.DOWN * 0.07))
			bulbs.set_instance_color(index, colors[index % colors.size()])
			var xform := Transform3D.IDENTITY.looking_at(q - p, Vector3.UP)
			xform.origin = (p + q) * 0.5
			wires.set_instance_transform(index, xform.scaled_local(Vector3(1.0, 1.0, p.distance_to(q))))
	_set_bulbs(6.0)
	if PhotorealFair.on():
		bulbs.mesh = PhotorealFairground.bulb(0.034)
	_add_along_lap("StringLights", bulbs, _bulb_material)
	_add_along_lap("StringWire", wires, _material(Color(0.02, 0.02, 0.02), 0.6), 150.0)


# --- Catch fence on the outer wall ----------------------------------------------

const FENCE_HEIGHT := 2.8
const FENCE_POST_SPACING := 3.0


## The fence, post to post: [from, to, metres along it, side], on top of every wall
## with spectators behind it.
func _fence_bays() -> Array:
	var bays := []
	var count := int(_track.lap_length() / FENCE_POST_SPACING)
	for side in [1.0, -1.0]:
		var lateral: float = side * (_track.track_width * 0.5 + _track.wall_thickness * 0.5)
		for i in count:
			var d := _track.lap_length() * (i + 0.5) / count
			if not (_track.faces_out(d, side) and _track.has_wall(d, side)):
				continue
			var step := _track.lap_length() / count
			bays.append([_track.point_at(i * step, lateral), _track.point_at((i + 1) * step, lateral), i * step, side])
	return bays


## Chain-link: an alpha-tested diamond weave on a ribbon over the wall, with
## galvanised posts and a top rail.
func _build_catch_fence() -> void:
	var bottom := _track.wall_height
	var bays := _fence_bays()
	if PhotorealFair.on():
		PhotorealFence.build(self, bays, bottom, FENCE_HEIGHT)
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bay in bays:
		var a: Vector3 = bay[0]
		var b: Vector3 = bay[1]
		var d0: float = bay[2]
		var d1 := d0 + FENCE_POST_SPACING
		var corners := [[a, Vector2(d0, 0)], [b, Vector2(d1, 0)], [a, Vector2(d0, FENCE_HEIGHT)],
			[b, Vector2(d1, 0)], [b, Vector2(d1, FENCE_HEIGHT)], [a, Vector2(d0, FENCE_HEIGHT)]]
		for c in corners:
			var uv: Vector2 = c[1]
			st.set_normal((b - a).cross(Vector3.UP).normalized())
			st.set_uv(uv / 0.32)  # one texture tile = 4 diamonds = 32 cm
			st.add_vertex(c[0] + Vector3.UP * (bottom + uv.y))
	var fence := MeshInstance3D.new()
	fence.name = "CatchFence"
	fence.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.albedo_texture = _chain_link_texture()
	material.albedo_color = Color(0.62, 0.63, 0.64)
	material.metallic = 0.7
	material.roughness = 0.45
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.4
	material.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	fence.material_override = material
	fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fence)
	# Posts and top rail.
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.035
	post_mesh.bottom_radius = 0.035
	post_mesh.height = FENCE_HEIGHT + 0.1
	post_mesh.radial_segments = 8
	var post_mm := _multimesh(post_mesh, bays.size(), false)
	var rail_mesh := CylinderMesh.new()
	rail_mesh.top_radius = 0.025
	rail_mesh.bottom_radius = 0.025
	rail_mesh.height = 1.0
	rail_mesh.radial_segments = 6
	var rail_mm := _multimesh(rail_mesh, bays.size(), false)
	for i in bays.size():
		var p: Vector3 = bays[i][0]
		var q: Vector3 = bays[i][1]
		post_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p + Vector3.UP * (bottom + FENCE_HEIGHT * 0.5)))
		var along := (q - p)
		var basis := Basis(Quaternion(Vector3.UP, along.normalized())) * Basis.from_scale(Vector3(1.0, along.length(), 1.0))
		rail_mm.set_instance_transform(i, Transform3D(basis, (p + q) * 0.5 + Vector3.UP * (bottom + FENCE_HEIGHT)))
	var steel := _material(Color(0.55, 0.56, 0.57), 0.4)
	steel.metallic = 0.8
	_add_along_lap("FencePosts", post_mm, steel, 250.0)
	_add_along_lap("FenceRail", rail_mm, steel, 250.0)


## Diamond chain-link weave, generated: 2x2 diamonds per tile.
static func _chain_link_texture() -> ImageTexture:
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var cell := size / 2.0
	for y in size:
		for x in size:
			# Distance to the nearest diagonal wire in both directions.
			var u := fposmod(x + y, cell) - cell * 0.5
			var v := fposmod(x - y, cell) - cell * 0.5
			var wire := minf(absf(absf(u) - cell * 0.5), absf(absf(v) - cell * 0.5))
			var a := clampf(1.0 - (wire - 1.2) / 1.0, 0.0, 1.0)
			var shade := 0.75 + 0.25 * clampf(1.0 - wire / 2.2, 0.0, 1.0)
			image.set_pixel(x, y, Color(shade, shade, shade, a))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


# --- Tyre stacks on the infield side --------------------------------------------

func _build_tyre_stacks() -> void:
	const SPACING := 5.0
	var places: Array[Vector3] = []
	for side in [-1.0, 1.0]:
		for i in int(_track.lap_length() / SPACING):
			if not _track.faces_out(i * SPACING, side) and _track.has_wall(i * SPACING, side):
				places.append(_track.point_at(i * SPACING, side * (_track.track_width * 0.5 + _track.wall_thickness + 0.6)))
	var stacks := places.size()
	if stacks == 0:
		return
	var multimesh := _multimesh(_tyre_mesh(), stacks * 3, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in stacks:
		var p := places[i]
		for level in 3:
			var index := i * 3 + level
			# Stacked by hand: a little off-centre and tilted.
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.05, 0.05))
			var offset := Vector3(rng.randf_range(-0.06, 0.06), 0.1 + level * 0.2, rng.randf_range(-0.06, 0.06))
			multimesh.set_instance_transform(index, Transform3D(basis, p + offset))
			# Painted tyres go grubby; bare rubber varies a little.
			var white := (i + level) % 4 == 0
			var shade := rng.randf_range(0.025, 0.05)
			multimesh.set_instance_color(index, Color(0.5, 0.48, 0.44) if white else Color(shade, shade, shade))
	var material := _material(Color.WHITE, 0.82)
	material.vertex_color_use_as_albedo = true
	if PhotorealFair.on():
		multimesh.mesh = PhotorealFair.prop("old_tyre")
		material = null
		for i in multimesh.instance_count:
			# The scan stands on its foot, the plain one round its middle, and
			# its rubber is dark already: this is what lifts it to white paint.
			multimesh.set_instance_transform(i, multimesh.get_instance_transform(i).translated_local(Vector3.DOWN * 0.1).scaled_local(Vector3(1.0, 0.87, 1.0)))
			multimesh.set_instance_color(i, Color(11.0, 10.5, 9.5) if multimesh.get_instance_color(i).r > 0.2 else Color.WHITE)
		_knock_about(multimesh, rng)
	_add_along_lap("TyreStacks", multimesh, material, 180.0)


## Nobody has put the stacks back in line for years: some are short of a tyre
## or two, which lie beside them or lean on the wall.
func _knock_about(tyres: MultiMesh, rng: RandomNumberGenerator) -> void:
	for i in range(0, tyres.instance_count, 3):
		var at := tyres.get_instance_transform(i).origin
		var coords := _track.track_coords(at)
		var side := signf(coords.y)
		var out := (_track.point_at(coords.x, side * (absf(coords.y) + 1.0)) - _track.point_at(coords.x, side * absf(coords.y))).normalized()
		var along := out.cross(Vector3.UP)
		var moved := along * rng.randf_range(-1.5, 1.5) + out * rng.randf_range(-0.1, 0.35)
		var left := 3 - int(rng.randf() < 0.45) - int(rng.randf() < 0.3)
		for k in 3:
			var place := tyres.get_instance_transform(i + k)
			place.origin += moved
			if k >= left:
				var beside := at + moved + along * rng.randf_range(0.75, 1.3) * (1.0 if k == 1 else -1.0)
				if rng.randf() < 0.5:
					place.origin = Vector3(beside.x, at.y, beside.z) + out * rng.randf_range(0.0, 0.5)
				else:
					# On its tread, its top against the wall.
					var lean := rng.randf_range(0.2, 0.3)
					var radius := tyres.mesh.get_aabb().size.x * 0.5
					var axis := out * cos(lean) + Vector3.UP * sin(lean)
					place.basis = Basis(along, axis, along.cross(axis))
					var wall := _track.track_width * 0.5 + _track.wall_thickness
					place.origin = _track.point_at(coords.x, side * (wall + 0.03 + radius * sin(lean))) + along * along.dot(beside - at) + Vector3.UP * (radius * cos(lean) - 0.02)
			tyres.set_instance_transform(i + k, place)


static func _tyre_mesh() -> TorusMesh:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.22
	torus.outer_radius = 0.42
	torus.rings = 20
	torus.ring_segments = 10
	return torus


# --- Grandstand and crowd -------------------------------------------------------

## Fills most of the seats, with a few people on their feet.
func _seat_crowd(root: Node3D, mid: Vector3, out: Vector3, along: Vector3, first: float, stand_length: float, tiers: int) -> void:
	if PhotorealFair.on():
		_seat_photoreal_crowd(root, mid, out, along, first, stand_length, tiers)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	# Night-out clothes: denim, black, greys, whites, reds, olive, tan.
	var clothes := [Color(0.05, 0.09, 0.2), Color(0.02, 0.02, 0.025), Color(0.12, 0.12, 0.13), Color(0.5, 0.49, 0.45),
		Color(0.3, 0.03, 0.025), Color(0.08, 0.1, 0.04), Color(0.25, 0.18, 0.1), Color(0.06, 0.14, 0.25), Color(0.35, 0.28, 0.05)]
	var per_row := int(stand_length / 0.62)
	var sections := maxi(1, roundi(stand_length / CROWD_SECTION))
	var places := {}
	var smokers := []
	for tier in tiers:
		for s in per_row:
			if rng.randf() > 0.82:
				continue
			var character := Spectators.pick(rng.randf())
			var standing: bool = Spectators.CAST[character].get("standing", false)
			var offset := -stand_length * 0.5 + (s + rng.randf_range(0.35, 0.65)) * stand_length / per_row
			var hips := _seat_height(tier) + (0.88 if standing else 0.46)
			var at := mid + out * (first + tier * 1.2 + rng.randf_range(0.2, 0.3)) + along * offset + Vector3.UP * hips
			# Facing the track, heads turned up or down it.
			var turned := Basis.looking_at(-out, Vector3.UP) * Basis(Vector3.UP, rng.randf_range(-0.45, 0.45))
			var size := rng.randf_range(0.93, 1.06)
			var top: Color = clothes[rng.randi_range(0, clothes.size() - 1)] * rng.randf_range(0.8, 1.2)
			var who := rng.randf_range(0.001, 1.0)
			var stands := Transform3D(turned.scaled(Vector3.ONE * size), at)
			var section := mini(int((offset / stand_length + 0.5) * sections), sections - 1)
			places.get_or_add(Vector2i(section, character), []).append([stands, Color(top, who)])
			var tip := Spectators.smoke_from(character)
			if tip != Vector3.ZERO:
				smokers.append([stands, Color(tip.x, tip.y, tip.z, who)])
	for key: Vector2i in places:
		# Every section is there twice: in detail for whoever is close to it.
		for near: bool in [true, false]:
			var node := _seat_people("Crowd%d_%d%s" % [key.x, key.y, "" if near else "Far"], Spectators.figure(key.y, near), places[key], Spectators.material(), root)
			if near:
				node.visibility_range_end = CROWD_NEAR
				node.set_meta(RayScene.FINER, true)
			else:
				node.visibility_range_begin = CROWD_NEAR
	if not smokers.is_empty():
		_seat_people("CrowdSmoke", Driver.wisp(), smokers, Driver.smoke_material(), root).visibility_range_end = CROWD_NEAR * 2.0


## What the sun and the sky send through a clear sheet of roofing.
func _through_the_roof() -> Color:
	if daytime == Conditions.Daytime.NIGHT:
		return Color.BLACK
	return (_look.sun_color as Color) * Color(0.95, 1.0, 0.78) * (0.12 + 0.17 * float(_look.sun_energy))


## How far down the stand each seat of a row is. Nobody sits on the steps (the
## stand has its left where the track has its right).
static func seats_in_a_row(rng: RandomNumberGenerator, stand_length: float) -> PackedFloat32Array:
	var steps := Array(PhotorealFairground.aisles(stand_length))
	var per_row := int(stand_length / 0.62)
	var row := PackedFloat32Array()
	for s in per_row:
		var offset := (s + rng.randf_range(0.4, 0.6)) * stand_length / per_row
		if not steps.any(func(x: float) -> bool: return absf(offset - stand_length * 0.5 + x) < 0.82):
			row.append(offset)
	return row


func _seat_photoreal_crowd(root: Node3D, mid: Vector3, out: Vector3, along: Vector3, first: float, stand_length: float, tiers: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 98
	var seats: Array[Transform3D] = []
	var down_the_stand := PackedFloat32Array()
	for tier in tiers:
		for offset in seats_in_a_row(rng, stand_length):
			var at := mid + out * (first + tier * 1.2 + 0.27) + along * (offset - stand_length * 0.5) + Vector3.UP * (_seat_height(tier) + PhotorealCrowd.SEAT)
			seats.append(Transform3D(Basis.looking_at(-out, Vector3.UP) * Basis(Vector3.UP, rng.randf_range(-0.22, 0.22)), at))
			down_the_stand.append(offset)
	PhotorealCrowd.seat(root, seats, down_the_stand)


func _seat_people(node_name: String, mesh: Mesh, seats: Array, material: Material, root: Node3D) -> MultiMeshInstance3D:
	var people := MultiMesh.new()
	people.transform_format = MultiMesh.TRANSFORM_3D
	people.use_custom_data = true
	people.mesh = mesh
	people.instance_count = seats.size()
	for i in seats.size():
		people.set_instance_transform(i, seats[i][0])
		people.set_instance_custom_data(i, seats[i][1])
	return _add_multimesh(node_name, people, material, root)


## The stand is seated in stretches this long, metres, and each swaps to
## simpler people when it's further off than CROWD_NEAR.
const CROWD_SECTION := 14.0
const CROWD_NEAR := 26.0
const STAND_LIGHTS := 5
const STAND_TIERS := 6


## Points along the stand (one per third) for the crowd to be heard from.
static func grandstand_seats(track: RaceTrack) -> Array[Vector3]:
	var stand := track.stand()
	var along: Vector3 = stand.back.cross(Vector3.UP)
	var seats: Array[Vector3] = []
	for i in 3:
		seats.append(stand.front + stand.back * 4.0 + along * ((i - 1) * stand.length * 0.36) + Vector3.UP * 3.0)
	return seats


func _build_grandstand() -> void:
	var tiers := STAND_TIERS
	var first := 0.0
	var root := Node3D.new()
	root.name = "Grandstand"
	add_child(root)
	var stand := _track.stand()
	var stand_length: float = stand.length
	var mid: Vector3 = stand.front
	var out: Vector3 = stand.back
	var along := out.cross(Vector3.UP)
	var facing := Basis.looking_at(along, Vector3.UP)
	var roof_height := _seat_height(tiers) + 3.5
	if PhotorealFair.on():
		PhotorealFairground.grandstand(root, Transform3D(Basis.looking_at(-out, Vector3.UP), mid + out * first), stand_length, _look.lamps, _through_the_roof())
	else:
		var concrete := SurfaceMaterials.pbr("concrete034", 0.0, 0.5, Color(0.7, 0.69, 0.66))
		var aluminium := _material(Color(0.66, 0.67, 0.68), 0.35)
		aluminium.metallic = 0.85
		for tier in tiers:
			# Concrete tier from the ground to the seat, an aluminium bench on top.
			var seat := _seat_height(tier)
			var step := _box(root, Vector3(1.2, seat, stand_length), Vector3.ZERO, Color.WHITE)
			step.material_override = concrete
			step.global_position = mid + out * (first + tier * 1.2) + Vector3.UP * seat * 0.5
			step.global_basis = facing
			var bench := _box(root, Vector3(0.35, 0.05, stand_length), Vector3.ZERO, Color.WHITE)
			bench.material_override = aluminium
			bench.global_position = mid + out * (first + tier * 1.2 + 0.3) + Vector3.UP * (seat + 0.42)
			bench.global_basis = facing
		# Roof on columns along the back.
		var roof := _box(root, Vector3(tiers * 1.2 + 2.0, 0.12, stand_length + 2.0), Vector3.ZERO, Color(0.5, 0.13, 0.1))
		(roof.material_override as StandardMaterial3D).metallic = 0.5
		(roof.material_override as StandardMaterial3D).roughness = 0.55
		roof.global_position = mid + out * (first + tiers * 0.6) + Vector3.UP * roof_height
		roof.global_basis = facing
		var columns := int(stand_length / 8.0) + 1
		for c in columns:
			var at := -stand_length * 0.5 + c * stand_length / (columns - 1)
			var column := _box(root, Vector3(0.18, roof_height, 0.18), Vector3.ZERO, Color(0.3, 0.3, 0.32))
			column.global_position = mid + out * (first + tiers * 1.2 + 0.3) + along * at + Vector3.UP * roof_height * 0.5
	# Work lights under the roof's front edge, turned on the seats.
	var lights := STAND_LIGHTS if _light_budget() >= 16 else 2
	for i in (lights if _look.lamps > 0.0 else 0):
		var spot := along * ((i + 0.5) / lights - 0.5) * stand_length
		var tube := _box(root, Vector3(0.14, 0.08, 2.4), Vector3.ZERO, Color.WHITE)
		tube.material_override = _bulb_material
		tube.global_position = mid + out * (first - 0.4) + spot + Vector3.UP * (roof_height - 0.12)
		tube.global_basis = facing
		var light := SpotLight3D.new()
		light.light_color = Color(1.0, 0.86, 0.68)
		light.light_energy = 5.0
		light.spot_range = 16.0
		light.spot_angle = 68.0
		light.spot_attenuation = 0.8
		light.light_specular = 0.3
		root.add_child(light)
		light.look_at_from_position(tube.global_position, mid + out * (first + 4.5) + spot + Vector3.UP * 1.2)
	_seat_crowd(root, mid, out, along, first, stand_length, tiers)


func _seat_height(tier: int) -> float:
	return 0.8 + tier * 0.6


# --- Food booths ----------------------------------------------------------------

const AWNING_STRIPES := 9


func _build_booths() -> void:
	# Around the outside of the last long turn.
	var turn: Array = [0.0, 0.0, 0.0]
	for stretch in _track.stretches():
		if stretch[2] != 0.0 and stretch[1] >= turn[1] - 0.01:
			turn = stretch
	var signs := [Color(1.0, 0.3, 0.2), Color(1.0, 0.85, 0.2), Color(0.3, 0.8, 1.0), Color(0.9, 0.35, 1.0), Color(0.4, 1.0, 0.4)]
	var count := 5
	for i in count:
		var d: float = turn[0] + turn[1] * (i + 0.5) / count
		var side := _track.outside(d)
		var xform := _track.upright_at(d, side * (_track.track_width * 0.5 + 9.0))
		if side == 0.0 or not _track.is_clear(xform.origin, d, 3.5) or _in_stand(xform.origin):
			continue  # another stretch comes by there
		_build_booth("Booth%d" % i, xform.rotated_local(Vector3.UP, PI * 0.5 * side), signs[i], true, i)


## `lit`: with a lamp of its own, where the graphics settings run to it.
func _build_booth(title: String, xform: Transform3D, color: Color, lit: bool, which := 0) -> void:
	var booth := Node3D.new()
	booth.name = title
	booth.transform = xform
	add_child(booth)
	if PhotorealFair.on():
		PhotorealFairground.booth(booth, which, color, _look.lamps)
	else:
		var walls := _box(booth, Vector3(4.0, 2.6, 3.0), Vector3(0, 1.3, 0), Color.WHITE)
		walls.material_override = SurfaceMaterials.pbr("planks023a", 0.0, 0.5, Color(0.8, 0.76, 0.7))
		# Lit serving hatch over a counter, under a striped awning.
		var hatch := _box(booth, Vector3(3.2, 1.0, 0.04), Vector3(0, 1.65, -1.5), Color.WHITE)
		hatch.material_override = _glow_material(Color(1.0, 0.72, 0.4), 0.9)
		_box(booth, Vector3(3.5, 0.07, 0.5), Vector3(0, 1.1, -1.7), Color(0.4, 0.3, 0.2))
		for stripe in AWNING_STRIPES:
			var width := 4.4 / AWNING_STRIPES
			var cloth := _box(booth, Vector3(width, 0.06, 1.6), Vector3((stripe + 0.5) * width - 2.2, 2.5, -2.0),
				color.darkened(0.25) if stripe % 2 == 0 else Color(0.8, 0.78, 0.72))
			cloth.rotation = Vector3(deg_to_rad(15.0), 0, 0)
		var sign := _box(booth, Vector3(3.0, 0.6, 0.1), Vector3(0, 3.2, -1.4), Color.WHITE)
		sign.material_override = _glow_material(color, 1.1)
	if not lit or _light_budget() < 16 or _look.lamps == 0.0:
		return  # booth lights are the first to go on lower presets
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.6) if PhotorealFair.on() else color.lerp(Color.WHITE, 0.5)
	light.light_energy = 1.5
	light.omni_range = 8.0
	light.position = Vector3(0, 2.2, -2.5)
	booth.add_child(light)


# --- What a mod's track puts out ------------------------------------------------

const LIT_PROP_BOOTHS := 6


## All of one kind in one draw call, but for the booths.
func _build_props() -> void:
	if TrackCatalog.is_ours(_track.layout):
		return
	var places := {}
	var booths := 0
	for prop in TrackCatalog.recipe(_track.layout).props:
		var xform := Transform3D(Basis(Vector3.UP, -prop.turn), prop.at)
		if prop.is == "booth":
			_build_booth("PropBooth%d" % booths, xform, Color.from_hsv(fmod(booths * 0.31, 1.0), 0.7, 1.0), booths < LIT_PROP_BOOTHS, booths)
			booths += 1
			continue
		if not places.has(prop.is):
			places[prop.is] = []
		places[prop.is].append(xform)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	if places.has("tree") and not _snowy():
		var beds := {}
		for place: Transform3D in places.tree:
			var kind := Countryside.Kind.CONIFER if rng.randf() < 0.3 else Countryside.Kind.BROADLEAF
			if not beds.has(kind):
				beds[kind] = []
			var standing := Countryside.standing(place.origin, kind, rng)
			beds[kind].append(PhotoTrees.pick(standing, kind, rng) if Photoreal.on("ground") else [standing, Countryside.foliage(kind, false, rng)])
		for kind: Countryside.Kind in beds:
			if Photoreal.on("ground"):
				add_child(PhotoTrees.bed("Props_tree%d" % kind, beds[kind], false, _look.lamps <= 0.0))
				continue
			add_child(Countryside.bed("Props_tree%d" % kind, Countryside.tree(kind, false), beds[kind]))
		places.erase("tree")
	for kind: String in places:
		var each := 3 if kind == "tyres" else 1
		var mesh: Mesh
		var material := _material(Color.WHITE, 0.9)
		material.vertex_color_use_as_albedo = true
		match kind:
			"tyres":
				mesh = _tyre_mesh()
			"hay":
				mesh = BoxMesh.new()
				mesh.size = Vector3(1.05, 0.48, 0.5)
				material = TrackDetails._straw()
			"tree":
				mesh = ChristmasDressing._conifer(7, 9)
				material = ChristmasDressing._branches()
			"car":
				mesh = _parked_car_mesh(CarBodyBuilder.Style.SEDAN)
				material.roughness = 0.35
		var things := _multimesh(mesh, places[kind].size() * each, true)
		for i in things.instance_count:
			var at: Transform3D = places[kind][i / each]
			var color := Color.WHITE
			match kind:
				"tyres":
					at.origin.y += 0.1 + (i % 3) * 0.2
					color = Color(0.5, 0.48, 0.44) if i % 4 == 0 else Color(0.035, 0.035, 0.035)
				"hay":
					at.origin.y += 0.24
					color = Color.from_hsv(rng.randf_range(0.1, 0.13), 0.5, rng.randf_range(0.6, 0.85))
				"tree":
					at.basis = at.basis.rotated(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(5.0, 8.0))
				"car":
					color = Color.from_hsv(rng.randf(), rng.randf_range(0.0, 0.6), rng.randf_range(0.1, 0.6))
			things.set_instance_transform(i, at)
			things.set_instance_color(i, color)
		_add_multimesh("Props_" + kind, things, material)


# --- Ferris wheel ---------------------------------------------------------------

func _build_ferris_wheel() -> void:
	var radius := 16.0
	var bounds := _track.bounds()
	var far_end := Vector3(bounds.get_center().x, 0.0, bounds.position.y - 45.0)
	var stand := Node3D.new()
	stand.name = "FerrisWheel"
	stand.position = far_end
	add_child(stand)
	if not PhotorealFair.on():
		for side in [-1.0, 1.0]:
			for lean in [-1.0, 1.0]:
				var leg := _box(stand, Vector3(0.5, radius + 4.0, 0.5), Vector3.ZERO, Color(0.4, 0.4, 0.45))
				leg.position = Vector3(lean * 4.0, (radius + 2.0) * 0.5, side * 1.5)
				leg.rotation = Vector3(0, 0, lean * 0.22)
	_wheel = Node3D.new()
	_wheel.position = Vector3(0, radius + 2.0, 0)
	stand.add_child(_wheel)
	var spokes := 16
	if PhotorealFair.on():
		_gondolas = PhotorealFairground.ferris_wheel(stand, _wheel)
	for i in (0 if PhotorealFair.on() else spokes):
		var spoke := _box(_wheel, Vector3(0.18, radius * 2.0, 0.18), Vector3.ZERO, Color(0.5, 0.5, 0.55))
		spoke.rotation = Vector3(0, 0, PI * i / spokes)
	var rim_bulbs := 96
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	sphere.radial_segments = 8
	sphere.rings = 4
	var gondolas := 0 if PhotorealFair.on() else spokes * 2
	var multimesh := _multimesh(sphere, rim_bulbs + gondolas, true)
	for i in rim_bulbs:
		var a := TAU * i / rim_bulbs
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(a), sin(a), 0) * radius))
		multimesh.set_instance_color(i, ChristmasDressing.LIGHTS[(i / 6) % 2] if _snowy() else Color.from_hsv(float(i) / rim_bulbs, 0.8, 1.0))
	for i in gondolas:
		# Gondolas: bigger warm lights at the end of each spoke.
		var a := TAU * i / gondolas
		var t := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 2.2), Vector3(cos(a), sin(a), 0) * (radius + 0.8))
		multimesh.set_instance_transform(rim_bulbs + i, t)
		multimesh.set_instance_color(rim_bulbs + i, Color(1.0, 0.75, 0.35))
	if PhotorealFair.on():
		multimesh.mesh = PhotorealFairground.bulb(0.15)
	_add_multimesh("Bulbs", multimesh, _bulb_material, _wheel)
	if _look.lamps == 0.0:
		return
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.7, 0.5)
	glow.light_energy = 3.0
	glow.omni_range = 40.0
	glow.position = Vector3(0, radius + 2.0, 6.0)
	stand.add_child(glow)


# --- Clutter ----------------------------------------------------------------

## Tables, bins, barrels and such about the stalls and lamps, in the
## photoreal trial. Out behind the wall, so nobody drives through them.
func _build_clutter() -> void:
	var stalls: Array[Transform3D] = []
	var towers: Array[Transform3D] = []
	for child in get_children():
		if child.name.contains("Booth"):
			stalls.append(child.transform)
		elif child.name.begins_with("Tower"):
			towers.append(child.transform)
	var free := func(at: Vector3) -> bool:
		var coords := _track.track_coords(at)
		return absf(coords.y) > _track.track_width * 0.5 + 2.2 and _track.is_clear(at, coords.x, 2.5) and not _in_stand(at)
	var ground := func(at: Vector3) -> float:
		# Straight down from the wall's footing, as RaceTrack builds the bank.
		var coords := _track.track_coords(at)
		var out := absf(coords.y) - _track.track_width * 0.5
		var reach := RaceTrack.embankment_width(_track.track_width, deg_to_rad(_track.banking_degrees()))
		var footing := _track.point_at(coords.x, signf(coords.y) * (_track.track_width * 0.5 + 1.4)).y
		return maxf(0.0, footing * minf(1.0, (reach - out) / (reach - 1.4)))
	PhotorealFairground.clutter(self, stalls, towers, free, ground)
	PhotorealFairground.fairgoers(self, stalls, free, ground)
	PhotorealFairground.tents(self, (get_node("FerrisWheel") as Node3D).position, _look.lamps, free)
	# Keep clear of the wheel, the stalls and the spectators' cars as well.
	var taken: Array[Vector3] = [(get_node("FerrisWheel") as Node3D).position]
	for i in 5:
		taken.append(taken[0] + Vector3((i - 2) * 24.0, 0.0, 0.0))
	for stall in stalls:
		taken.append(stall.origin)
	for tower in towers:
		taken.append(tower.origin)
	for child in get_children():
		if child is MultiMeshInstance3D and (child.name.begins_with("ParkedCars") or child.name.begins_with("CoveredCars")):
			for i in child.multimesh.instance_count:
				taken.append(child.multimesh.get_instance_transform(i).origin)
	var beyond := _track.track_width * 0.5 + maxf(1.5, RaceTrack.embankment_width(_track.track_width, deg_to_rad(_track.banking_degrees())))
	PhotorealFairground.back_lots(self, _track, beyond, func(at: Vector3) -> bool:
		var coords := _track.track_coords(at)
		return absf(coords.y) > beyond + 0.3 and _track.is_clear(at, coords.x, beyond - _track.track_width * 0.5 + 0.3) and not _in_stand(at) \
			and taken.all(func(other: Vector3) -> bool: return at.distance_to(other) > 4.5), _look.lamps if _light_budget() >= 16 else 0.0)
	if _look.lamps > 0.0:
		PhotorealFairground.still_lamp_shadows(self)


# --- Parked cars ----------------------------------------------------------------

## Spectators' cars in rows on the grass beyond the far turn and the front
## straight: one merged low-detail car mesh, instanced with paint colours.
func _build_parking() -> void:
	var styles := [CarBodyBuilder.Style.SEDAN, CarBodyBuilder.Style.WAGON, CarBodyBuilder.Style.HATCH]
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var spots: Array = [[], [], []]
	var bounds := _track.bounds()
	var out := bounds.end.x + _track.track_width * 0.5 + 14.0
	if (_track.stand().back as Vector3).x > 0.0:
		out += 8.0  # behind the grandstand
	for row in 4:
		for i in 22:
			if rng.randf() < 0.25:
				continue
			# Rows to the right of the track, outside the fence, nose to tail
			# alternating per row.
			var x := out + row * 7.0
			var z := bounds.get_center().y - 44.0 + i * 3.2 + rng.randf_range(-0.3, 0.3)
			var yaw := (PI * 0.5 if row % 2 == 0 else -PI * 0.5) + rng.randf_range(-0.08, 0.08)
			spots[rng.randi_range(0, styles.size() - 1)].append(Transform3D(Basis(Vector3.UP, yaw), Vector3(x, 0.0, z)))
	# Everyday colours: silvers, black, white, dark reds and blues, beige.
	var paints := [Color(0.5, 0.5, 0.51), Color(0.03, 0.03, 0.035), Color(0.75, 0.75, 0.73), Color(0.3, 0.05, 0.04),
		Color(0.06, 0.1, 0.24), Color(0.25, 0.27, 0.2), Color(0.55, 0.47, 0.34), Color(0.14, 0.15, 0.16)]
	if PhotorealFair.on():
		PhotorealFairground.parking(self, spots, rng)
		return
	var material := _material(Color.WHITE, 0.35)
	material.vertex_color_use_as_albedo = true
	material.metallic = 0.4
	material.clearcoat_enabled = true
	material.clearcoat = 0.7
	for k in styles.size():
		var list: Array = spots[k]
		var multimesh := _multimesh(_parked_car_mesh(styles[k]), list.size(), true)
		for i in list.size():
			multimesh.set_instance_transform(i, list[i])
			multimesh.set_instance_color(i, paints[rng.randi_range(0, paints.size() - 1)])
		_add_multimesh("ParkedCars%d" % k, multimesh, material)


## One merged mesh per body style from the derby cars' own generator, kept
## clean: white (takes the instance colour) on paint, near-black openings
## and tyres.
static func _parked_car_mesh(style: int) -> ArrayMesh:
	var p := CarBodyBuilder.profile(style)
	# Seen from across the track: a coarser loft of the same shape.
	p.ring = 24
	p.spacing = 0.3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ride := 0.7
	var body := CarBodyBuilder.body_mesh(p)
	_append_mesh(st, body, Transform3D(Basis.IDENTITY, Vector3(0.0, ride, 0.0)), false)
	var cabin := CarShape.cabin(p.cabin)
	_append_mesh(st, cabin, Transform3D(Basis.IDENTITY, CarBodyBuilder.cabin_position(p) + Vector3(0.0, ride, 0.0)), false)
	var tyre := CylinderMesh.new()
	tyre.top_radius = 0.33
	tyre.bottom_radius = 0.33
	tyre.height = 0.24
	tyre.radial_segments = 12
	tyre.rings = 1
	for z in [-1.5, 1.5]:
		for x in [-0.84, 0.84]:
			_append_mesh(st, tyre, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x, 0.33, z)), true)
	return st.commit()


## Appends a mesh's first surface: vertex colours become white on paint and
## near-black on openings (alpha 0) or everywhere when dark is set.
static func _append_mesh(st: SurfaceTool, mesh: Mesh, xform: Transform3D, dark: bool) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for idx in indices:
		var opening: bool = colors != null and (colors as PackedColorArray)[idx].a < 0.1
		st.set_color(Color(0.025, 0.025, 0.03) if dark or opening else Color.WHITE)
		st.set_normal(xform.basis * normals[idx])
		st.add_vertex(xform * vertices[idx])


# --- Helpers --------------------------------------------------------------------

func _light_budget() -> int:
	var settings := get_node_or_null("/root/Settings")
	return settings.light_budget() if settings != null else 64


func _multimesh(mesh: Mesh, count: int, colors: bool) -> MultiMesh:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = colors
	multimesh.mesh = mesh
	multimesh.instance_count = count
	return multimesh


## For things all round the track, in order: on a long lap it's cut up into
## stretches, so what's out of sight or over `reach` metres off isn't drawn.
func _add_along_lap(node_name: String, all: MultiMesh, material: Material, reach := 0.0) -> void:
	const LONG_LAP := 900.0
	const STRETCH := 60
	if _track.lap_length() < LONG_LAP:
		_add_multimesh(node_name, all, material)
		return
	for from in range(0, all.instance_count, STRETCH):
		var part := _multimesh(all.mesh, mini(STRETCH, all.instance_count - from), all.use_colors)
		for i in part.instance_count:
			part.set_instance_transform(i, all.get_instance_transform(from + i))
			if all.use_colors:
				part.set_instance_color(i, all.get_instance_color(from + i))
		_add_multimesh("%s%d" % [node_name, from / STRETCH], part, material).visibility_range_end = reach


func _add_multimesh(node_name: String, multimesh: MultiMesh, material: Material, parent: Node = self) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _box(parent: Node3D, size: Vector3, position: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color, 0.85)
	instance.position = position
	parent.add_child(instance)
	return instance


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


func _glow_material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material
