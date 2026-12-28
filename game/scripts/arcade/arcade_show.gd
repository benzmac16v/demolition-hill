# SPDX-License-Identifier: GPL-3.0-or-later
# Everything to see and hear of an arcade race's items out on the track:
# crates, things flying about, and what's happening to the cars. Changes
# nothing about the race; ArcadeRace does that.
class_name ArcadeShow
extends Node3D

const Kind := ArcadeItems.Kind
const Thing := ArcadeRace.Thing
const Effect := ArcadeRace.Effect
const CRATE_HEIGHT := 0.95
const CRATE_RANGE := 170.0
## Crates further off than this hang still.
const CRATE_TURNS_WITHIN := 70.0
const SOUNDS := ["crate", "throw", "spill", "nitro", "hook", "clang", "bang", "squeal_1", "clunk_1", "tick", "got_it"]
const VOICES := 8
const LOOKS := {Thing.WRENCH: Kind.WRENCH, Thing.TIRE: Kind.TIRE, Thing.BOMB: Kind.BOMB}

var _race: ArcadeRace
var _cars: Array[Car] = []
var _crates: Array[MeshInstance3D] = []
var _things := {}  # number -> node
## Per car: {"flames": , "armor": , "cable": }, made when first needed.
var _worn: Array[Dictionary] = []
var _voices: Array[AudioStreamPlayer3D] = []
var _voice := 0
var _flat: AudioStreamPlayer
var _time := 0.0

static var _slick: ArrayMesh
static var _plates_mesh: ArrayMesh
static var _fire: StandardMaterial3D
static var _slick_material: StandardMaterial3D


func setup(race: ArcadeRace, cars: Array[Car]) -> void:
	_race = race
	_cars = cars
	for crate in race.crates:
		var node := MeshInstance3D.new()
		node.mesh = ArcadeModels.of("crate")
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = CRATE_RANGE
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(node)
		node.global_position = crate.at + Vector3.UP * CRATE_HEIGHT
		_crates.append(node)
	for car in cars:
		_worn.append({})
	for i in VOICES:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = &"Impacts"
		voice.unit_size = 12.0
		voice.max_distance = 180.0
		add_child(voice)
		_voices.append(voice)
	_get_ready()
	race.thing_ended.connect(_on_thing_ended)
	race.effect_started.connect(_on_effect)
	race.noted.connect(_on_noted)


func play(sound: String, at: Vector3, db := 0.0) -> void:
	var voice := _voices[_voice]
	_voice = (_voice + 1) % VOICES
	voice.stream = SoundBank.single(sound)
	voice.global_position = at
	voice.volume_db = db
	voice.pitch_scale = randf_range(0.95, 1.05)
	voice.play()


## Everything that takes a while to make, made before the start.
func _get_ready() -> void:
	for sound: String in SOUNDS:
		SoundBank.single(sound)
	for kind in range(1, ArcadeItems.NAMES.size()):
		ArcadeModels.of(kind)
	_slick_mesh()
	_plate_mesh()
	_fire_material()


## One of everything that turns up during a race, to be drawn before the
## start (see FirstLook).
func samples() -> Array[Node3D]:
	var made: Array[Node3D] = []
	for kind: int in LOOKS.values():
		made.append(_sample(ArcadeModels.of(kind)))
	made.append(_sample(_plate_mesh()))
	made.append(_sample(_slick_mesh(), _slick_material, false))
	made.append(_sample(_cable_mesh(), _plain(ArcadeModels.YELLOW)))
	for glows: bool in [true, false]:
		var bits := _make_burst(Color.WHITE, 4, 1.0, 0.1, glows, 0.7)
		bits.amount_ratio = 0.0
		made.append(bits)
	return made


static func _sample(mesh: Mesh, material: Material = null, shadow := true) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## For the player's ears only: something in the HUD.
func play_flat(sound: String) -> void:
	if _flat == null:
		_flat = AudioStreamPlayer.new()
		_flat.bus = &"Effects"
		_flat.volume_db = -8.0
		add_child(_flat)
	_flat.stream = SoundBank.single(sound)
	_flat.play()


func _process(delta: float) -> void:
	_time += delta
	var camera := get_viewport().get_camera_3d()
	for i in _crates.size():
		var there: bool = _race.crates[i].back_in <= 0.0
		var node := _crates[i]
		if node.visible != there:
			if not there:
				play("crate", node.global_position)
				_burst(node.global_position, Color(0.55, 0.36, 0.18), 14, 5.0, 0.12)
			node.visible = there
		if there and camera != null and camera.global_position.distance_squared_to(node.global_position) < CRATE_TURNS_WITHIN * CRATE_TURNS_WITHIN:
			var at: Vector3 = _race.crates[i].at
			node.transform = Transform3D(Basis(Vector3.UP, _time * 1.4 + i), at + Vector3.UP * (CRATE_HEIGHT + 0.12 * sin(_time * 2.2 + i * 1.7)))
	for id in _cars.size():
		_dress(id)


func _physics_process(_delta: float) -> void:
	for number: int in _things.keys():
		if not _race.things.has(number):
			_things[number].queue_free()
			_things.erase(number)
	for number: int in _race.things:
		var it: Dictionary = _race.things[number]
		var fresh := not _things.has(number)
		if fresh:
			_things[number] = _make(it)
			play("spill" if it.thing == Thing.OIL else "throw", it.pos)
		var node: Node3D = _things[number]
		if it.thing == Thing.OIL:
			if fresh:
				node.global_position = it.pos + Vector3.UP * 0.03
				node.scale = Vector3.ONE * 0.2
			node.scale = node.scale.lerp(Vector3.ONE * clampf((ArcadeRace.LIFE[Thing.OIL] - it.age) / 3.0, 0.05, 1.0), 0.06)
		else:
			var heading := Basis(Vector3.UP, atan2(-it.vel.x, -it.vel.z))
			var spin: float = {Thing.WRENCH: 22.0, Thing.TIRE: it.vel.length() / 0.4, Thing.BOMB: 9.0}[it.thing]
			node.global_transform = Transform3D(heading * Basis(Vector3.RIGHT, -it.age * spin), it.pos)
		if fresh:
			node.reset_physics_interpolation()


func _make(it: Dictionary) -> Node3D:
	var node := MeshInstance3D.new()
	add_child(node)
	if it.thing == Thing.OIL:
		node.mesh = _slick_mesh()
		node.material_override = _slick_material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return node
	node.mesh = ArcadeModels.of(LOOKS[it.thing])
	if it.thing == Thing.BOMB:
		var spark := OmniLight3D.new()
		spark.light_color = Color(1.0, 0.6, 0.2)
		spark.light_energy = 1.5
		spark.omni_range = 5.0
		node.add_child(spark)
	return node


## A black puddle with a ragged edge that catches the lights.
static func _slick_mesh() -> ArrayMesh:
	if _slick == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		const POINTS := 28
		var edge := func(i: int) -> Vector3:
			var turn := TAU * (i % POINTS) / POINTS
			var out: float = ArcadeRace.RADIUS[Thing.OIL] * (0.9 + 0.13 * sin(turn * 3.0) + 0.09 * sin(turn * 7.0 + 1.0))
			return Vector3(cos(turn) * out, 0.0, sin(turn) * out)
		for i in POINTS:
			st.set_normal(Vector3.UP)
			for at: Vector3 in [Vector3.ZERO, edge.call(i), edge.call(i + 1)]:
				st.add_vertex(at)
		_slick = st.commit()
		_slick_material = StandardMaterial3D.new()
		_slick_material.albedo_color = Color(0.008, 0.007, 0.01)
		_slick_material.roughness = 0.06
		_slick_material.metallic_specular = 0.9
		_slick_material.clearcoat_enabled = true
	return _slick


# --- On the cars ------------------------------------------------------------------

func _dress(id: int) -> void:
	var worn := _worn[id]
	_wear(worn, "flames", _race.has(id, Effect.NITRO), _flames.bind(id))
	_wear(worn, "armor", _race.has(id, Effect.ARMOR), _plates.bind(id))
	var other := _race.hooked_to(id)
	_wear(worn, "cable", other >= 0, _cable)
	if other >= 0:
		var from := _cars[id].get_global_transform_interpolated() * Vector3(0.0, 0.0, -2.2)
		var to := _cars[other].get_global_transform_interpolated() * Vector3(0.0, 0.0, 2.2)
		var line := to - from
		if line.length() > 0.5:
			worn.cable.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, line.normalized())) * Basis.from_scale(Vector3(1.0, line.length(), 1.0)), (from + to) * 0.5)


func _wear(worn: Dictionary, what: String, on: bool, make: Callable) -> void:
	if on and not worn.has(what):
		worn[what] = make.call()
	if not worn.has(what):
		return
	var node: Node3D = worn[what]
	if node.visible != on:
		node.visible = on
		for child in node.get_children():
			if child is GPUParticles3D:
				child.emitting = on


func _cable() -> Node3D:
	var node := _sample(_cable_mesh(), _plain(ArcadeModels.YELLOW))
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	return node


static func _cable_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.035
	mesh.bottom_radius = 0.035
	mesh.height = 1.0
	mesh.radial_segments = 6
	return mesh


static func _plain(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	return material


## Two blue flames out of the back, and the light they throw.
func _flames(id: int) -> Node3D:
	var node := Node3D.new()
	var car := _cars[id]
	car.add_child(node)
	node.position = Vector3(0.0, -0.15, car.body_size.y * 0.5 if car.body_size.y > 1.0 else 2.6)
	for side: float in [-0.45, 0.45]:
		var fire := GPUParticles3D.new()
		fire.amount = 26
		fire.lifetime = 0.22
		fire.local_coords = true
		var process := ParticleProcessMaterial.new()
		process.direction = Vector3.BACK
		process.spread = 6.0
		process.initial_velocity_min = 6.0
		process.initial_velocity_max = 9.0
		process.gravity = Vector3.ZERO
		process.scale_min = 0.5
		process.scale_max = 1.0
		process.color_ramp = _ramp([Color(0.7, 0.85, 1.0, 0.9), Color(0.2, 0.45, 1.0, 0.7), Color(1.0, 0.35, 0.05, 0.0)])
		fire.process_material = process
		var quad := QuadMesh.new()
		quad.size = Vector2(0.32, 0.32)
		quad.material = _fire_material()
		fire.draw_pass_1 = quad
		fire.position.x = side
		node.add_child(fire)
	var light := OmniLight3D.new()
	light.light_color = Color(0.35, 0.55, 1.0)
	light.light_energy = 3.0
	light.omni_range = 7.0
	light.position.z = 0.8
	node.add_child(light)
	return node


static func _fire_material() -> StandardMaterial3D:
	if _fire != null:
		return _fire
	var material := StandardMaterial3D.new()
	_fire = material
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = CarEffects.puff_texture()
	return material


static func _ramp(colors: Array) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	gradient.colors = PackedColorArray(colors)
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


## Striped plates down both sides and across both ends.
func _plates(id: int) -> Node3D:
	var node := MeshInstance3D.new()
	var car := _cars[id]
	node.mesh = _plate_mesh()
	if car.body_size.y > 1.0:
		node.scale = Vector3(car.body_size.x / PLATED.x, 1.0, car.body_size.y / PLATED.y)
	car.add_child(node)
	return node


## The size of car they're cut for; they stretch to fit others.
const PLATED := Vector2(2.0, 5.4)


static func _plate_mesh() -> ArrayMesh:
	if _plates_mesh != null:
		return _plates_mesh
	var made := ArcadeModels.new()
	for side: float in [-1.0, 1.0]:
		for i in 7:
			made.box("matte" if i % 2 == 0 else "metal", Vector3(0.05, 0.62, PLATED.y * 0.1), Vector3(side * (PLATED.x * 0.5 + 0.07), 0.05, (i - 3) * PLATED.y * 0.1),
				ArcadeModels.YELLOW if i % 2 == 0 else ArcadeModels.BLACK)
		for i in 5:
			made.box("matte" if i % 2 == 0 else "metal", Vector3(PLATED.x * 0.16, 0.5, 0.05), Vector3((i - 2) * PLATED.x * 0.16, 0.1, side * (PLATED.y * 0.5 + 0.12)),
				ArcadeModels.YELLOW if i % 2 == 0 else ArcadeModels.BLACK)
	_plates_mesh = made.done()
	return _plates_mesh


func _on_effect(id: int, effect: int) -> void:
	var at := _cars[id].global_position
	match effect:
		Effect.NITRO:
			play("nitro", at, 3.0)
		Effect.SPIN:
			play("squeal_1", at, 0.0)
		Effect.HOOKED:
			play("hook", at)
		Effect.MUDDY:
			play("spill", at)
			_burst(at + Vector3.UP, Color(0.2, 0.11, 0.05), 24, 4.0, 0.14)
		Effect.ARMOR:
			play("clunk_1", at, 2.0)


func _on_noted(kind: int, id: int, _by: int, _with: int) -> void:
	if kind == ArcadeRace.Note.BLOCKED:
		play("clang", _cars[id].global_position, 3.0)


func _on_thing_ended(at: Vector3, thing: int, how: int) -> void:
	if how == ArcadeRace.End.BANG:
		play("bang", at, 8.0)
		_burst(at, Color(1.0, 0.5, 0.12), 40, 11.0, 0.5, true)
		_burst(at + Vector3.UP * 0.5, Color(0.12, 0.11, 0.1, 0.8), 26, 4.0, 0.9, false, 1.4)
		_flash(at)
	elif how == ArcadeRace.End.HIT and thing != Thing.OIL:
		play("clang", at, 2.0)
		_burst(at, Color(1.0, 0.8, 0.4), 14, 7.0, 0.1, true)


func _flash(at: Vector3) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = 14.0
	light.omni_range = 18.0
	add_child(light)
	light.global_position = at + Vector3.UP * 1.2
	var fade := create_tween()
	fade.tween_property(light, "light_energy", 0.0, 0.35)
	fade.tween_callback(light.queue_free)


## A one-off puff of bits.
func _burst(at: Vector3, color: Color, count: int, speed: float, size: float, glows := false, seconds := 0.7) -> void:
	var bits := _make_burst(color, count, speed, size, glows, seconds)
	add_child(bits)
	bits.global_position = at
	bits.finished.connect(bits.queue_free)


static func _make_burst(color: Color, count: int, speed: float, size: float, glows: bool, seconds: float) -> GPUParticles3D:
	var bits := GPUParticles3D.new()
	bits.amount = maxi(4, int(count * CarEffects.density))
	bits.lifetime = seconds
	bits.one_shot = true
	bits.explosiveness = 0.95
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 85.0
	process.initial_velocity_min = speed * 0.3
	process.initial_velocity_max = speed
	process.gravity = Vector3(0.0, -9.0 if size < 0.4 else 0.5, 0.0)
	process.damping_min = 1.0
	process.damping_max = 3.0
	process.scale_min = 0.5
	process.scale_max = 1.4
	process.color_ramp = _ramp([color, color, Color(color, 0.0)])
	bits.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = _fire_material() if glows else CarEffects.puff_material()
	bits.draw_pass_1 = quad
	bits.emitting = true
	return bits
