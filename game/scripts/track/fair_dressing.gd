# SPDX-License-Identifier: GPL-3.0-or-later
# Night at the county fair, built around an OvalTrack: dark sky and moon,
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
## Light towers around the oval.
@export var tower_count := 8
## Spotlights that cast shadows (the rest don't; shadows are the costly part).
@export var shadowed_towers := 0

const BULB_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float brightness = 3.0;
void fragment() {
	ALBEDO = COLOR.rgb * brightness;
}
"""

var _track: OvalTrack
var _wheel: Node3D
var _bulb_material: ShaderMaterial


func _ready() -> void:
	_track = get_node_or_null(track_path) as OvalTrack
	if _track == null:
		return
	_bulb_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = BULB_SHADER
	_bulb_material.shader = shader
	_set_night()
	_build_infield()
	_build_towers()
	_build_string_lights()
	_build_tyre_stacks()
	_build_grandstand()
	_build_booths()
	_build_ferris_wheel()


func _process(delta: float) -> void:
	if _wheel != null:
		_wheel.rotate_object_local(Vector3.FORWARD, delta * 0.08)


# --- Sky and moon ---------------------------------------------------------------

func _set_night() -> void:
	var world := get_node_or_null(environment_path) as WorldEnvironment
	if world != null and world.environment != null:
		var env := world.environment.duplicate() as Environment
		var sky_material := ProceduralSkyMaterial.new()
		sky_material.sky_top_color = Color(0.01, 0.015, 0.04)
		sky_material.sky_horizon_color = Color(0.09, 0.07, 0.1)
		sky_material.ground_horizon_color = Color(0.06, 0.05, 0.06)
		sky_material.ground_bottom_color = Color(0.02, 0.02, 0.02)
		sky_material.sun_angle_max = 2.0
		var sky := Sky.new()
		sky.sky_material = sky_material
		env.sky = sky
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.32, 0.34, 0.45)
		env.ambient_light_energy = 0.55
		env.fog_light_color = Color(0.1, 0.1, 0.14)
		env.fog_density = 0.004
		env.glow_enabled = true
		env.glow_intensity = 0.9
		env.glow_hdr_threshold = 1.2
		env.glow_bloom = 0.05
		env.tonemap_exposure = 1.1
		world.environment = env
	var moon := get_node_or_null(moon_path) as DirectionalLight3D
	if moon != null:
		moon.light_color = Color(0.6, 0.68, 0.9)
		moon.light_energy = 0.28


# --- Ground ---------------------------------------------------------------------

func _build_infield() -> void:
	var inner := -_track.track_width * 0.5 - 0.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var steps := 96
	var center := Vector3(0.0, 0.02, 0.0)
	for i in steps:
		var a := _track.point_at(_track.lap_length() * i / steps, inner) + Vector3.UP * 0.02
		var b := _track.point_at(_track.lap_length() * (i + 1) / steps, inner) + Vector3.UP * 0.02
		for v in [center, b, a]:
			st.add_vertex(v)
	var mesh := MeshInstance3D.new()
	mesh.name = "Infield"
	mesh.mesh = st.commit()
	mesh.material_override = _material(Color(0.16, 0.2, 0.1), 0.95)
	add_child(mesh)


# --- Light towers ---------------------------------------------------------------

func _build_towers() -> void:
	var outside := _track.track_width * 0.5 + 7.0
	for i in tower_count:
		var distance := _track.lap_length() * (i + 0.5) / tower_count
		var base := _track.point_at(distance, outside)
		var toward_track := (_track.point_at(distance, 0.0) - base).normalized()
		var tower := Node3D.new()
		tower.name = "Tower%d" % i
		tower.position = base
		add_child(tower)
		_box(tower, Vector3(0.4, 18.0, 0.4), Vector3(0, 9.0, 0), Color(0.3, 0.3, 0.32))
		var head := Node3D.new()
		head.position = Vector3(0, 18.2, 0)
		tower.add_child(head)
		head.look_at(head.global_position + toward_track, Vector3.UP)
		var panel := _box(head, Vector3(3.2, 1.4, 0.3), Vector3.ZERO, Color(0.2, 0.2, 0.2))
		panel.rotation = Vector3(deg_to_rad(-30.0), 0, 0)
		var lamps := _box(head, Vector3(2.9, 1.1, 0.05), Vector3(0, -0.05, -0.18), Color.WHITE)
		lamps.rotation = panel.rotation
		lamps.material_override = _glow_material(Color(1.0, 0.95, 0.85), 6.0)
		var spot := SpotLight3D.new()
		spot.light_color = Color(1.0, 0.94, 0.82)
		spot.light_energy = 18.0
		spot.spot_range = 95.0
		spot.spot_angle = 58.0
		spot.spot_attenuation = 0.8
		spot.shadow_enabled = i < shadowed_towers
		# Low and Deck presets light every other tower (the lamps still glow).
		spot.visible = tower_count <= _light_budget() or i % 2 == 0
		tower.add_child(spot)
		spot.position = Vector3(0, 17.5, 0)
		spot.look_at(_track.point_at(distance, -2.0) + Vector3.UP * 0.0, Vector3.UP)


# --- String lights along the outer wall -----------------------------------------

func _build_string_lights() -> void:
	var lateral := _track.track_width * 0.5 + _track.wall_thickness * 0.5
	var spacing := 2.0
	var count := int(_track.lap_length() / spacing)
	var colors := [Color(1, 0.25, 0.2), Color(1, 0.8, 0.2), Color(0.3, 0.9, 0.35), Color(0.3, 0.55, 1.0), Color(1, 0.45, 0.9)]
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	sphere.radial_segments = 8
	sphere.rings = 4
	var multimesh := _multimesh(sphere, count, true)
	for i in count:
		var d := _track.lap_length() * i / count
		# Sag between posts every 8 m.
		var sag := 0.25 * sin(PI * fmod(d, 8.0) / 8.0)
		var p := _track.point_at(d, lateral) + Vector3.UP * (_track.wall_height + 1.1 - sag)
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
		multimesh.set_instance_color(i, colors[i % colors.size()])
	_add_multimesh("StringLights", multimesh, _bulb_material)


# --- Tyre stacks on the infield side --------------------------------------------

func _build_tyre_stacks() -> void:
	var lateral := -_track.track_width * 0.5 - _track.wall_thickness - 0.6
	var spacing := 5.0
	var stacks := int(_track.lap_length() / spacing)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.22
	torus.outer_radius = 0.42
	torus.rings = 12
	torus.ring_segments = 8
	var multimesh := _multimesh(torus, stacks * 3, true)
	for i in stacks:
		var p := _track.point_at(_track.lap_length() * i / stacks, lateral)
		for level in 3:
			var index := i * 3 + level
			multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, p + Vector3.UP * (0.1 + level * 0.2)))
			var white := (i + level) % 4 == 0
			multimesh.set_instance_color(index, Color(0.85, 0.85, 0.82) if white else Color(0.07, 0.07, 0.07))
	var material := _material(Color.WHITE, 0.9)
	material.vertex_color_use_as_albedo = true
	_add_multimesh("TyreStacks", multimesh, material)


# --- Grandstand and crowd -------------------------------------------------------

func _build_grandstand() -> void:
	# Along the back straight (segment 3), outside the wall.
	var straight_start := _track.straight_length + PI * _track.turn_radius
	var stand_length := _track.straight_length * 0.7
	var start := straight_start + (_track.straight_length - stand_length) * 0.5
	var tiers := 6
	var first := _track.track_width * 0.5 + 3.0
	var root := Node3D.new()
	root.name = "Grandstand"
	add_child(root)
	var mid := _track.point_at(start + stand_length * 0.5, 0.0)
	var along := (_track.point_at(start + stand_length, 0.0) - _track.point_at(start, 0.0)).normalized()
	var out := _track.transform_at(start + stand_length * 0.5).basis.x
	if (_track.point_at(start + stand_length * 0.5, 1.0) - mid).dot(out) < 0.0:
		out = -out
	for tier in tiers:
		# Each tier is a block from the ground up to its seat height.
		var seat := _seat_height(tier)
		var step := _box(root, Vector3(1.2, seat, stand_length), Vector3.ZERO, Color(0.36, 0.33, 0.3))
		step.global_position = mid + out * (first + tier * 1.2) + Vector3.UP * seat * 0.5
		step.global_basis = Basis.looking_at(along, Vector3.UP)
	# Roof on posts.
	var roof := _box(root, Vector3(tiers * 1.2 + 2.0, 0.25, stand_length + 2.0), Vector3.ZERO, Color(0.55, 0.12, 0.1))
	roof.global_position = mid + out * (first + tiers * 0.6) + Vector3.UP * (_seat_height(tiers) + 3.5)
	roof.global_basis = Basis.looking_at(along, Vector3.UP)
	# Crowd: one capsule per seat, some empty.
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.22
	capsule.height = 1.0
	capsule.radial_segments = 6
	capsule.rings = 2
	var per_row := int(stand_length / 0.75)
	var multimesh := _multimesh(capsule, per_row * tiers, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var index := 0
	for tier in tiers:
		for s in per_row:
			var along_offset := -stand_length * 0.5 + (s + 0.5) * stand_length / per_row
			var p := mid + out * (first + tier * 1.2) + along * along_offset + Vector3.UP * (_seat_height(tier) + 0.5)
			var visible := rng.randf() < 0.8
			var scale := 1.0 if visible else 0.0001
			multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), p))
			multimesh.set_instance_color(index, Color.from_hsv(rng.randf(), rng.randf_range(0.2, 0.7), rng.randf_range(0.3, 0.8)))
			index += 1
	var crowd_material := _material(Color.WHITE, 0.9)
	crowd_material.vertex_color_use_as_albedo = true
	_add_multimesh("Crowd", multimesh, crowd_material, root)


func _seat_height(tier: int) -> float:
	return 0.8 + tier * 0.6


# --- Food booths ----------------------------------------------------------------

func _build_booths() -> void:
	# Around the outside of the near turn (segment 4).
	var turn_start := 2.0 * _track.straight_length + PI * _track.turn_radius
	var signs := [Color(1.0, 0.3, 0.2), Color(1.0, 0.85, 0.2), Color(0.3, 0.8, 1.0), Color(0.9, 0.35, 1.0), Color(0.4, 1.0, 0.4)]
	var count := 5
	for i in count:
		var d := turn_start + PI * _track.turn_radius * (i + 0.5) / count
		var xform := _track.transform_at(d, _track.track_width * 0.5 + 9.0)
		var booth := Node3D.new()
		booth.name = "Booth%d" % i
		booth.transform = xform
		add_child(booth)
		booth.rotate_object_local(Vector3.UP, -PI * 0.5)
		_box(booth, Vector3(4.0, 2.6, 3.0), Vector3(0, 1.3, 0), Color(0.75, 0.72, 0.65))
		var awning := _box(booth, Vector3(4.4, 0.12, 1.6), Vector3(0, 2.5, -2.0), signs[i])
		awning.rotation = Vector3(deg_to_rad(15.0), 0, 0)
		var sign := _box(booth, Vector3(3.0, 0.6, 0.1), Vector3(0, 3.2, -1.4), Color.WHITE)
		sign.material_override = _glow_material(signs[i], 3.0)
		if _light_budget() < 16:
			continue  # booth lights are the first to go on lower presets
		var light := OmniLight3D.new()
		light.light_color = signs[i].lerp(Color.WHITE, 0.5)
		light.light_energy = 1.5
		light.omni_range = 8.0
		light.position = Vector3(0, 2.2, -2.5)
		booth.add_child(light)


# --- Ferris wheel ---------------------------------------------------------------

func _build_ferris_wheel() -> void:
	var radius := 16.0
	var far_end := Vector3(0.0, 0.0, -_track.straight_length * 0.5 - _track.turn_radius - 45.0)
	var stand := Node3D.new()
	stand.name = "FerrisWheel"
	stand.position = far_end
	add_child(stand)
	for side in [-1.0, 1.0]:
		for lean in [-1.0, 1.0]:
			var leg := _box(stand, Vector3(0.5, radius + 4.0, 0.5), Vector3.ZERO, Color(0.4, 0.4, 0.45))
			leg.position = Vector3(lean * 4.0, (radius + 2.0) * 0.5, side * 1.5)
			leg.rotation = Vector3(0, 0, lean * 0.22)
	_wheel = Node3D.new()
	_wheel.position = Vector3(0, radius + 2.0, 0)
	stand.add_child(_wheel)
	var spokes := 16
	for i in spokes:
		var spoke := _box(_wheel, Vector3(0.18, radius * 2.0, 0.18), Vector3.ZERO, Color(0.5, 0.5, 0.55))
		spoke.rotation = Vector3(0, 0, PI * i / spokes)
	var rim_bulbs := 96
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	sphere.radial_segments = 8
	sphere.rings = 4
	var multimesh := _multimesh(sphere, rim_bulbs + spokes * 2, true)
	for i in rim_bulbs:
		var a := TAU * i / rim_bulbs
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(a), sin(a), 0) * radius))
		multimesh.set_instance_color(i, Color.from_hsv(float(i) / rim_bulbs, 0.8, 1.0))
	for i in spokes * 2:
		# Gondolas: bigger warm lights at the end of each spoke.
		var a := TAU * i / (spokes * 2)
		var t := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 2.2), Vector3(cos(a), sin(a), 0) * (radius + 0.8))
		multimesh.set_instance_transform(rim_bulbs + i, t)
		multimesh.set_instance_color(rim_bulbs + i, Color(1.0, 0.75, 0.35))
	_add_multimesh("Bulbs", multimesh, _bulb_material, _wheel)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.7, 0.5)
	glow.light_energy = 3.0
	glow.omni_range = 40.0
	glow.position = Vector3(0, radius + 2.0, 6.0)
	stand.add_child(glow)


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


func _add_multimesh(node_name: String, multimesh: MultiMesh, material: Material, parent: Node = self) -> void:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)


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
