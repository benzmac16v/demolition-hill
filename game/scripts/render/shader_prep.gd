# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles a round's shaders before it starts, a few at a time, so the
# loading screen can show how far along that is. Most of it is done once,
# when the game is first started (at_launch); Godot and the graphics driver
# keep the results on disk. When a round loads, each different kind of thing
# in it is drawn once in a tiny view nobody sees, set up like the real one. Then FirstLook draws the round itself, still covered, and
# the countdown can begin. With everything compiled already it's over in
# a moment.
class_name ShaderPrep
extends Node

signal progressed(done: float)
signal finished

## Per frame. Each can take a second or two the first time, and the bar
## stands still meanwhile.
const AT_ONCE := 2
## With everything compiled before, frames are quick and take ever more.
const MOST_AT_ONCE := 32
const QUICK_MS := 30
## How far the bar is after the samples; the rest is the round's own first frames.
const SAMPLES_DONE := 0.97

var _round: Node3D
var _car: Car
var _extras: Array[Node3D] = []
var _screen: LoadingScreen
var _view: SubViewport
var _stand: Node3D
var _samples: Array[GeometryInstance3D] = []
var _done := false
## The round's been left. It's only deleted a little later, and until then
## _run may wake up again.
var _left := false


static func begin(round_scene: Node3D, car: Car, extras: Array[Node3D], screen: LoadingScreen) -> ShaderPrep:
	var prep := ShaderPrep.new()
	prep.name = "ShaderPrep"
	prep._round = round_scene
	prep._car = car
	prep._extras = extras
	prep._screen = screen
	round_scene.add_child(prep)
	return prep


func _ready() -> void:
	get_viewport().disable_3d = true  # not all at once, by drawing the round
	var world := _round.get_node("WorldEnvironment") as WorldEnvironment
	_view = _build_view(self, world.environment, _same_needs(world.compositor))
	_stand = _view.get_node("Stand")
	_screen.can_leave = true
	_run()


## However the round ends, the next scene gets its picture back.
func _exit_tree() -> void:
	_left = true
	get_viewport().disable_3d = false
	if is_instance_valid(_screen):
		_screen.close()
	for sample in _samples:
		if is_instance_valid(sample) and not sample.is_inside_tree():
			sample.free()
	if not _done:
		for extra in _extras:
			if is_instance_valid(extra) and extra.get_parent() == null:
				extra.free()


func _run() -> void:
	# Copied now: the round goes on, and may drop some of these meanwhile.
	for thing in samples_of(_round, _extras):
		_samples.append(copy_of(thing))
	_show(0.0)
	await get_tree().process_frame
	if _left:
		return
	var next := 0
	var old: Array[Node] = []
	var at_once := AT_ONCE
	var began := Time.get_ticks_msec()
	while next < _samples.size():
		var shown: Array[Node] = []
		for i in mini(at_once, _samples.size() - next):
			var sample := _samples[next + i]
			_stand.add_child(sample)
			shown.append(sample)
		next += shown.size()
		await get_tree().process_frame
		if _left or Game.closing:
			return
		at_once = pace(at_once, Time.get_ticks_msec() - began)
		began = Time.get_ticks_msec()
		for node in old:
			node.free()
		old = shown
		_show(SAMPLES_DONE * next / _samples.size())
	_view.queue_free()
	get_viewport().disable_3d = false
	var look := FirstLook.begin(_round, _car, _extras)
	_done = true  # the extras are FirstLook's now
	await look.tree_exited
	if _left:
		return
	_show(1.0)
	finished.emit()
	queue_free()


## How many to draw in the next frame, when `at_once` took `ms`.
static func pace(at_once: int, ms: int) -> int:
	return mini(at_once * 2, MOST_AT_ONCE) if ms <= QUICK_MS else AT_ONCE


func _show(done: float) -> void:
	if is_instance_valid(_screen):
		_screen.show_compiling(done)
	progressed.emit(done)


## One of each kind of thing drawn in the round, shown at the moment or not.
static func samples_of(round_scene: Node, extras: Array[Node3D] = []) -> Array[GeometryInstance3D]:
	var kinds := {}
	for thing: GeometryInstance3D in round_scene.find_children("*", "GeometryInstance3D", true, false):
		_note(thing, kinds)
	for extra in extras:
		if extra is GeometryInstance3D:
			_note(extra, kinds)
	var samples: Array[GeometryInstance3D] = []
	samples.assign(kinds.values())
	return samples


static func _note(thing: GeometryInstance3D, kinds: Dictionary) -> void:
	var mesh := mesh_of(thing)
	if mesh == null:
		return
	var key := [thing.get_class(), thing.cast_shadow, _id(thing.material_override), _id(thing.material_overlay)]
	for i in mesh.get_surface_count():
		key.append(mesh.surface_get_format(i) if mesh is ArrayMesh else 0)
		key.append(_id((thing as MeshInstance3D).get_active_material(i) if thing is MeshInstance3D else mesh.surface_get_material(i)))
	if not kinds.has(key):
		kinds[key] = thing


static func _id(material: Material) -> int:
	return material.get_instance_id() if material != null else 0


static func mesh_of(thing: GeometryInstance3D) -> Mesh:
	if thing is MeshInstance3D:
		return thing.mesh
	if thing is MultiMeshInstance3D:
		return thing.multimesh.mesh if thing.multimesh != null else null
	return thing.draw_pass_1 if thing is GPUParticles3D else null


## The same thing to the graphics card, without what the game does with it.
static func copy_of(thing: GeometryInstance3D) -> GeometryInstance3D:
	var copy: GeometryInstance3D
	if thing is MeshInstance3D:
		copy = MeshInstance3D.new()
		copy.mesh = thing.mesh
		for i in thing.get_surface_override_material_count():
			copy.set_surface_override_material(i, thing.get_surface_override_material(i))
	elif thing is MultiMeshInstance3D:
		copy = MultiMeshInstance3D.new()
		copy.multimesh = thing.multimesh
	else:
		copy = GPUParticles3D.new()
		copy.amount = 1
		copy.process_material = thing.process_material
		copy.draw_pass_1 = thing.draw_pass_1
	copy.material_override = thing.material_override
	copy.material_overlay = thing.material_overlay
	copy.cast_shadow = thing.cast_shadow
	copy.extra_cull_margin = FirstLook.EVERYWHERE
	return copy


## Drawn the way the round is, or the graphics card would have to start over.
static func _build_view(parent: Node, environment: Environment, compositor: Compositor) -> SubViewport:
	var real := parent.get_tree().root
	var view := SubViewport.new()
	view.size = Vector2i(64, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = real.msaa_3d
	view.screen_space_aa = real.screen_space_aa
	view.use_hdr_2d = real.use_hdr_2d
	view.scaling_3d_mode = real.scaling_3d_mode
	view.scaling_3d_scale = real.scaling_3d_scale
	view.positional_shadow_atlas_size = 1024
	parent.add_child(view)
	var camera := Camera3D.new()
	camera.environment = environment
	camera.compositor = compositor
	view.add_child(camera)
	var probe := ReflectionProbe.new()  # what's seen in reflections is drawn its own way
	probe.size = Vector3.ONE * 40.0
	probe.update_mode = ReflectionProbe.UPDATE_ALWAYS
	probe.enable_shadows = false
	view.add_child(probe)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	view.add_child(sun)
	var lamp := SpotLight3D.new()
	lamp.shadow_enabled = true
	lamp.spot_range = 20.0
	view.add_child(lamp)
	var stand := Node3D.new()
	stand.name = "Stand"
	stand.position.z = -5.0
	view.add_child(stand)
	return view


## Compiles every kind of thing the game draws, one by one; left to
## themselves they all hold up the first round at once. `tell` gets how far
## it is, 0 to 1. Stops early if the game's being closed (Game.closing).
static func at_launch(parent: Node, tell: Callable) -> void:
	var tree := parent.get_tree()
	var compositor: Compositor = null
	if Settings.motion_blurred() or Settings.ray_traced():
		var effect := CompositorEffect.new()
		effect.needs_motion_vectors = true
		effect.needs_normal_roughness = Settings.ray_traced()
		compositor = Compositor.new()
		compositor.compositor_effects = [effect]
	var view := _build_view(parent, _like_a_round(), compositor)
	var stand := view.get_node("Stand")
	var kinds := ShaderKinds.used(CarBodyBuilder.lite_paint)
	for i in kinds.size():
		tell.call(float(i) / kinds.size())
		var sample := ShaderKinds.sample(kinds[i])
		stand.add_child(sample)
		await tree.process_frame
		if Game.closing:
			return
		sample.queue_free()
	tell.call(1.0)
	view.queue_free()


## The effects FairDressing gives a round. Reflections alone need another
## version of every shader.
static func _like_a_round() -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	environment.sky.sky_material = Countryside.sky(null, 1.0, 0.0)
	environment.sky.radiance_size = Sky.RADIANCE_SIZE_256
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.fog_enabled = true
	environment.volumetric_fog_enabled = true
	environment.glow_enabled = true
	environment.ssao_enabled = true
	environment.ssr_enabled = true
	environment.ssil_enabled = true
	environment.adjustment_enabled = true
	Settings.apply_to_environment(environment)
	return environment


## What the compiled shaders on disk are good for: when any of this changes,
## at_launch has work to do again.
static func signature() -> String:
	return "|".join([ProjectSettings.get_setting("application/config/version", "0"), Engine.get_version_info().hash,
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version(), RenderingServer.get_current_rendering_driver_name(),
		Settings.quality, Settings.motion_blurred(), Settings.ray_traced(), Settings.hdr_this_run()])


## Effects that do nothing but ask for the same: with motion blur on, every
## shader also writes how things move.
static func _same_needs(real: Compositor) -> Compositor:
	if real == null:
		return null
	var effects: Array[CompositorEffect] = []
	for one in real.compositor_effects:
		var effect := CompositorEffect.new()
		effect.access_resolved_color = one.access_resolved_color
		effect.access_resolved_depth = one.access_resolved_depth
		effect.needs_motion_vectors = one.needs_motion_vectors
		effect.needs_normal_roughness = one.needs_normal_roughness
		effect.needs_separate_specular = one.needs_separate_specular
		effect.enabled = one.enabled
		effects.append(effect)
	var same := Compositor.new()
	same.compositor_effects = effects
	return same
