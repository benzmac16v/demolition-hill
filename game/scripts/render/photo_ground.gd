# SPDX-License-Identifier: GPL-3.0-or-later
# The materials of the photoreal ground trial, on when Photoreal.on("ground").
# The scans are CC0 from Poly Haven and ambientCG (see ASSETS.md), packed by
# scripts/pack-ground-textures.py.
class_name PhotoGround
extends RefCounted

const TEXTURES := "res://assets/textures/photoreal/"
const TRACK_SHADER := "res://shaders/track_dirt_photo.gdshader"
const GROUND_SHADER := "res://shaders/ground_photo.gdshader"
const SNOWFIELD_SHADER := "res://shaders/snowfield_photo.gdshader"

## Each scan's own mean colour (linear, printed by the packing script): a
## layer's tint is the colour it should have over the one it has.
const MEANS := {
	"rocky_trail_02": Vector3(0.174, 0.105, 0.058),
	"brown_mud_02": Vector3(0.065, 0.050, 0.032),
	"brown_mud_03": Vector3(0.077, 0.059, 0.037),
	"brown_mud_dry": Vector3(0.135, 0.084, 0.038),
	"grass_ground": Vector3(0.132, 0.098, 0.038),
	"grass004": Vector3(0.106, 0.135, 0.027),
	"gravel_ground_01": Vector3(0.262, 0.209, 0.135),
	"asphalt_04": Vector3(0.237, 0.221, 0.209),
	"asphalt_02": Vector3(0.084, 0.083, 0.073),
	"asphalt_track": Vector3(0.013, 0.009, 0.008),
	"snow_02": Vector3(0.233, 0.232, 0.239),
	"snow_03": Vector3(0.210, 0.206, 0.197),
}
## The one clay they're all brought to, by what it's doing. Linear.
const DRY_CLAY := Vector3(0.25, 0.160, 0.096)
const DAMP_CLAY := Vector3(0.138, 0.084, 0.050)
const MUD := Vector3(0.115, 0.068, 0.039)
const CLODS := Vector3(0.205, 0.128, 0.075)

const TURF := Vector3(0.09, 0.094, 0.036)
const WORN_TURF := Vector3(0.15, 0.125, 0.058)
## How worn the grass is on the whole; PhotoCover plants by it too.
const INFIELD_WORN := 0.3
const GRAVEL := Vector3(0.235, 0.195, 0.145)

## Paving bleaches from black to grey over the years.
const OLD_ASPHALT := Vector3(0.150, 0.143, 0.134)
const CRACKED_ASPHALT := Vector3(0.118, 0.114, 0.107)
const NEW_ASPHALT := Vector3(0.052, 0.050, 0.049)

const FRESH_SNOW := Vector3(0.64, 0.68, 0.74)
const TRAMPLED_SNOW := Vector3(0.36, 0.36, 0.36)
const FROZEN_STRAW := Vector3(0.27, 0.225, 0.14)
const THAWED_MUD := Vector3(0.10, 0.072, 0.052)

static var _cache := {}
static var _foggy := {}


## Whether the track is scanned clay, which leaves clods and dust about.
static func covers(paving: int) -> bool:
	return paving == RaceTrack.Paving.DIRT and Photoreal.on("ground")


## Like SurfaceMaterials.track(), and taking the same settings.
static func track(wear_map: Texture2D = null) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(TRACK_SHADER)
	_layer(material, "packed", "rocky_trail_02", DRY_CLAY)
	_layer(material, "damp", "brown_mud_02", DAMP_CLAY)
	_layer(material, "mud", "brown_mud_03", MUD)
	_layer(material, "loose", "brown_mud_dry", CLODS)
	material.set_shader_parameter("tread_prints", load(SurfaceMaterials.TEXTURES + "muddytracks/tread.jpg"))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


## Like SurfaceMaterials.asphalt().
static func asphalt(wear_map: Texture2D = null) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/track_asphalt_photo.gdshader")
	_layer(material, "old", "asphalt_04", OLD_ASPHALT)
	_layer(material, "cracked", "asphalt_02", CRACKED_ASPHALT)
	_layer(material, "mended", "asphalt_track", NEW_ASPHALT)
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


## Like SurfaceMaterials.snow_track().
static func snow_track(wear_map: Texture2D = null) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/track_snow_photo.gdshader")
	_layer(material, "loose", "snow_02", FRESH_SNOW)
	_layer(material, "trampled", "snow_03", TRAMPLED_SNOW)
	_layer(material, "mud", "brown_mud_03", THAWED_MUD)
	material.set_shader_parameter("tread_prints", load(SurfaceMaterials.TEXTURES + "muddytracks/tread.jpg"))
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


static func fairground() -> ShaderMaterial:
	return _ground("fairground", "gravel_ground_01", GRAVEL, {"worn": 0.62, "field_radius": 135.0, "tiles": Vector3(2.4, 2.8, 3.0)})


## Needs UV.x = 1 at the track's edge.
static func infield() -> ShaderMaterial:
	return _ground("infield", "rocky_trail_02", DRY_CLAY, {"worn": INFIELD_WORN, "use_edge_mask": true, "tiles": Vector3(2.4, 2.8, 3.0)})


static func embankment() -> ShaderMaterial:
	return _ground("embankment", "rocky_trail_02", DRY_CLAY, {"worn": 0.24, "tiles": Vector3(2.4, 2.8, 3.0)})


## Snow on all of that: the banks, or with a `field_radius` the fairground.
static func snowfield(trodden: float, field_radius := 0.0) -> ShaderMaterial:
	var key := "snow %.2f %.0f" % [trodden, field_radius]
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = load(SNOWFIELD_SHADER)
		_layer(material, "loose", "snow_02", FRESH_SNOW)
		_layer(material, "trampled", "snow_03", TRAMPLED_SNOW)
		_layer(material, "straw", "grass_ground", FROZEN_STRAW)
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		material.set_shader_parameter("trodden", trodden)
		material.set_shader_parameter("field_radius", field_radius)
		_cache[key] = material
	return _cache[key]


## What lies on walls and roofs; `uneven` metres high and low.
static func snow_cap(uneven := 0.09) -> ShaderMaterial:
	var key := "cap %.2f" % uneven
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = load("res://shaders/snow_cap_photo.gdshader")
		material.set_shader_parameter("surface", load(TEXTURES + "snow_02/surface.webp"))
		material.set_shader_parameter("detail", load(TEXTURES + "snow_02/detail.jpg"))
		material.set_shader_parameter("tint", FRESH_SNOW / MEANS["snow_02"])
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		material.set_shader_parameter("uneven", uneven)
		_cache[key] = material
	return _cache[key]


## The hills round the fairground, over farmland.gdshader.
static func farm(material: ShaderMaterial) -> void:
	material.shader = load("res://shaders/farmland_photo.gdshader")
	material.set_shader_parameter("turf_surface", load(TEXTURES + "grass004/surface.webp"))
	material.set_shader_parameter("worn_surface", load(TEXTURES + "grass_ground/surface.webp"))


## How many metres `flat` (x, z) is from the edge of a field on the hills, by
## the same sums as farmland_photo.gdshader: that's where hedges and trees are.
static func hedge_at(flat: Vector2) -> float:
	const FIELD := Vector2(165.0, 105.0)
	var bend := Vector2(SurfaceMaterials.macro_at(flat * 0.0011), SurfaceMaterials.macro_at(flat * 0.0013 + Vector2(0.4, 0.4)))
	var bent := Vector2(0.94 * flat.x - 0.34 * flat.y, 0.34 * flat.x + 0.94 * flat.y) + (bend - Vector2(0.5, 0.5)) * 130.0
	var scaled := bent / FIELD
	scaled.x += fposmod(floorf(scaled.y) * 0.618034, 1.0) * 0.8
	var within := scaled - scaled.floor()
	return minf(minf(within.x, 1.0 - within.x) * FIELD.x, minf(within.y, 1.0 - within.y) * FIELD.y)


static func _ground(key: String, bare: String, bare_color: Vector3, settings: Dictionary) -> ShaderMaterial:
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = load(GROUND_SHADER)
		_layer(material, "turf", "grass004", TURF)
		_layer(material, "worn", "grass_ground", WORN_TURF)
		_layer(material, "bare", bare, bare_color)
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		for title: String in settings:
			material.set_shader_parameter(title, settings[title])
		_cache[key] = material
	return _cache[key]


## As SurfaceMaterials.fog_over(); false if the material isn't one of these.
static func fog_over(material: ShaderMaterial, thick: bool) -> bool:
	if not _cache.values().has(material):
		return false
	for path: String in [GROUND_SHADER, SNOWFIELD_SHADER]:
		if material.shader in [load(path), _foggy.get(path)]:
			material.shader = foggy_ground(path) if thick else load(path)
	return true


static func foggy_ground(path := GROUND_SHADER) -> Shader:
	if not _foggy.has(path):
		_foggy[path] = Shader.new()
		_foggy[path].code = (load(path) as Shader).code.replace("shader_type spatial;", "shader_type spatial;\n#define THICK_FOG")
	return _foggy[path]


static func _layer(material: ShaderMaterial, layer: String, scan: String, color: Vector3) -> void:
	material.set_shader_parameter(layer + "_surface", load(TEXTURES + scan + "/surface.webp"))
	material.set_shader_parameter(layer + "_detail", load(TEXTURES + scan + "/detail.jpg"))
	material.set_shader_parameter(layer + "_tint", color / MEANS[scan])


## Light from the fair and the moon on what lies beyond the lamps; `strength` 0
## turns it off (see shaders/include/spill.gdshaderinc).
static func spill(track: RaceTrack, strength: float) -> void:
	var bounds := track.bounds()
	var middle := bounds.get_center()
	RenderingServer.global_shader_parameter_set("dh_spill", Vector4(middle.x, middle.y, bounds.size.length() * 0.5, strength))


## The clay's lumps throw shadows too small for the engine's own. `share` is
## how much of the light comes straight from the sun.
static func light(material: ShaderMaterial, toward_sun: Vector3, share: float) -> void:
	material.set_shader_parameter("sun_direction", toward_sun)
	material.set_shader_parameter("sun_share", share)
