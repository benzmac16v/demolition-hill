# SPDX-License-Identifier: GPL-3.0-or-later
# What the camera adds to a round's picture, as far as the settings allow:
# motion blur, and a lens with darker corners, grain and a bit of dirt.
class_name CameraEffects
extends CanvasLayer

const LENS_SHADER := preload("res://shaders/lens.gdshader")
const DIRT_SIZE := Vector2i(480, 270)
const DIRT_STRENGTH := 0.35
## Glow per size, small to large: a tight core with a wide, faint halo.
const BLOOM := [0.0, 0.7, 1.0, 0.55, 0.3, 0.16, 0.08]

static var _dirt: ImageTexture

var _world: WorldEnvironment
var _blur: MotionBlur
var _lens: ShaderMaterial


func _init(world: WorldEnvironment) -> void:
	name = "CameraEffects"
	layer = 0  # over the picture, under the HUD
	_world = world


func _ready() -> void:
	if Settings.lens_effects:
		_add_lens()
	if Settings.motion_blurred():
		_blur = MotionBlur.attach(_world)


func _process(delta: float) -> void:
	if _lens != null:
		_lens.set_shader_parameter("linear_light", get_viewport().use_hdr_2d)  # can be switched in a round
	if _blur != null:
		_blur.frame_seconds = delta


func _add_lens() -> void:
	var glass := ColorRect.new()
	glass.name = "Lens"
	glass.set_anchors_preset(Control.PRESET_FULL_RECT)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lens = ShaderMaterial.new()
	_lens.shader = LENS_SHADER
	glass.material = _lens
	add_child(glass)
	var env := _world.environment
	if env == null or not env.glow_enabled:
		return
	for i in BLOOM.size():
		env.set_glow_level(i, BLOOM[i])
	env.glow_map = dirt_texture()
	env.glow_map_strength = DIRT_STRENGTH


## Dust, smears and a few dried drops: white where bright lamps show it up.
static func dirt_texture() -> ImageTexture:
	if _dirt != null:
		return _dirt
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var smear := FastNoiseLite.new()
	smear.seed = 31
	smear.frequency = 0.012
	smear.fractal_octaves = 3
	var level := PackedFloat32Array()
	level.resize(DIRT_SIZE.x * DIRT_SIZE.y)
	for y in DIRT_SIZE.y:
		for x in DIRT_SIZE.x:
			level[y * DIRT_SIZE.x + x] = 0.45 + 0.35 * smear.get_noise_2d(x * 0.6, y * 1.7)
	for speck in 150:
		var at := Vector2(rng.randf() * DIRT_SIZE.x, rng.randf() * DIRT_SIZE.y)
		var radius := 1.0 + 7.0 * pow(rng.randf(), 5.0)
		var bright := rng.randf_range(0.15, 0.5)
		for y in range(maxi(0, int(at.y - radius - 1)), mini(DIRT_SIZE.y, int(at.y + radius + 2))):
			for x in range(maxi(0, int(at.x - radius - 1)), mini(DIRT_SIZE.x, int(at.x + radius + 2))):
				var out := Vector2(x, y).distance_to(at) / radius
				# A dried drop is a ring with a paler middle.
				var ring := smoothstep(1.0, 0.8, out) * (0.45 + 0.55 * smoothstep(0.3, 0.85, out))
				level[y * DIRT_SIZE.x + x] += ring * bright
	var image := Image.create(DIRT_SIZE.x, DIRT_SIZE.y, true, Image.FORMAT_L8)
	for y in DIRT_SIZE.y:
		for x in DIRT_SIZE.x:
			var value := clampf(level[y * DIRT_SIZE.x + x], 0.0, 1.0)
			image.set_pixel(x, y, Color(value, value, value))
	image.generate_mipmaps()
	_dirt = ImageTexture.create_from_image(image)
	return _dirt
