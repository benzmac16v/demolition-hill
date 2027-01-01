# SPDX-License-Identifier: GPL-3.0-or-later
# Photoscanned PBR materials for the track and its surroundings, built once
# and shared. Textures are CC0 from ambientCG (see ASSETS.md).
class_name SurfaceMaterials
extends RefCounted

const TEXTURES := "res://assets/textures/"
const TRACK_SHADER := preload("res://shaders/track_dirt.gdshader")
const SNOW_SHADER := preload("res://shaders/track_snow.gdshader")
const ASPHALT_SHADER := preload("res://shaders/track_asphalt.gdshader")
const GROUND_SHADER := preload("res://shaders/terrain_ground.gdshader")
const WALL_SHADER := preload("res://shaders/wall_concrete.gdshader")
const DECK_SHADER := preload("res://shaders/trailer_deck.gdshader")
const SIGN_SHADER := preload("res://shaders/wall_sign.gdshader")

## Where in the noise the track's damp patches fade in: watered, and in the
## rain. The shaders draw them and TrackGround tells the tyres.
const DAMP_PATCHES := Vector2(0.56, 0.7)
const RAIN_PATCHES := Vector2(0.44, 0.6)

const NOISE_SIZE := 512  # a power of two, see macro_at

static var _cache := {}
static var _noise := PackedByteArray()


## Seamless value noise shared by every shader for large-scale variation.
static func macro_noise() -> Texture2D:
	if not _cache.has("noise"):
		var image := macro_noise_image().duplicate() as Image
		image.generate_mipmaps()
		_cache["noise"] = ImageTexture.create_from_image(image)
	return _cache["noise"]


## The same noise on the CPU, so the physics can find the damp patches the
## track shader draws.
static func macro_noise_image() -> Image:
	if not _cache.has("noise_image"):
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.008
		noise.fractal_octaves = 4
		_cache["noise_image"] = noise.get_seamless_image(NOISE_SIZE, NOISE_SIZE)
	return _cache["noise_image"]


static func _layer(material: ShaderMaterial, prefix: String, set_name: String) -> void:
	material.set_shader_parameter(prefix + "albedo", load(TEXTURES + set_name + "/albedo.jpg"))
	material.set_shader_parameter(prefix + "normal", load(TEXTURES + set_name + "/normal.jpg"))
	material.set_shader_parameter(prefix + "orh", load(TEXTURES + set_name + "/orh.jpg"))


## Trailer plate or planks with mud carried aboard (`mud` 0-1).
static func deck(set_name: String, metal: float, scale: float, mud: float) -> ShaderMaterial:
	var key := "deck:%s:%s" % [set_name, mud]
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = DECK_SHADER
		for map in ["albedo", "normal", "orh"]:
			material.set_shader_parameter(map + "_tex", load(TEXTURES + set_name + "/" + map + ".jpg"))
		material.set_shader_parameter("mud_albedo", load(TEXTURES + "muddytracks/albedo.jpg"))
		material.set_shader_parameter("rust_albedo", load(TEXTURES + "rust009/albedo.jpg"))
		material.set_shader_parameter("macro_noise", macro_noise())
		material.set_shader_parameter("metal", metal)
		material.set_shader_parameter("texture_scale", scale)
		material.set_shader_parameter("mud_amount", mud)
		_cache[key] = material
	return _cache[key]


## What a shader reads from it at `uv`, near enough.
static func macro_at(uv: Vector2) -> float:
	if _noise.is_empty():
		noise_bytes()
	return _noise[(floori(uv.y * NOISE_SIZE) & NOISE_SIZE - 1) * NOISE_SIZE + (floori(uv.x * NOISE_SIZE) & NOISE_SIZE - 1)] / 255.0


## The noise image's pixels, a byte each.
static func noise_bytes() -> PackedByteArray:
	if _noise.is_empty():
		var image := macro_noise_image().duplicate() as Image
		image.convert(Image.FORMAT_R8)
		_noise = image.get_data()
	return _noise


## Clay oval. Each track gets its own copy so its wear map is its own.
static func track(wear_map: Texture2D = null) -> ShaderMaterial:
	if Photoreal.on("ground"):
		return PhotoGround.track(wear_map)
	var material := ShaderMaterial.new()
	material.shader = TRACK_SHADER
	_layer(material, "groove_", "muddytracks")
	material.set_shader_parameter("tread_prints", load(TEXTURES + "muddytracks/tread.jpg"))
	_layer(material, "loose_", "ground112")
	material.set_shader_parameter("macro_noise", macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


## Rain on a track() or asphalt() material; a snow track only gets more snow.
static func soak(material: ShaderMaterial, paving: int) -> void:
	if paving == RaceTrack.Paving.SNOW:
		return
	material.set_shader_parameter("patches", RAIN_PATCHES)
	material.set_shader_parameter("raining", 1.0)
	material.set_shader_parameter("wetness", 0.95)


## Paved oval, with its own wear map like the clay one.
static func asphalt(wear_map: Texture2D = null) -> ShaderMaterial:
	if Photoreal.on("ground"):
		return PhotoGround.asphalt(wear_map)
	var material := ShaderMaterial.new()
	material.shader = ASPHALT_SHADER
	_layer(material, "a_", "asphalt031")
	material.set_shader_parameter("macro_noise", macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


## The same track under snow.
static func snow_track(wear_map: Texture2D = null) -> ShaderMaterial:
	if Photoreal.on("ground"):
		return PhotoGround.snow_track(wear_map)
	var material := ShaderMaterial.new()
	material.shader = SNOW_SHADER
	_layer(material, "packed_", "snow006")
	_layer(material, "loose_", "snow010a")
	material.set_shader_parameter("tread_prints", load(TEXTURES + "muddytracks/tread.jpg"))
	material.set_shader_parameter("macro_noise", macro_noise())
	if wear_map != null:
		material.set_shader_parameter("wear_map", wear_map)
	return material


static func fresh_snow() -> StandardMaterial3D:
	return pbr("snow010a", 0.0, 0.5, Color(0.8, 0.85, 0.92))


## The ground mixes in its own haze to match the sky's horizon, which leaves
## it out of Godot's fog, lamplight and all. In `thick` fog there's no horizon
## to match, so it has the same fog as everything else.
static func fog_over(material: ShaderMaterial, thick: bool) -> void:
	if PhotoGround.fog_over(material, thick):
		return
	if material.shader != GROUND_SHADER and material.shader != _cache.get("foggy_ground"):
		return
	material.shader = foggy_ground() if thick else GROUND_SHADER


static func foggy_ground() -> Shader:
	if not _cache.has("foggy_ground"):
		var shader := Shader.new()
		shader.code = GROUND_SHADER.code.replace("shader_type spatial;", "shader_type spatial;\n#define THICK_FOG")
		_cache["foggy_ground"] = shader
	return _cache["foggy_ground"]


## Ground outside the track: gravel with patches of trampled grass, or snow
## with some of it trodden down.
static func fairground(snow := false) -> ShaderMaterial:
	if snow:
		return _snowfield()
	if Photoreal.on("ground"):
		return PhotoGround.fairground()
	if not _cache.has("fairground"):
		var material := ShaderMaterial.new()
		material.shader = GROUND_SHADER
		_layer(material, "a_", "gravel043")
		_layer(material, "b_", "ground037")
		material.set_shader_parameter("macro_noise", macro_noise())
		material.set_shader_parameter("a_tile", 2.2)
		material.set_shader_parameter("b_tile", 4.0)
		material.set_shader_parameter("b_amount", 0.12)
		material.set_shader_parameter("field_radius", 135.0)
		material.set_shader_parameter("a_roughness", Vector2(0.55, 1.0))
		material.set_shader_parameter("b_roughness", Vector2(0.6, 0.95))
		material.set_shader_parameter("tint", Color(0.85, 0.82, 0.78))
		_cache["fairground"] = material
	return _cache["fairground"]


static func _snowfield() -> ShaderMaterial:
	if Photoreal.on("ground"):
		return PhotoGround.snowfield(0.25, 135.0)
	if not _cache.has("snowfield"):
		var material := ShaderMaterial.new()
		material.shader = GROUND_SHADER
		_layer(material, "a_", "snow010a")
		_layer(material, "b_", "snow006")
		material.set_shader_parameter("macro_noise", macro_noise())
		material.set_shader_parameter("a_tile", 3.5)
		material.set_shader_parameter("b_tile", 4.0)
		material.set_shader_parameter("b_amount", 0.18)
		material.set_shader_parameter("a_roughness", Vector2(0.8, 1.0))
		material.set_shader_parameter("b_roughness", Vector2(0.7, 0.95))
		material.set_shader_parameter("tint", Color(0.76, 0.785, 0.83))
		_cache["snowfield"] = material
	return _cache["snowfield"]


## Infield grass, worn to dirt toward the track (needs UV.x = 1 at the edge).
static func infield() -> ShaderMaterial:
	if Photoreal.on("ground"):
		return PhotoGround.infield()
	if not _cache.has("infield"):
		var material := ShaderMaterial.new()
		material.shader = GROUND_SHADER
		_layer(material, "a_", "grass004")
		_layer(material, "b_", "ground037")
		material.set_shader_parameter("macro_noise", macro_noise())
		material.set_shader_parameter("a_tile", 2.5)
		material.set_shader_parameter("b_tile", 3.5)
		material.set_shader_parameter("b_amount", 0.2)
		material.set_shader_parameter("use_edge_mask", true)
		material.set_shader_parameter("a_roughness", Vector2(0.7, 0.95))
		material.set_shader_parameter("b_roughness", Vector2(0.6, 0.95))
		material.set_shader_parameter("tint", Color(0.62, 0.68, 0.58))
		_cache["infield"] = material
	return _cache["infield"]


## The back of a banked turn: rough grass, not worn.
static func embankment(snow := false) -> Material:
	if Photoreal.on("ground"):
		return PhotoGround.snowfield(0.05) if snow else PhotoGround.embankment()
	return fresh_snow() if snow else pbr("grass004", 0.0, 0.4, Color(0.62, 0.68, 0.58))


static func wall() -> ShaderMaterial:
	if not _cache.has("wall"):
		var material := ShaderMaterial.new()
		material.shader = WALL_SHADER
		material.set_shader_parameter("albedo_tex", load(TEXTURES + "concrete034/albedo.jpg"))
		material.set_shader_parameter("normal_tex", load(TEXTURES + "concrete034/normal.jpg"))
		material.set_shader_parameter("orh_tex", load(TEXTURES + "concrete034/orh.jpg"))
		material.set_shader_parameter("mud_albedo", load(TEXTURES + "muddytracks/albedo.jpg"))
		material.set_shader_parameter("macro_noise", macro_noise())
		_cache["wall"] = material
	return _cache["wall"]


## Sponsor signs (see wall_sign.gdshader for the per-instance data).
static func signs() -> ShaderMaterial:
	if not _cache.has("signs"):
		var material := ShaderMaterial.new()
		material.shader = SIGN_SHADER
		material.set_shader_parameter("signs", load("res://assets/signs/signs.png"))
		material.set_shader_parameter("macro_noise", macro_noise())
		material.set_shader_parameter("concrete", load(TEXTURES + "concrete034/albedo.jpg"))
		_cache["signs"] = material
	return _cache["signs"]


## A standard PBR material from one packed texture set, projected in object
## space (so it travels with a moving body). Cached per set and settings.
static func pbr(set_name: String, metallic := 0.0, scale := 1.0, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "pbr:%s:%s:%s:%s" % [set_name, metallic, scale, tint]
	if not _cache.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_texture = load(TEXTURES + set_name + "/albedo.jpg")
		material.albedo_color = tint
		material.normal_enabled = true
		material.normal_texture = load(TEXTURES + set_name + "/normal.jpg")
		var orh: Texture2D = load(TEXTURES + set_name + "/orh.jpg")
		material.roughness_texture = orh
		material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		material.ao_enabled = true
		material.ao_texture = orh
		material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		material.metallic = metallic
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * scale
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_cache[key] = material
	return _cache[key]
