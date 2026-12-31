# SPDX-License-Identifier: GPL-3.0-or-later
# Dust, smoke and flying mud for the photoreal trial (see CarEffects). The
# pictures are computed by scripts/photoreal/build-dust.py.
class_name PhotoDust
extends RefCounted

const FOLDER := "res://assets/photoreal/dust/"
const DUST := preload("res://shaders/photoreal/dust.gdshader")
const SPATTER := preload("res://shaders/photoreal/spatter.gdshader")
## Damp clay gives off a little where it has dried on top.
const OFF_PACKED_CLAY := 0.4
## As white as what it came off, or it looks like dirt in the air.
const POWDER := Color(0.93, 0.97, 1.0, 0.14)
## Dry clay as fine as flour is paler than the ground it came from.
const CLAY := Color(0.4, 0.3, 0.215, 0.15)

static var _material: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = DUST
		_material.set_shader_parameter("right_left_up_cover", load(FOLDER + "dust_right_left_up_cover.png"))
		_material.set_shader_parameter("down_front_back", load(FOLDER + "dust_down_front_back.png"))
	return _material


## The same kinds of haze as CarEffects has; its pictures are fainter.
static func color_of(plain: Color) -> Color:
	if plain == CarEffects.SNOW_COLOR:
		return POWDER
	return CLAY if plain == CarEffects.DUST_COLOR else Color(plain, plain.a * 0.8)


## Hangs about longer than the plain dust, and spreads further as it thins.
static func billow(particles: GPUParticles3D, density: float) -> void:
	particles.amount = maxi(4, int(96 * density))
	particles.lifetime = 3.6
	particles.visibility_aabb = AABB(Vector3(-22, -4, -22), Vector3(44, 16, 44))
	var process := particles.process_material as ParticleProcessMaterial
	process.scale_min = 0.7
	process.scale_max = 1.5
	process.gravity = Vector3(0.35, 0.12, 0.2)  # a breath of wind
	process.anim_speed_min = 1.0
	process.anim_speed_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.45))
	grow.add_point(Vector2(0.25, 1.0))
	grow.add_point(Vector2(1.0, 1.9))
	grow.max_value = 2.0
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture


static func spatter(snow := false) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE * (1.15 if snow else 0.62)
	var look := ShaderMaterial.new()
	look.shader = SPATTER
	look.set_shader_parameter("sheet", load(FOLDER + ("snow.png" if snow else "spatter.png")))
	if snow:
		look.set_shader_parameter("roughness", 0.95)
	mesh.material = look
	return mesh


## A lump of clay, with enough corners to look round and rough.
static func clod() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 0.03
	ball.height = 0.05
	ball.radial_segments = 14
	ball.rings = 8
	var noise := FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 14.0
	var arrays := ball.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		st.add_vertex(points[index] * (1.0 + 0.75 * noise.get_noise_3dv(points[index])))
	st.generate_normals()
	st.index()
	var mesh := st.commit()
	var clay := StandardMaterial3D.new()
	clay.vertex_color_use_as_albedo = true
	clay.roughness = 0.9
	clay.metallic_specular = 0.25
	clay.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	clay.distance_fade_min_distance = 1.0
	clay.distance_fade_max_distance = 2.5
	mesh.surface_set_material(0, clay)
	return mesh
