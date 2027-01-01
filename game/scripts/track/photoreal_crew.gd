# SPDX-License-Identifier: GPL-3.0-or-later
# The people who work at the track, for the photoreal trial: the crowd's
# (PhotorealFair.people) in a hi-vis vest or an overall, who shift from foot to
# foot where they stand. Their shader is person.gdshader with a few lines put
# in, so whatever the crowd learns they learn too.
class_name PhotorealCrew
extends RefCounted

enum Outfit { ORANGE_VEST, YELLOW_VEST, OVERALL }

const DRESS := "res://shaders/photoreal/crew_dress.gdshaderinc"
## What goes in front of which line of person.gdshader.
const PUT_IN := {
	"void vertex() {": "#include \"%s\"\n\n" % DRESS,
	"\t//POSED": "\tVERTEX += NORMAL * padding(VERTEX);\n",
	"\tVERTEX -= NORMAL * slimmer;": "\tVERTEX = shifted(VERTEX, seed, TIME);\n",
	"\tALBEDO = albedo;": "\tfloat dressed = 0.0;\n\tdress(albedo, dressed, at_rest, who.a, hand || hair || cap, texture(macro_noise, at_rest.xy * 1.7 + at_rest.z + who.a * 5.0).r);\n",
	"\tAO = open_sky;": "\tROUGHNESS = mix(ROUGHNESS, 0.9, dressed);\n\tSPECULAR = mix(SPECULAR, 0.15, dressed);\n\tBACKLIGHT *= 1.0 - dressed;\n",
}

static var _shader: Shader
static var _materials := {}


static func shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = worked_in(PhotorealFair.PERSON_SHADER.code)
	return _shader


## The person shader's `code` with the crew's lines in it.
static func worked_in(code: String) -> String:
	for line: String in PUT_IN:
		code = code.replace(line, PUT_IN[line] + line)
	return code


static func material(person: int, outfit: Outfit) -> ShaderMaterial:
	var key := Vector2i(person, outfit)
	if not _materials.has(key):
		var own: ShaderMaterial = PhotorealFair.people()[person].material
		var made := ShaderMaterial.new()
		made.shader = shader()
		for uniform in PhotorealFair.PERSON_SHADER.get_shader_uniform_list():
			made.set_shader_parameter(uniform.name, own.get_shader_parameter(uniform.name))
		made.set_shader_parameter("outfit", outfit)
		_materials[key] = made
	return _materials[key]


## Crew on their feet; `spots` on the ground, -Z the way they face.
static func stand(root: Node3D, spots: Array[Transform3D]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 37
	for i in spots.size():
		# A step of five goes round all of them before anyone comes again.
		var person := (i * 5 + 1) % PhotorealFair.people().size()
		var size := rng.randf_range(0.95, 1.04)
		var at := spots[i].translated(Vector3.UP * PhotorealFair.SEAT * size).scaled_local(Vector3.ONE * size)
		var dye: Color = PhotorealFair.DYES[rng.randi_range(0, PhotorealFair.DYES.size() - 1)]
		var here := [[at, Color(dye, 1.0 + rng.randf_range(0.01, 0.99))]]
		for level in 3:
			var node := PhotorealFair._people_mesh(PhotorealFair.people()[person].meshes[level], here)
			node.name = "Crew%d_%d" % [i, level]
			node.material_override = material(person, i % Outfit.size() as Outfit)
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_begin = PhotorealFair.CROWD_RANGES[level - 1] if level > 0 else 0.0
			node.visibility_range_end = PhotorealFair.CROWD_RANGES[level] if level < 2 else 150.0
			root.add_child(node)
		root.add_child(PhotorealFair._still_shadows(person, here))


## As PhotorealFair.set_winter.
static func set_winter(snowy: bool) -> void:
	for made: ShaderMaterial in _materials.values():
		made.set_shader_parameter("winter", float(snowy))
