# SPDX-License-Identifier: GPL-3.0-or-later
# The kinds of thing the game draws, as far as a graphics card is concerned:
# a material and the layout of the mesh it's on. Colours, textures and most
# numbers don't matter. The list is written by scripts/build-shader-kinds.gd
# and compiled at the first launch (see ShaderPrep.at_launch).
class_name ShaderKinds

const PATH := "res://assets/shader_kinds.json"
## What the photoreal trial draws besides; nobody else has to wait for it.
const PHOTOREAL_PATH := "res://assets/shader_kinds_photoreal.json"
## Shaders in that list with a richer one in their place on Ultra.
const ULTRA_INSTEAD := {"res://shaders/car_paint_photo.gdshader": "res://shaders/car_paint_ultra.gdshader"}
## Other shaders that only Ultra draws, besides those named *_ultra.
const ULTRA_ONLY := ["racer.gdshader", "far_lamps.gdshader"]
## Settings of a material that don't change its shader.
const IGNORED := ["render_priority", "resource_local_to_scene", "stencil_reference"]
const MATERIALS := ["StandardMaterial3D", "ORMMaterial3D", "ParticleProcessMaterial"]
const TEXTURES := ["GradientTexture1D", "CurveTexture", "CurveXYZTexture", "ImageTexture"]
## Shaders put together in code.
const BULBS := "bulbs"
const FOGGY_GROUND := "foggy ground"
const FOGGY_PHOTO_GROUND := "foggy photo ground"
const FOGGY_SNOWFIELD := "snowfield in thick fog"
const CREW := "crew"
const CUSTOM := [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]


static func all(photoreal := Photoreal.PARTS.any(Photoreal.on), ultra := Photoreal.ultra()) -> Array:
	if not photoreal:
		return _read(PATH)
	var seen := {}
	var kinds := _read(PATH)
	for kind: Dictionary in _read(PHOTOREAL_PATH):
		if not ultra and only_ultra(kind):
			continue
		var swapped := _swapped(kind, ultra)
		var key := JSON.stringify(swapped)
		if not seen.has(key):
			seen[key] = true
			kinds.append(swapped)
	return kinds


## Whether only the Ultra preset draws this kind: the list holds those too.
static func only_ultra(kind: Dictionary) -> bool:
	var file := str(kind.material.get("shader", "")).get_file()
	return file.ends_with("_ultra.gdshader") or file in ULTRA_ONLY


## A kind as Ultra draws it, where that's with another shader.
static func _swapped(kind: Dictionary, ultra: bool) -> Dictionary:
	if ultra and ULTRA_INSTEAD.has(kind.material.get("shader", "")):
		kind.material.shader = ULTRA_INSTEAD[kind.material.shader]
	return kind


static func _read(path: String) -> Array:
	var list = JSON.parse_string(FileAccess.get_file_as_string(path))
	return list if list is Array else []


## The ones used at this quality.
static func used(lite: bool) -> Array:
	return all().filter(func(kind: Dictionary) -> bool: return is_used(kind, lite))


static func is_used(kind: Dictionary, lite: bool) -> bool:
	var file := str(kind.material.get("shader", "")).get_file().get_basename()
	return not (file in ["car_paint", "car_art", "car_panel"] and lite or file.ends_with("_lite") and not lite)


## What one thing is made of, as plain data: a kind for each surface.
static func kinds_of(thing: GeometryInstance3D) -> Array[Dictionary]:
	var kinds: Array[Dictionary] = []
	var mesh := ShaderPrep.mesh_of(thing)
	if mesh == null:
		return kinds
	for i in mesh.get_surface_count():
		var material := thing.material_override
		if material == null:
			material = (thing as MeshInstance3D).get_active_material(i) if thing is MeshInstance3D else mesh.surface_get_material(i)
		# As text: JSON's numbers can't hold all the bits.
		var kind := {"material": _look_of(material), "format": str(mesh.surface_get_format(i) if mesh is ArrayMesh else 0),
			"shadow": thing.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF}
		if thing is MultiMeshInstance3D:
			kind.many = [thing.multimesh.use_colors, thing.multimesh.use_custom_data]
		elif thing is GPUParticles3D:
			kind.particles = _look_of(thing.process_material)
		kinds.append(kind)
	return kinds


## A material's switches and choices that aren't at their usual setting, and
## for particles which curves they follow.
static func _look_of(material: Material) -> Dictionary:
	if material == null:
		return {"class": "StandardMaterial3D"}
	if material is ShaderMaterial:
		var path: String = material.shader.resource_path
		if path.is_empty():
			match material.shader:
				var made when made == SurfaceMaterials.foggy_ground():
					path = FOGGY_GROUND
				var made when made == PhotoGround.foggy_ground():
					path = FOGGY_PHOTO_GROUND
				var made when made == PhotoGround.foggy_ground(PhotoGround.SNOWFIELD_SHADER):
					path = FOGGY_SNOWFIELD
				var made when made == PhotorealCrew.shader():
					path = CREW
				_:
					path = BULBS
		return {"shader": path}
	var look := {"class": material.get_class()}
	var plain: Material = ClassDB.instantiate(material.get_class())
	for property in material.get_property_list():
		var title: String = property.name
		if not property.usage & PROPERTY_USAGE_STORAGE or title in IGNORED:
			continue
		var value = material.get(title)
		if property.type in [TYPE_BOOL, TYPE_INT] and value != plain.get(title):
			look[title] = value
		elif value is Texture2D and material is ParticleProcessMaterial:
			look[title] = value.get_class()
	return look


static func material_of(look: Dictionary) -> Material:
	if look.has("shader"):
		var made := ShaderMaterial.new()
		match look.shader:
			BULBS:
				made.shader = FairDressing.bulb_shader()
			CREW:
				made.shader = PhotorealCrew.shader()
			FOGGY_GROUND:
				made.shader = SurfaceMaterials.foggy_ground()
			FOGGY_PHOTO_GROUND:
				made.shader = PhotoGround.foggy_ground()
			FOGGY_SNOWFIELD:
				made.shader = PhotoGround.foggy_ground(PhotoGround.SNOWFIELD_SHADER)
			_:
				made.shader = load(look.shader) as Shader
		return made
	if not look.get("class") in MATERIALS:
		return null
	var material: Material = ClassDB.instantiate(look["class"])
	for title: String in look:
		if title == "class":
			continue
		var value = look[title]
		if value is String:
			if value in TEXTURES:
				material.set(title, ClassDB.instantiate(value))
		else:
			material.set(title, value if value is bool else int(value))
	return material


## Something small to draw that's of this kind.
static func sample(kind: Dictionary) -> GeometryInstance3D:
	var mesh := triangle(int(str(kind.format)))
	mesh.surface_set_material(0, material_of(kind.material))
	var thing: GeometryInstance3D
	if kind.has("particles"):
		var bits := GPUParticles3D.new()
		bits.amount = 1
		bits.process_material = material_of(kind.particles)
		bits.draw_pass_1 = mesh
		thing = bits
	elif kind.has("many"):
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = kind.many[0]
		many.use_custom_data = kind.many[1]
		many.mesh = mesh
		many.instance_count = 1
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = many
		thing = instance
	else:
		var single := MeshInstance3D.new()
		single.mesh = mesh
		thing = single
	thing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	thing.extra_cull_margin = FirstLook.EVERYWHERE
	return thing


## One triangle with a mesh format's data; 0 stands for Godot's own shapes.
static func triangle(format: int) -> ArrayMesh:
	var box := ArrayMesh.new()
	if format == 0:
		box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
		return box
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.RIGHT])
	if format & Mesh.ARRAY_FORMAT_NORMAL:
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	if format & Mesh.ARRAY_FORMAT_TANGENT:
		arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	if format & Mesh.ARRAY_FORMAT_COLOR:
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	if format & Mesh.ARRAY_FORMAT_TEX_UV:
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.UP, Vector2.RIGHT])
	if format & Mesh.ARRAY_FORMAT_TEX_UV2:
		arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.UP, Vector2.RIGHT])
	var flags := format & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
	for i in CUSTOM.size():
		if not format & (Mesh.ARRAY_FORMAT_CUSTOM0 << i):
			continue
		var shift := Mesh.ARRAY_FORMAT_CUSTOM_BASE + i * Mesh.ARRAY_FORMAT_CUSTOM_BITS
		var type := (format >> shift) & Mesh.ARRAY_FORMAT_CUSTOM_MASK
		flags |= type << shift
		if type >= Mesh.ARRAY_CUSTOM_R_FLOAT:
			var numbers := PackedFloat32Array()
			numbers.resize(3 * (type - Mesh.ARRAY_CUSTOM_R_FLOAT + 1))
			arrays[CUSTOM[i]] = numbers
		else:
			var bytes := PackedByteArray()
			bytes.resize(3 * (8 if type == Mesh.ARRAY_CUSTOM_RGBA_HALF else 4))
			arrays[CUSTOM[i]] = bytes
	if format & Mesh.ARRAY_FORMAT_INDEX:
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return box
