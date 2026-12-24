# SPDX-License-Identifier: GPL-3.0-or-later
# Blurs what moves across the screen, the way a film camera does
# (Settings.motion_blurred()). The car you follow stays sharp, and so does the
# track far ahead, which hardly moves on screen.
class_name MotionBlur
extends CompositorEffect

const CONTEXT := &"DHMotionBlur"
const SHADER_PATH := "res://shaders/motion_blur.gdshaderinc"
## How long the pretend shutter stays open. Fixed, so the blur looks the same
## at any frame rate.
const SHUTTER_SECONDS := 1.0 / 110.0
## Longest streak, as a share of the screen's height: a hint of speed that
## never hides what's coming.
const LONGEST := 0.03
const USAGE := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT

## How long the frame being drawn lasts (CameraEffects keeps it up to date).
var frame_seconds := 1.0 / 60.0
var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID


## Adds it to whatever else already works on this world's picture. Returns
## null if this computer can't do it.
static func attach(world: WorldEnvironment) -> MotionBlur:
	var effect := MotionBlur.new()
	if not effect._compile():
		return null
	if world.compositor == null:
		world.compositor = Compositor.new()
	var effects := world.compositor.compositor_effects
	effects.append(effect)
	world.compositor.compositor_effects = effects
	return effect


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device != null:
		for rid: RID in [_shader, _sampler]:  # the pipeline goes with its shader
			if rid.is_valid():
				_device.free_rid(rid)


func _compile() -> bool:
	_device = RenderingServer.get_rendering_device()
	if _device == null:
		return false
	var source := RDShaderSource.new()
	source.source_compute = (load(SHADER_PATH) as ShaderInclude).code
	var spirv := _device.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_warning("Motion blur: %s" % spirv.compile_error_compute)
		return false
	_shader = _device.shader_create_from_spirv(spirv, "MotionBlur")
	if not _shader.is_valid():
		return false
	_pipeline = _device.compute_pipeline_create(_shader)
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _device.sampler_create(state)
	return true


## Frames' worth of movement to blur, for a frame that took this long.
static func shutter_for(frame_seconds: float) -> float:
	return clampf(SHUTTER_SECONDS / maxf(frame_seconds, 0.001), 0.0, 1.0)


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	var velocity := buffers.get_velocity_texture()
	if not velocity.is_valid():
		return
	if buffers.has_texture(CONTEXT, &"blurred") and buffers.get_texture_slice_size(CONTEXT, &"blurred", 0) != size:
		buffers.clear_context(CONTEXT)
	if not buffers.has_texture(CONTEXT, &"blurred"):
		buffers.create_texture(CONTEXT, &"blurred", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, USAGE,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var color := buffers.get_color_layer(0)
	var blurred := buffers.get_texture(CONTEXT, &"blurred")
	_run(size, color, velocity, blurred, [shutter_for(frame_seconds), LONGEST, 0.0, 0.0])
	_run(size, blurred, velocity, color, [0.0, 0.0, 1.0, 0.0])


func _run(size: Vector2i, from: RID, velocity: RID, to: RID, constants: Array) -> void:
	var uniforms: Array[RDUniform] = []
	for entry in [[RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [_sampler, from]],
			[RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [_sampler, velocity]],
			[RenderingDevice.UNIFORM_TYPE_IMAGE, [to]]]:
		var uniform := RDUniform.new()
		uniform.uniform_type = entry[0]
		uniform.binding = uniforms.size()
		for id: RID in entry[1]:
			uniform.add_id(id)
		uniforms.append(uniform)
	var bytes := PackedFloat32Array(constants).to_byte_array()
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, uniforms), 0)
	_device.compute_list_set_push_constant(list, bytes, bytes.size())
	_device.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_device.compute_list_end()
