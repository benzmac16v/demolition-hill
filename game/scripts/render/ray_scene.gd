# SPDX-License-Identifier: GPL-3.0-or-later
# Keeps the graphics card's ray tracing copy of a scene up to date: every
# solid mesh under `root`, where it is this frame and, as cars crumple, the
# shape it's in. RayLighting traces rays through it.
#
# What a ray needs to know of a surface is kept simple: one colour per
# object (times a colour per triangle). Anything that's also on screen gets
# its real look from there.
class_name RayScene
extends Node

## Shaders that open holes where the vertex colour is clear.
const HOLED := ["car_paint", "car_paint_lite", "car_panel", "car_panel_lite", "car_paint_photo", "car_paint_ultra"]
## Shaders whose vertex colours are a code for something else, not a colour.
const CODED := ["spectator", "track_dirt", "track_asphalt", "track_snow", "terrain_ground", "surface", "wall", "parked_car_near", "service_truck_near", "track_dirt_photo", "ground_photo", "driver_photo", "racer", "car_tire_photo", "track_asphalt_photo", "track_snow_photo", "snowfield_photo", "snow_cap_photo"]
## Marks the detailed one of two figures; rays make do with the other.
const FINER := &"finer"
## Set on what's too far off to throw light on anything here, or get any, and on
## small or hidden parts of cars: each costs time every frame to keep up with.
const APART := &"apart"
## Names of a node's materials that rays pass by: rails and edgings so thin
## that no reflection shows them, in the way of every ray that goes near.
const TOO_THIN := &"too_thin"
## Not worth a ray: too small, too many.
## The photoreal trial's people are only in their seats once their shader has
## bent them, and its fence is blended, so what's behind it fills the pixel.
const LEFT_OUT := ["cigarette_smoke", "grass_blades", "person", "person_far", "contact", "under_car", "ruts", "parked_car_far", "parked_glass", "service_truck_far", "service_glass", "chain_link", "grass_photo", "tree_views", "driver_photo_hair", "car_shadow", "tree_near"]
const PLAIN := {"car_tire": Color(0.035, 0.033, 0.03), "spectator": Color(0.2, 0.16, 0.14), "driver_photo": Color(0.2, 0.16, 0.14), "racer": Color(0.16, 0.14, 0.13), "wall_sign": Color(0.3, 0.27, 0.22), "parked_car_near": Color(0.19, 0.18, 0.17), "service_truck_near": Color(0.3, 0.23, 0.15), "track_dirt_photo": Color(0.24, 0.17, 0.115), "ground_photo": Color(0.12, 0.11, 0.05), "car_tire_photo": Color(0.035, 0.033, 0.03), "track_asphalt_photo": Color(0.12, 0.114, 0.107), "track_snow_photo": Color(0.45, 0.45, 0.46), "snowfield_photo": Color(0.6, 0.63, 0.68), "snow_cap_photo": Color(0.6, 0.63, 0.68)}
const MAIN_TEXTURE := {"track_dirt": "groove_albedo", "track_asphalt": "a_albedo", "track_snow": "packed_albedo", "terrain_ground": "a_albedo",
	"trailer_deck": "albedo_tex", "wall_concrete": "albedo_tex", "wall": "albedo_tex"}
const TINT := {"track_dirt": "clay_tint", "track_asphalt": "tint", "terrain_ground": "tint", "wall_concrete": "tint"}
## Which rays can meet a thing: SOLID stops them; SCREEN (chain-link) only
## answers when asked what a pixel is made of, as rays mostly go through.
const SOLID := 0x01
const SCREEN := 0x02
const LAMP_GLOW := 3.0
const TRIANGLE_BYTES := 8
const THING_BYTES := 32
## Room for what turns up later (parts knocked off).
const SPARE_THINGS := 512
## Frames within which each piece of still scenery gets its look over.
const STILL_TURNS := 16
const SPARE_TRIANGLES := 200000

## One surface of one mesh on the card.
class Shape:
	var mesh: Mesh
	var surface := 0
	var vertices: RID   # the engine's own buffer; a new one when the mesh is rebuilt
	var corner_count := 0
	var indices: RID
	var index_count := 0
	var first_triangle := 0
	var blas: RID

## One object in the scene: a mesh surface, or all copies in a MultiMesh.
class Thing:
	var node: GeometryInstance3D
	var shape: Shape
	var copies: Array[Transform3D] = []
	var placed: Array[RDAccelerationStructureInstance] = []
	var at := Transform3D()
	var shown := false
	var mask := SOLID
	var still := false     # scenery that has never moved
	var followed := false  # whether `at` is a place it has been shown at

var root: Node
## What rays can hit this frame. Only what's shown: the card refuses the whole
## scene if one shape in it is gone, and hidden or removed things lose theirs.
var instances: Array[RDAccelerationStructureInstance] = []
var tlas: RID
var things_buffer: RID
var triangles_buffer: RID

var _device: RenderingDevice
var _things: Array[Thing] = []
var _shapes := {}  # mesh -> {surface: Shape}
var _pending: Array[GeometryInstance3D] = []
var _triangles := PackedByteArray()
var _thing_data := PackedByteArray()
var _triangle_count := 0
var _triangle_room := 0
var _thing_count := 0
var _thing_room := 0
var _copy_count := 0
var _copy_room := 0
var _changed := false
var _removed := false
var _turn := 0
var _averages := {}
# The engine wants every object to name a hit shader, though rays traced from
# a compute shader never run one: a pipeline that only exists to provide it.
var _hit_shaders: Array[RID] = []
var _hit_pipeline: RID
var _hit_table: RID
var _hit_range := -1

const NO_SHADER := "#version 460\n#extension GL_EXT_ray_tracing : require\n%s\nvoid main() {}\n"


func setup(scene_root: Node) -> void:
	root = scene_root
	_device = RenderingServer.get_rendering_device()
	_make_hit_table()
	# After everything that moves things or bends metal.
	process_priority = 1000
	_find(root)
	for node in _pending:
		_add(node)
	_pending.clear()
	follow_all()
	_copy_room = _copy_count + SPARE_THINGS
	_triangle_room = _triangle_count + SPARE_TRIANGLES
	_thing_room = _thing_count + SPARE_THINGS
	_triangles.resize(_triangle_room * TRIANGLE_BYTES)
	_thing_data.resize(_thing_room * THING_BYTES)
	triangles_buffer = _device.storage_buffer_create(_triangles.size(), _triangles)
	things_buffer = _device.storage_buffer_create(_thing_data.size(), _thing_data)
	# On the card now, and written there directly from here on.
	_triangles = PackedByteArray()
	_thing_data = PackedByteArray()
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
		get_tree().node_removed.disconnect(_on_node_removed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_release()


## Gives everything back to the card (which waits for frames still using it).
func _release() -> void:
	if _device == null:
		return
	for rid in [tlas, things_buffer, triangles_buffer]:
		if rid.is_valid():
			_device.free_rid(rid)
	for rid in [_hit_table, _hit_pipeline] + _hit_shaders:
		if rid.is_valid():
			_device.free_rid(rid)
	for shapes: Dictionary in _shapes.values():
		for shape: Shape in shapes.values():
			_drop(shape)
	_shapes.clear()
	_things.clear()
	instances.clear()
	tlas = RID()


## How many copies of things rays can hit.
func size() -> int:
	return instances.size()


## Called while a frame is drawn, before any ray is traced.
func build() -> bool:
	if instances.is_empty():
		return false
	if not tlas.is_valid():
		tlas = _device.tlas_create(_copy_room, RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	return tlas.is_valid() and _device.tlas_build(tlas, instances) == OK


func _make_hit_table() -> void:
	var source := RDShaderSource.new()
	source.source_raygen = NO_SHADER % ""
	source.source_closest_hit = NO_SHADER % "layout(location = 0) rayPayloadInEXT float unused;"
	var spirv := _device.shader_compile_spirv_from_source(source)
	var shader := _device.shader_create_from_spirv(spirv, "RaysUnused")
	_hit_shaders = [shader]
	var start := RDPipelineShader.new()
	start.shader = shader
	var hit := RDHitGroup.new()
	hit.closest_hit_shader = start
	_hit_pipeline = _device.raytracing_pipeline_create([start], [], [hit], 1)
	_hit_table = _device.hit_sbt_create(_hit_pipeline, 1)
	_hit_range = _device.hit_sbt_range_alloc(_hit_table, 1)
	_device.hit_sbt_range_update(_hit_table, _hit_range, 0, PackedInt32Array([0]))


func _process(_delta: float) -> void:
	for node in _pending:
		if is_instance_valid(node) and node.is_inside_tree():
			_add(node)
	_pending.clear()
	follow_all(not _removed)
	_removed = false


## Brings the rays' scene up to date. Scenery that has never moved is most of
## it: with `take_turns`, each piece is only looked at every STILL_TURNS frames.
func follow_all(take_turns := false) -> void:
	var gone := false
	_turn = (_turn + 1) % STILL_TURNS
	for i in _things.size():
		var thing := _things[i]
		if take_turns and thing.still and i % STILL_TURNS != _turn:
			continue
		_follow(thing)
		gone = gone or not is_instance_valid(thing.node)
	if gone:
		_things = _things.filter(func(thing: Thing) -> bool: return is_instance_valid(thing.node))
	if _changed:
		_changed = false
		instances.clear()
		for thing in _things:
			if thing.shown:
				instances.append_array(thing.placed)


func _on_node_added(node: Node) -> void:
	# Wait for whoever added it to finish dressing it up.
	if node is GeometryInstance3D and root.is_ancestor_of(node):
		_pending.append(node)


## What's gone must leave the scene at once: the card refuses all of it over
## one missing shape.
func _on_node_removed(node: Node) -> void:
	if node is GeometryInstance3D:
		_removed = true


## Whether a node can go anywhere, as cars and their parts do.
static func is_mobile(node: Node) -> bool:
	var above := node
	while above != null:
		if above is PhysicsBody3D and (not above is StaticBody3D or above is AnimatableBody3D):
			return true
		above = above.get_parent()
	return false


func _find(node: Node) -> void:
	if node is GeometryInstance3D:
		_pending.append(node)
	for child in node.get_children():
		_find(child)


func _add(node: GeometryInstance3D) -> void:
	var mesh: Mesh
	var copies: Array[Transform3D] = [Transform3D()]
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		var multimesh := (node as MultiMeshInstance3D).multimesh
		mesh = multimesh.mesh
		copies.clear()
		for i in (multimesh.instance_count if multimesh.visible_instance_count < 0 else multimesh.visible_instance_count):
			copies.append(multimesh.get_instance_transform(i))
	if mesh == null or copies.is_empty() or String(node.name).begins_with("Clods") or node.has_meta(FINER) or node.has_meta(APART):
		return
	for surface in mesh.get_surface_count():
		var material := node.material_override
		if material == null and node is MeshInstance3D:
			material = (node as MeshInstance3D).get_active_material(surface)
		elif material == null:
			material = mesh.surface_get_material(surface)
		var mask := mask_of(material)
		if mask == 0 or (material != null and material.resource_name in node.get_meta(TOO_THIN, [])):
			continue
		if triangles_buffer.is_valid() and _thing_count >= _thing_room:
			return  # a huge pile of scrap: the rest goes without
		var shape := _shape_of(mesh, surface, material)
		if shape == null:
			continue
		var thing := Thing.new()
		thing.node = node
		thing.shape = shape
		thing.copies = copies
		thing.mask = mask
		thing.still = not is_mobile(node)
		for i in copies.size():
			var instance := RDAccelerationStructureInstance.new()
			instance.id = _thing_count
			instance.mask = 0
			instance.hit_sbt_range = _hit_range
			instance.flags = RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT
			instance.blas = shape.blas
			thing.placed.append(instance)
		if _copy_room > 0 and _copy_count + copies.size() > _copy_room:
			return
		_copy_count += copies.size()
		_write_thing(look_of(node, material, _average), shape.first_triangle)
		_things.append(thing)


## SOLID, SCREEN, or 0 for what rays needn't know about (glass, smoke, grass).
static func mask_of(material: Material) -> int:
	if material is BaseMaterial3D:
		match (material as BaseMaterial3D).transparency:
			BaseMaterial3D.TRANSPARENCY_DISABLED:
				return SOLID
			BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
				return SCREEN
		return 0
	if material is ShaderMaterial and (kind_of(material) in LEFT_OUT or kind_of(material) == ""):
		return 0
	return SOLID


static func kind_of(material: Material) -> String:
	if material is ShaderMaterial and (material as ShaderMaterial).shader != null:
		return (material as ShaderMaterial).shader.resource_path.get_file().get_basename()
	return ""


## What a ray sees of a material: {"color": linear Color, "metal": float,
## "glow": linear Color}. `average` gives a texture's mean colour.
static func look_of(node: GeometryInstance3D, material: Material, average: Callable) -> Dictionary:
	var look := {"color": Color(0.5, 0.5, 0.5), "metal": 0.0, "glow": Color.BLACK}
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		look.color = base.albedo_color.srgb_to_linear()
		if base.albedo_texture != null:
			look.color *= average.call(base.albedo_texture)
		look.metal = base.metallic
		if base.emission_enabled:
			look.glow = base.emission.srgb_to_linear() * base.emission_energy_multiplier
		return look
	var kind := kind_of(material)
	if kind == "":
		return look
	var shader := material as ShaderMaterial
	if kind in HOLED:
		var paint = node.get_instance_shader_parameter("paint")
		look.color = (paint as Color).srgb_to_linear() if paint is Color else Color(0.32, 0.01, 0.007)
	elif PLAIN.has(kind):
		look.color = PLAIN[kind]
	elif MAIN_TEXTURE.has(kind):
		var texture = shader.get_shader_parameter(MAIN_TEXTURE[kind])
		if texture is Texture2D:
			look.color = average.call(texture)
		var tint = shader.get_shader_parameter(TINT[kind]) if TINT.has(kind) else null
		if tint is Color:
			look.color *= (tint as Color).srgb_to_linear()
		if kind == "track_dirt":
			# Mostly damp: darker and browner than the dry clay in the texture.
			look.color = (look.color as Color).lerp(Color.WHITE * (look.color as Color).get_luminance(), 0.3) * 0.65
		elif kind == "trailer_deck":
			look.metal = 0.5
	elif kind == "surface":
		# Paint, or the scan with a tint (see PhotorealFair.SURFACES).
		var tint = shader.get_shader_parameter("tint")
		look.color = (tint as Color).srgb_to_linear() if tint is Color else Color.WHITE
		if not shader.get_shader_parameter("painted"):
			look.color *= average.call(shader.get_shader_parameter("albedo_tex"))
			look.metal = shader.get_shader_parameter("metal") if shader.get_shader_parameter("metal") else 0.0
	elif kind in ["car_lamp", "car_lamp_photo"]:
		look.color = Color(0.2, 0.2, 0.2)
		look.glow = Color.WHITE * LAMP_GLOW
	else:
		look.color = Color.WHITE  # cab and running gear: all in the vertex colours
	return look


func _average(texture: Texture2D) -> Color:
	if not _averages.has(texture):
		var image := texture.get_image()
		if image == null or image.is_empty():
			return Color(0.5, 0.5, 0.5)
		image = image.duplicate() as Image
		if image.is_compressed():
			image.decompress()
		image.clear_mipmaps()
		image.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
		_averages[texture] = image.get_pixel(0, 0).srgb_to_linear()
	return _averages[texture]


func _write_thing(look: Dictionary, first_triangle: int) -> void:
	var color: Color = look.color
	var glow: Color = look.glow
	var data := PackedFloat32Array([color.r, color.g, color.b, look.metal, glow.r, glow.g, glow.b, 0.0]).to_byte_array()
	data.encode_u32(28, first_triangle)
	if things_buffer.is_valid():
		_device.buffer_update(things_buffer, _thing_count * THING_BYTES, THING_BYTES, data)
	else:
		_thing_data.append_array(data)
	_thing_count += 1


func _shape_of(mesh: Mesh, surface: int, material: Material) -> Shape:
	if not _shapes.has(mesh):
		_shapes[mesh] = {}
	if _shapes[mesh].has(surface):
		return _shapes[mesh][surface]
	if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
		return null
	var arrays := mesh.surface_get_arrays(surface)
	var kind := kind_of(material)
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null and not kind in CODED else PackedColorArray()
	var packed := DHRayMesh.pack(arrays[Mesh.ARRAY_VERTEX], corners, colors, kind in HOLED)
	var indices: PackedByteArray = packed[0]
	var triangles: PackedByteArray = packed[1]
	var count := triangles.size() / TRIANGLE_BYTES
	if count == 0 or (triangles_buffer.is_valid() and _triangle_count + count > _triangle_room):
		return null
	var shape := Shape.new()
	shape.mesh = mesh
	shape.surface = surface
	shape.index_count = indices.size() / 4
	shape.indices = _device.index_buffer_create(shape.index_count, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, indices, false,
		RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT)
	shape.first_triangle = _triangle_count
	if triangles_buffer.is_valid():
		_device.buffer_update(triangles_buffer, _triangle_count * TRIANGLE_BYTES, triangles.size(), triangles)
	else:
		_triangles.append_array(triangles)
	_triangle_count += count
	if not _shape_up(shape):
		return null
	_shapes[mesh][surface] = shape
	return shape


## A surface's format and number of corners. An ArrayMesh knows them itself. Asking
## the engine for its surface fetches every corner back from the card, and the
## processor and the card then wait for each other: 3 ms for each bent panel.
static func measure_of(mesh: Mesh, surface: int) -> Vector2i:
	if mesh is ArrayMesh:
		return Vector2i((mesh as ArrayMesh).surface_get_format(surface), (mesh as ArrayMesh).surface_get_array_len(surface))
	var info := RenderingServer.mesh_get_surface(mesh.get_rid(), surface)
	return Vector2i(info.format, info.vertex_count)


## (Re)builds a shape from the mesh the engine is drawing right now.
func _shape_up(shape: Shape) -> bool:
	var measure := measure_of(shape.mesh, shape.surface)
	if measure.x & RenderingServer.ARRAY_FLAG_COMPRESS_ATTRIBUTES or measure.x & RenderingServer.ARRAY_FLAG_USE_2D_VERTICES:
		return false  # none of ours are
	shape.vertices = RenderingServer.mesh_surface_get_vertex_buffer_rd_rid(shape.mesh.get_rid(), shape.surface)
	shape.corner_count = measure.y
	var geometry := RDAccelerationStructureGeometry.new()
	geometry.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	geometry.vertex_buffer = shape.vertices
	geometry.vertex_count = shape.corner_count
	geometry.vertex_stride = 12
	geometry.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	geometry.index_buffer = shape.indices
	geometry.index_count = shape.index_count
	shape.blas = _device.blas_create([geometry], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	return shape.blas.is_valid() and _device.blas_build(shape.blas) == OK


func _drop(shape: Shape) -> void:
	# The card's copy goes with the buffers it was made from.
	if shape.indices.is_valid():
		_device.free_rid(shape.indices)


func _follow(thing: Thing) -> void:
	var node := thing.node
	var visible := is_instance_valid(node) and node.is_inside_tree() and node.is_visible_in_tree()
	if visible:
		var shape := thing.shape
		if shape.mesh is ArrayMesh:
			if shape.mesh.get_surface_count() <= shape.surface:
				visible = false
			elif RenderingServer.mesh_surface_get_vertex_buffer_rd_rid(shape.mesh.get_rid(), shape.surface) != shape.vertices:
				visible = _shape_up(shape)
		if visible and thing.placed[0].blas != shape.blas:
			for instance in thing.placed:
				instance.blas = shape.blas
	if visible:
		var at := node.get_global_transform_interpolated()
		if at != thing.at or not thing.shown:
			if thing.followed and at != thing.at:
				thing.still = false
			thing.at = at
			for i in thing.placed.size():
				thing.placed[i].transform = at * thing.copies[i]
	thing.followed = thing.followed or visible
	if visible != thing.shown:
		thing.shown = visible
		_changed = true
		for instance in thing.placed:
			instance.mask = thing.mask if visible else 0
