# SPDX-License-Identifier: GPL-3.0-or-later
# What TIME is in the shaders, for scripts that tell a shader when something
# begins. The engine adds each frame it draws to TIME and tells nobody, so this
# adds up the same frames. Shaders must go by TIME itself and not by a number
# of ours, or the engine can't work out which way things moved for its
# anti-aliasing and motion blur.
#
# After a long frame (loading, mostly) the engine tells scripts less than it
# adds to TIME. So now and then a shader is asked what its TIME is: it paints
# it on a tiny picture, which comes back a few frames later and holds nobody up.
class_name ShaderClock
extends RefCounted

## Frames between questions, and how many it paints for one answer: a picture
## may miss the first.
const ASKS_EVERY := 60
const PAINTS := 3
## A difference this small, in seconds, is only rounding.
const CLOSE := 0.002
const ASKED := """shader_type canvas_item;
void fragment() {
	COLOR = vec4(floor(TIME / 64.0), floor(mod(TIME, 64.0)), fract(TIME), 1.0);
}
"""

static var _now := 0.0
static var _listening := false
static var _frames := 0
static var _slip: SubViewport


## From before the first frame is drawn (Settings calls it).
static func start() -> void:
	if not _listening:
		_listening = true
		RenderingServer.frame_pre_draw.connect(_on_frame)
		RenderingServer.frame_post_draw.connect(_on_drawn)


## Seconds since the start. TIME is this, but starts again at rollover().
static func now() -> float:
	return _now


static func rollover() -> float:
	return ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0)


## The shaders said `told` when this said `then`.
static func set_right(told: float, then: float) -> void:
	var over := rollover()
	var off := fposmod(told - then + over * 0.5, over) - over * 0.5
	if absf(off) > CLOSE:
		_now += off


static func _on_frame() -> void:
	_now += (Engine.get_main_loop() as SceneTree).root.get_process_delta_time()
	_frames += 1
	if _frames % ASKS_EVERY == 1 and RenderingServer.get_rendering_device() != null:
		_slip_of_paper().render_target_update_mode = SubViewport.UPDATE_ALWAYS


static func _on_drawn() -> void:
	if _frames % ASKS_EVERY != PAINTS + 1 or not is_instance_valid(_slip) or not _slip.is_inside_tree():
		return
	var then := _now
	RenderingServer.get_rendering_device().texture_get_data_async(
			RenderingServer.texture_get_rd_texture(_slip.get_texture().get_rid()), 0,
			func(seen: PackedByteArray) -> void: set_right(read(seen), then))
	_slip.render_target_update_mode = SubViewport.UPDATE_DISABLED


## The TIME painted on a picture, from its first pixel.
static func read(seen: PackedByteArray) -> float:
	return seen.decode_half(0) * 64.0 + seen.decode_half(2) + seen.decode_half(4)


static func _slip_of_paper() -> SubViewport:
	if not is_instance_valid(_slip):
		_slip = SubViewport.new()
		_slip.name = "ShaderClock"
		_slip.size = Vector2i(2, 2)
		_slip.use_hdr_2d = true
		_slip.disable_3d = true
		var paper := ColorRect.new()
		paper.size = Vector2(2.0, 2.0)
		var ink := ShaderMaterial.new()
		ink.shader = Shader.new()
		ink.shader.code = ASKED
		paper.material = ink
		_slip.add_child(paper)
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_slip)
	return _slip
