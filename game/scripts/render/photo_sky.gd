# SPDX-License-Identifier: GPL-3.0-or-later
# What only Ultra puts beyond the fence: clouds and a far range in the sky
# (shaders/ultra_sky.gdshader), air that pales the farther hills, woods on
# them, and at night the lamps of farms and the fair's glow. It is all for the
# eye: nothing here lights the place.
class_name PhotoSky
extends RefCounted

const SHADER := "res://shaders/ultra_sky.gdshader"
const HILLS := "res://shaders/farmland_ultra.gdshader"
const TREES := "res://shaders/tree_views_far_ultra.gdshader"
const LAMPS := "res://shaders/far_lamps.gdshader"
const CLOUDS := "res://assets/textures/photoreal/sky/clouds.webp"

## By Conditions.Daytime, for clear weather. Colours are linear light, as the
## sky photograph's are after its energy.
##   band, overhead, cirrus: how much cloud (the sunset and morning photographs
##     have their own)
##   lit, shaded, rim: the clouds' colours
##   mist: the air low in the sky, and how much
##   range: the far range, and how much of it shows
##   glow, town: the lamps on the haze
##   near, far, sunward, density: the air over the land (see aerial.gdshaderinc)
##   lamps: how brightly distant farms show
const CLEAR := [
	{"band": 0.2, "overhead": 0.22, "cirrus": 0.3, "lit": Vector3(0.022, 0.028, 0.042), "shaded": Vector3(0.007, 0.009, 0.014),
		"rim": Vector3(0.05, 0.06, 0.09), "mist": Vector4(0.014, 0.017, 0.027, 0.55), "range": Vector4(0.0045, 0.0058, 0.0095, 0.95),
		"glow": Vector3(0.02, 0.0135, 0.008), "town": Vector3(0.09, 0.052, 0.022), "near": Vector3(0.006, 0.0075, 0.012),
		"far": Vector3(0.011, 0.0135, 0.022), "sunward": Vector3(0.0, 0.0, 0.0), "density": 0.0015, "lamps": 1.0},
	{"band": 0.3, "overhead": 0.0, "cirrus": 0.22, "lit": Vector3(1.25, 0.66, 0.4), "shaded": Vector3(0.2, 0.17, 0.22),
		"rim": Vector3(0.9, 0.4, 0.15), "mist": Vector4(0.46, 0.3, 0.23, 0.45), "range": Vector4(0.2, 0.15, 0.17, 0.9),
		"glow": Vector3(0.0, 0.0, 0.0), "town": Vector3(0.0, 0.0, 0.0), "near": Vector3(0.075, 0.052, 0.055),
		"far": Vector3(0.24, 0.165, 0.15), "sunward": Vector3(0.24, 0.09, 0.02), "density": 0.0019, "lamps": 0.06},
	{"band": 0.58, "overhead": 0.44, "cirrus": 0.42, "lit": Vector3(1.9, 1.85, 1.78), "shaded": Vector3(0.48, 0.57, 0.78),
		"rim": Vector3(0.7, 0.65, 0.55), "mist": Vector4(0.85, 0.95, 1.08, 0.5), "range": Vector4(0.34, 0.47, 0.7, 0.92),
		"glow": Vector3(0.0, 0.0, 0.0), "town": Vector3(0.0, 0.0, 0.0), "near": Vector3(0.2, 0.28, 0.42),
		"far": Vector3(0.33, 0.46, 0.7), "sunward": Vector3(0.08, 0.06, 0.03), "density": 0.0011, "lamps": 0.0},
	{"band": 0.4, "overhead": 0.22, "cirrus": 0.16, "lit": Vector3(1.9, 1.55, 1.2), "shaded": Vector3(0.38, 0.4, 0.55),
		"rim": Vector3(0.9, 0.65, 0.35), "mist": Vector4(0.72, 0.62, 0.52, 0.55), "range": Vector4(0.27, 0.3, 0.41, 0.92),
		"glow": Vector3(0.0, 0.0, 0.0), "town": Vector3(0.0, 0.0, 0.0), "near": Vector3(0.2, 0.2, 0.22),
		"far": Vector3(0.36, 0.38, 0.47), "sunward": Vector3(0.22, 0.14, 0.05), "density": 0.0019, "lamps": 0.0},
]
## Under cloud: how the shade of each Daytime differs from the overcast photo's.
## The air there is the weather's own haze, so only its colour is lifted.
const CLOUDY := [
	{"lit": Vector3(0.016, 0.014, 0.013), "shaded": Vector3(0.0045, 0.0048, 0.006), "glow": Vector3(0.028, 0.019, 0.011), "town": Vector3(0.05, 0.03, 0.014), "lamps": 0.5},
	{"lit": Vector3(0.12, 0.095, 0.085), "shaded": Vector3(0.04, 0.035, 0.042), "glow": Vector3(0.006, 0.004, 0.002), "town": Vector3(0.0, 0.0, 0.0), "lamps": 0.04},
	{"lit": Vector3(0.62, 0.66, 0.72), "shaded": Vector3(0.21, 0.235, 0.29), "glow": Vector3(0.0, 0.0, 0.0), "town": Vector3(0.0, 0.0, 0.0), "lamps": 0.0},
	{"lit": Vector3(0.38, 0.39, 0.42), "shaded": Vector3(0.14, 0.15, 0.18), "glow": Vector3(0.0, 0.0, 0.0), "town": Vector3(0.0, 0.0, 0.0), "lamps": 0.0},
]
## Trees Ultra adds to the hills, on top of High's.
const MORE_TREES := 5200
## Farmsteads and lanes with lamps out there, and how bright one is beside the
## white of paper by day: it has to carry over the dark.
const FARMS := 56
const LAMP := 14.0
## How high over the ground the lowest hang, metres.
const LOWEST_LAMP := 6.0
## Places tried for each farm.
const FARM_TRIES := 24
## How high a driver looks from, and what a far tree hides: its height and half
## its width.
const EYE := 2.0
const TREE_TALL := 10.0
const TREE_HALF := 4.5


## How fast the wind (PhotoPlume.WIND, which carries the dust) takes each layer
## of cloud, per unit of its strength and second: the heaps overhead and the
## streaks far above them on a flat sky one layer's height up, the heaps along
## the horizon in turns about the player. And how fast the small lumps move
## against the rest (widths of the cloud texture), which changes their shapes.
const HEAPS_PACE := 0.0075
const STREAKS_PACE := 0.003
const BAND_PACE := 0.00025
const CHURN_PACE := 0.0007
## How the shader scales and turns the flat sky onto the cloud texture.
const HEAPS_SCALE := 0.2
const STREAKS_SCALE := 0.16
const STREAKS_TURN := Transform2D(Vector2(0.8, 0.6), Vector2(-0.6, 0.8), Vector2.ZERO)
## The texture widths after which each offset starts over without a jump: the
## shader reads the heaps overhead two and a half times as fine again.
const HEAPS_WRAP := 2.0
## Seconds between the times reflections are given the clouds where they are
## now: making the cube maps takes about 0.1 ms of an RX 7900 XT, and between two
## of them a cloud overhead moves a third of a degree.
const MIRROR_EVERY := 1.0


## Keeps the clouds moving for as long as the round runs.
class Drift extends Node:
	var seconds := 0.0
	var _sky: ShaderMaterial
	var _mirrored := 0.0

	func _init(sky: ShaderMaterial = null) -> void:
		_sky = sky

	func _ready() -> void:
		_tell()

	func _process(delta: float) -> void:
		seconds += delta
		_tell()

	func _tell() -> void:
		var now := PhotoSky.drift(seconds, PhotoPlume.WIND)
		for name: StringName in now:
			RenderingServer.global_shader_parameter_set(name, now[name])
		if _sky == null or not _sky.get_shader_parameter("mirrored") or absf(seconds - _mirrored) < PhotoSky.MIRROR_EVERY:
			return
		_mirrored = seconds
		_sky.set_shader_parameter("mirror_heaps", now[&"dh_sky_heaps"])
		_sky.set_shader_parameter("mirror_streaks", now[&"dh_sky_streaks"])
		_sky.set_shader_parameter("mirror_band", now[&"dh_sky_band"])


## The sky's global uniforms `seconds` into a round in that wind.
static func drift(seconds: float, wind: Vector3) -> Dictionary:
	var along := Vector2(wind.x, wind.z)
	var strength := along.length()
	var churn := _wrapped(along.orthogonal() * CHURN_PACE * seconds, 1.0)
	var heaps := _wrapped(along * HEAPS_PACE * HEAPS_SCALE * seconds, HEAPS_WRAP)
	var streaks := _wrapped(STREAKS_TURN * along * STREAKS_PACE * STREAKS_SCALE * seconds, 1.0)
	return {
		&"dh_sky_heaps": Vector4(heaps.x, heaps.y, churn.x, churn.y),
		&"dh_sky_streaks": Vector4(streaks.x, streaks.y, churn.y, churn.x),
		&"dh_sky_band": Vector4(fposmod(strength * BAND_PACE * seconds, 1.0), churn.x, churn.y, 0.0),
	}


static func _wrapped(at: Vector2, period: float) -> Vector2:
	return Vector2(fposmod(at.x, period), fposmod(at.y, period))


static func wanted() -> bool:
	return Photoreal.ultra()


## What the sky and the air are like at that time and in that weather.
static func mood(daytime: Conditions.Daytime, weather: Conditions.Weather) -> Dictionary:
	var found: Dictionary = CLEAR[daytime].duplicate()
	found.rain = 0.0
	if weather == Conditions.Weather.CLEAR:
		return found
	found.merge(CLOUDY[daytime], true)
	var haze: Color = (Conditions.look(daytime, weather).fog_color as Color).srgb_to_linear()
	var air := Vector3(haze.r, haze.g, haze.b)
	found.merge({"band": 0.62, "overhead": 0.5, "cirrus": 0.0, "rim": Vector3.ZERO, "rain": 0.75 if weather == Conditions.Weather.RAIN else 0.0,
		"mist": Vector4(air.x, air.y, air.z, 0.6), "range": Vector4(air.x * 0.7, air.y * 0.72, air.z * 0.8, 0.8),
		"near": air * 0.75, "far": air, "sunward": Vector3.ZERO, "density": 0.0022}, true)
	return found


## Turns the sky material of Countryside.sky() into Ultra's.
static func dress(material: ShaderMaterial, daytime: Conditions.Daytime, weather: Conditions.Weather, toward_sun: Vector3) -> void:
	var now := mood(daytime, weather)
	material.shader = load(SHADER)
	material.set_shader_parameter("clouds", load(CLOUDS))
	material.set_shader_parameter("toward_sun", toward_sun)
	# In thick fog nobody sees them, and the photograph alone lights the place.
	material.set_shader_parameter("mirrored", weather != Conditions.Weather.FOG)
	for key: String in ["band", "overhead", "cirrus", "lit", "shaded", "rim", "rain", "mist", "range", "glow", "town"]:
		material.set_shader_parameter(key, now[key])


## The air on a material of the land beyond the fairground.
static func air(material: ShaderMaterial, daytime: Conditions.Daytime, weather: Conditions.Weather, toward_sun: Vector3) -> void:
	var now := mood(daytime, weather)
	for key: String in ["near", "far", "sunward", "density"]:
		material.set_shader_parameter("aerial_" + key, now[key])
	material.set_shader_parameter("aerial_sun", toward_sun)


## How much of a wood grows at `flat` (x, z), 0-1, by the same sums as the hills'
## shader: it paints the floor where the trees are planted.
static func wood_at(flat: Vector2) -> float:
	var broad := SurfaceMaterials.macro_at(flat * 0.0031 + Vector2(0.21, 0.57))
	var ragged := SurfaceMaterials.macro_at(flat * 0.013 + Vector2(0.8, 0.1))
	return smoothstep(0.54, 0.62, broad + (ragged - 0.5) * 0.3)


## Lamps of farms on the hills of `land`: a few together, here and there, where
## they can be seen past its woods from the fairground.
static func farm_lamps(land: Countryside, brightness: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	var views: Array[Dictionary] = []
	for eye: Vector3 in eyes(land):
		views.append(skyline(land.planted, eye))
	var found := []
	for farm in FARMS:
		# In the open and up a hill: in a wood, or behind the trees by the
		# fence, nobody would see them.
		var turn := 0.0
		var out := 0.0
		var best := -INF
		for attempt in FARM_TRIES:
			var a := rng.randf_range(-0.5, 0.5) * TAU / FARMS + TAU * farm / FARMS
			var far := rng.randf_range(240.0, 850.0)
			var there := land.ground_at(a, far)
			var seen := there.y / (far + 150.0) - wood_at(Vector2(there.x, there.z))
			for view: Dictionary in views:
				if clear_of(view, there + Vector3.UP * LOWEST_LAMP) and above_land(land, view.eye, a, far):
					seen += 1.0
			if seen > best:
				best = seen
				turn = a
				out = far
		var warm := rng.randf() < 0.7
		var colour := (Color(1.0, 0.62, 0.26) if warm else Color(0.75, 0.86, 1.0)) * brightness
		for lamp in 1 + int(rng.randf() * rng.randf() * 5.0):
			var at := land.ground_at(turn + rng.randf_range(-14.0, 14.0) / out, out + rng.randf_range(-16.0, 16.0))
			var shines := colour * LAMP * rng.randf_range(0.2, 1.0) * (1.6 if lamp == 0 else 1.0)
			found.append([at + Vector3.UP * rng.randf_range(LOWEST_LAMP, LOWEST_LAMP + 6.0), shines])
	return found


## Where drivers look from, more or less: four places about the fairground.
static func eyes(land: Countryside) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for aside: Vector2 in [Vector2(0.4, 0.0), Vector2(-0.4, 0.0), Vector2(0.0, 0.4), Vector2(0.0, -0.4)]:
		var at := land.middle() + Vector3(aside.x * land.reach().x, EYE, aside.y * land.reach().y)
		found.append(at)
	return found


## What the trees rooted at `trees` hide from `eye`: by degree round, the
## [distance, slope up to its top] of each.
static func skyline(trees: Array[Vector3], eye: Vector3) -> Dictionary:
	var round_by := []
	round_by.resize(360)
	for i in 360:
		round_by[i] = []
	for tree: Vector3 in trees:
		var to := tree - eye
		var far := Vector2(to.x, to.z).length()
		if far < TREE_HALF:
			continue
		var middle := rad_to_deg(atan2(to.z, to.x))
		var half := rad_to_deg(asin(TREE_HALF / far))
		var top := [far, (to.y + TREE_TALL) / far]
		for degree in range(floori(middle - half), ceili(middle + half)):
			(round_by[posmod(degree, 360)] as Array).append(top)
	return {"eye": eye, "round_by": round_by}


## Whether `at` shows over the nearer trees of a skyline().
static func clear_of(view: Dictionary, at: Vector3) -> bool:
	var to: Vector3 = at - view.eye
	var far := Vector2(to.x, to.z).length()
	var up := to.y / far
	for tree: Array in view.round_by[posmod(floori(rad_to_deg(atan2(to.z, to.x))), 360)]:
		if tree[0] < far - TREE_HALF and tree[1] >= up:
			return false
	return true


## Whether no rise of the ground itself stands before the farm `out` metres
## toward `turn`.
static func above_land(land: Countryside, eye: Vector3, turn: float, out: float) -> bool:
	var farm := land.ground_at(turn, out) + Vector3.UP * LOWEST_LAMP - eye
	var up := farm.y / Vector2(farm.x, farm.z).length()
	for step in range(3, 10):
		var between := land.ground_at(turn, out * step / 10.0) - eye
		if between.y / Vector2(between.x, between.z).length() >= up:
			return false
	return true


## farm_lamps() as one thing to draw.
static func lamps(land: Countryside, brightness: float) -> MultiMeshInstance3D:
	var found := farm_lamps(land, brightness)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var all := MultiMesh.new()
	all.transform_format = MultiMesh.TRANSFORM_3D
	all.use_colors = true
	all.mesh = quad
	all.instance_count = found.size()
	for i in found.size():
		all.set_instance_transform(i, Transform3D(Basis.IDENTITY, found[i][0]))
		all.set_instance_color(i, found[i][1])
	var made := MultiMeshInstance3D.new()
	made.name = "FarLamps"
	made.multimesh = all
	var material := ShaderMaterial.new()
	material.shader = load(LAMPS)
	made.material_override = material
	made.set_meta(RayScene.APART, true)
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return made
