# SPDX-License-Identifier: GPL-3.0-or-later
# Ray traced lighting, for graphics cards that can (Settings.ray_tracing):
# reflections in anything smooth, and light bouncing off the ground and cars.
# Godot has the hardware access but no such lighting of its own, so this
# traces the rays itself (shaders/rays) and adds the result to the picture
# before smoke and dust are drawn.
#
# It takes the place of screen-space reflections, bounce light and occlusion
# and the reflection probe: see attach().
class_name RayLighting
extends CompositorEffect

const PASSES := ["trace", "gather", "smooth", "combine"]
const WIRE_METAL := 0.15
const WIRE_BACKLIGHT := Color(0.3, 0.3, 0.3)
const CONTEXT := &"DHRays"
const MAX_LIGHTS := 32
const FRAME_BYTES := (16 + 16 + 4 + 4 + 4 + 4 + 4 + 4 + MAX_LIGHTS * 12) * 4
const SMOOTH_STEPS := [1, 2, 4]
const FEWER_SMOOTH_STEPS := [1, 3]
const FEWEST_SMOOTH_STEPS := [2]
const LIGHT_USAGE := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT

var scene: RayScene
## Debugging: 1 what's reflected, 2 bounced light, 3 surface colours, 4 without any of it.
var show := 0

## How few rays are sent, the rest borrowed from the pixels beside: 0 all of them
## (High), from 1 about half (Ultra, where everything else costs more too), and
## up to RayPace.FEWEST in busy moments.
var step := 0
## Picks the step from how long frames take. Null where it never changes.
var pace: RayPace

var _device: RenderingDevice
var _shaders := {}
var _pipelines := {}
var _nearest: RID
var _linear: RID
var _wrapped: RID
var _frame_buffer: RID
var _sky: RID
var _sky_energy := 1.0
var _ambient := 1.0
var _ground := Vector4.ZERO
var _fog := 0.0
var _lamps: Array[SpotLight3D] = []
var _lamp_data := PackedFloat32Array()
var _sun_data := PackedFloat32Array([0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _frame := 0
var _viewport: RID
var _paced_at := 0  # microseconds


## Whether this computer can do it at all.
static func is_supported() -> bool:
	var device := RenderingServer.get_rendering_device()
	return device != null and device.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY) \
		and device.has_feature(RenderingDevice.SUPPORTS_RAYTRACING_PIPELINE)


## Lights the round under `root` this way. Returns null, leaving everything as
## it was, if it can't.
static func attach(root: Node, world: WorldEnvironment) -> RayLighting:
	if not is_supported():
		return null
	var effect := RayLighting.new()
	if not effect._compile():
		push_warning("Ray traced lighting did not start; using the normal lighting")
		return null
	if Settings.ultra() and Photoreal.ultra():
		effect.pace = RayPace.new()
		effect.step = effect.pace.step
		effect._viewport = root.get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(effect._viewport, true)
	var rays := RayScene.new()
	rays.name = "RayScene"
	root.add_child(rays)
	rays.setup(root)
	effect.scene = rays
	var env := world.environment
	var sky := env.sky.sky_material as ShaderMaterial if env.sky != null else null
	var panorama: Texture2D = sky.get_shader_parameter("panorama") if sky != null else null
	if panorama != null:
		effect._sky = RenderingServer.texture_get_rd_texture(panorama.get_rid())
		effect._sky_energy = sky.get_shader_parameter("energy") * env.background_energy_multiplier
		var ground = sky.get_shader_parameter("ground")
		if ground is Vector4:
			effect._ground = ground
	effect._ambient = env.ambient_light_energy
	effect._fog = env.fog_density if env.fog_enabled else 0.0
	effect._find_lamps(root)
	# These guess at what the rays now find out.
	env.ssr_enabled = false
	env.ssil_enabled = false
	env.ssao_enabled = false
	for probe in root.find_children("*", "ReflectionProbe", true, false):
		(probe as ReflectionProbe).visible = false
	# Chain-link is a flat sheet that a true reflection would leave black: its
	# round wires scatter light instead, also from lamps behind them.
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var wire := (node as MeshInstance3D).material_override as BaseMaterial3D
		if wire != null and RayScene.mask_of(wire) == RayScene.SCREEN:
			wire.metallic = minf(wire.metallic, WIRE_METAL)
			wire.backlight_enabled = true
			wire.backlight = WIRE_BACKLIGHT
	var compositor := Compositor.new()
	compositor.compositor_effects = [effect]
	world.compositor = compositor
	print_verbose("Ray traced lighting on: %d objects, %d lamps" % [rays.size(), effect._lamps.size()])
	return effect


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_motion_vectors = true
	needs_normal_roughness = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device != null:
		for rid in _shaders.values() + [_nearest, _linear, _wrapped, _frame_buffer]:
			if rid.is_valid():
				_device.free_rid(rid)


func _compile() -> bool:
	_device = RenderingServer.get_rendering_device()
	var common := (load("res://shaders/rays/common.gdshaderinc") as ShaderInclude).code
	for pass_name: String in PASSES:
		var source := RDShaderSource.new()
		source.source_compute = common + (load("res://shaders/rays/%s.gdshaderinc" % pass_name) as ShaderInclude).code
		var spirv := _device.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_warning("%s: %s" % [pass_name, spirv.compile_error_compute])
			return false
		var shader := _device.shader_create_from_spirv(spirv, "Rays" + pass_name.capitalize())
		if not shader.is_valid():
			return false
		_shaders[pass_name] = shader
		_pipelines[pass_name] = _device.compute_pipeline_create(shader)
	_nearest = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_linear = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_wrapped = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)
	_frame_buffer = _device.storage_buffer_create(FRAME_BYTES)
	return true


func _sampler(filter: RenderingDevice.SamplerFilter, repeat: RenderingDevice.SamplerRepeatMode) -> RID:
	var state := RDSamplerState.new()
	state.min_filter = filter
	state.mag_filter = filter
	state.repeat_u = repeat
	state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	return _device.sampler_create(state)


func _find_lamps(root: Node) -> void:
	for node in root.find_children("*", "SpotLight3D", true, false):
		var lamp := node as SpotLight3D
		# The floodlights. Headlights move, and what they light is on screen.
		if lamp.spot_range >= 50.0 and lamp.is_visible_in_tree() and _lamps.size() < MAX_LIGHTS:
			_lamps.append(lamp)
			var at := lamp.global_position
			var beam := -lamp.global_basis.z.normalized()
			var color := lamp.light_color.srgb_to_linear() * lamp.light_energy
			_lamp_data.append_array([at.x, at.y, at.z, lamp.spot_range, beam.x, beam.y, beam.z, cos(deg_to_rad(lamp.spot_angle)),
				color.r, color.g, color.b, lamp.spot_attenuation])
	_lamp_data.resize(MAX_LIGHTS * 12)
	for node in root.find_children("*", "DirectionalLight3D", true, false):
		_sun_data = sun_data(node as DirectionalLight3D)


## The sun or moon as the shaders want it.
static func sun_data(sun: DirectionalLight3D) -> PackedFloat32Array:
	var toward := sun.global_basis.z.normalized()
	var color := sun.light_color.srgb_to_linear() * (sun.light_energy if sun.is_visible_in_tree() else 0.0)
	return [toward.x, toward.y, toward.z, tan(deg_to_rad(sun.light_angular_distance)), color.r, color.g, color.b, 0.0]


## How the rays are sent: groups of 8x8 pixels across and down, and which rays
## (as in trace.gdshaderinc). All of them at once, or the fewer in three runs.
static func parts(size: Vector2i, fewness: int) -> Array[Vector3i]:
	var across := (size.x + 7) / 8
	var down := (size.y + 7) / 8
	if fewness == 0:
		return [Vector3i(across, down, 0)]
	var half := Vector2i((size.x + 15) / 16, (size.y + 15) / 16)
	return [Vector3i(across, down, 1), Vector3i(half.x, down if fewness < 2 else half.y, 2),
		Vector3i(half.x, half.y if fewness < 4 else (size.y + 31) / 32, 3)]


## How far apart each smoothing run's samples are.
static func smoothing(fewness: int) -> Array:
	if fewness == 0:
		return SMOOTH_STEPS
	return FEWER_SMOOTH_STEPS if fewness < 3 else FEWEST_SMOOTH_STEPS


# --- Every frame, while it's being drawn ----------------------------------------

func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null or not is_instance_valid(scene) or not scene.triangles_buffer.is_valid():
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0 or buffers.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED:
		return  # Settings turns multisampling off along with this on
	if not scene.build():
		return
	var normals := buffers.get_texture(&"forward_clustered", &"normal_roughness")
	if not normals.is_valid():
		return
	_make_textures(buffers, size)
	_keep_pace()
	_write_frame(data.get_render_scene_data())
	_frame += 1
	var now := _frame % 2
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var tex := func(texture_name: String) -> RID: return buffers.get_texture(CONTEXT, texture_name)
	var groups := Vector2i((size.x + 7) / 8, (size.y + 7) / 8)

	var rays := RDUniform.new()
	rays.uniform_type = RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE
	rays.binding = 1
	rays.add_id(scene.tlas)
	var sky := _sky if _sky.is_valid() else color
	for part: Vector3i in parts(size, step):
		_run("trace", Vector2i(part.x, part.y), [rays, _buffer(2, scene.things_buffer), _buffer(3, scene.triangles_buffer),
			_texture(4, color, _linear), _texture(5, depth, _nearest), _texture(6, normals, _nearest), _texture(7, sky, _wrapped),
			_image(8, tex.call("mirror_raw")), _image(9, tex.call("bounce_raw")), _image(10, tex.call("surface"))], part.z)

	var old := 1 - now
	_run("gather", groups, [_texture(1, tex.call("mirror_raw"), _nearest), _texture(2, tex.call("bounce_raw"), _nearest),
		_texture(3, tex.call("mirror%d" % old), _linear), _texture(4, tex.call("bounce%d" % old), _linear), _texture(5, tex.call("depth%d" % old), _nearest),
		_texture(6, depth, _nearest), _texture(7, normals, _nearest), _texture(8, buffers.get_velocity_texture(), _nearest),
		_image(9, tex.call("mirror%d" % now)), _image(10, tex.call("bounce%d" % now)), _image(11, tex.call("depth%d" % now))])

	# There and back between two spare pairs; the averages themselves stay as
	# they are for the next frame.
	var from := ["mirror%d" % now, "bounce%d" % now]
	var steps: Array = smoothing(step)
	for i in steps.size():
		var to := ["mirror_raw", "bounce_raw"] if i % 2 == 0 else ["mirror_spare", "bounce_spare"]
		_run("smooth", groups, [_texture(1, tex.call(from[0]), _nearest), _texture(2, tex.call(from[1]), _nearest),
			_texture(3, depth, _nearest), _texture(4, normals, _nearest), _image(5, tex.call(to[0])), _image(6, tex.call(to[1]))], steps[i])
		from = to

	_run("combine", groups, [_texture(1, tex.call(from[0]), _nearest), _texture(2, tex.call(from[1]), _nearest),
		_texture(3, tex.call("surface"), _nearest), _texture(4, depth, _nearest), _texture(5, normals, _nearest), _image(6, color)], show)


func _keep_pace() -> void:
	if pace == null:
		return
	var now := Time.get_ticks_usec()
	if _paced_at > 0:
		step = pace.next(RenderingServer.viewport_get_measured_render_time_gpu(_viewport), (now - _paced_at) / 1e6)
	_paced_at = now


func _make_textures(buffers: RenderSceneBuffersRD, size: Vector2i) -> void:
	# The engine throws these away with its own when the window changes size.
	if buffers.has_texture(CONTEXT, &"surface"):
		if buffers.get_texture_slice_size(CONTEXT, &"surface", 0) == size:
			return
		buffers.clear_context(CONTEXT)
	for texture_name in ["mirror_raw", "bounce_raw", "mirror_spare", "bounce_spare", "mirror0", "mirror1", "bounce0", "bounce1"]:
		_make_texture(buffers, texture_name, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, size)
	for texture_name in ["depth0", "depth1"]:
		_make_texture(buffers, texture_name, RenderingDevice.DATA_FORMAT_R32_SFLOAT, size)
	_make_texture(buffers, "surface", RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM, size)


func _make_texture(buffers: RenderSceneBuffersRD, texture_name: String, format: RenderingDevice.DataFormat, size: Vector2i) -> void:
	buffers.create_texture(CONTEXT, texture_name, format, LIGHT_USAGE, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)


func _write_frame(view: RenderSceneData) -> void:
	var to_world := view.get_cam_transform()
	var projection := view.get_cam_projection()
	var data := PackedFloat32Array()
	for at: Transform3D in [to_world, to_world.affine_inverse()]:
		for column in [at.basis.x, at.basis.y, at.basis.z]:
			data.append_array([column.x, column.y, column.z, 0.0])
		data.append_array([at.origin.x, at.origin.y, at.origin.z, 1.0])
	data.append_array([projection.x.x, projection.y.y, projection.z.x, projection.z.y])
	data.append_array([projection.z.z, projection.w.z, float(_frame % 65536), float(_lamps.size())])
	data.append_array([_sky_energy if _sky.is_valid() else 0.0, _ambient, _fog, float(step)])
	data.append_array(_sun_data)
	data.append_array([_ground.x, _ground.y, _ground.z, _ground.w])
	data.append_array(_lamp_data)
	_device.buffer_update(_frame_buffer, 0, FRAME_BYTES, data.to_byte_array())


func _run(pass_name: String, groups: Vector2i, uniforms: Array, constant := -1) -> void:
	uniforms.append(_buffer(0, _frame_buffer))
	var typed: Array[RDUniform] = []
	typed.assign(uniforms)
	var uniform_set := UniformSetCacheRD.get_cache(_shaders[pass_name], 0, typed)
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipelines[pass_name])
	_device.compute_list_bind_uniform_set(list, uniform_set, 0)
	if constant >= 0:
		var bytes := PackedInt32Array([constant, 0, 0, 0]).to_byte_array()
		_device.compute_list_set_push_constant(list, bytes, bytes.size())
	_device.compute_list_dispatch(list, groups.x, groups.y, 1)
	_device.compute_list_end()


func _texture(binding: int, texture: RID, sampler: RID) -> RDUniform:
	return _uniform(binding, RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [sampler, texture])


func _image(binding: int, texture: RID) -> RDUniform:
	return _uniform(binding, RenderingDevice.UNIFORM_TYPE_IMAGE, [texture])


func _buffer(binding: int, buffer: RID) -> RDUniform:
	return _uniform(binding, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffer])


func _uniform(binding: int, type: RenderingDevice.UniformType, ids: Array) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = type
	uniform.binding = binding
	for id in ids:
		uniform.add_id(id)
	return uniform
