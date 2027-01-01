# SPDX-License-Identifier: GPL-3.0-or-later
# One plain shape that casts the bodywork's shadow, in place of a dozen panels
# each drawn again for every lamp that throws shadows. It's made of the panels'
# own coarser versions, whose corners are the panels' corners, so it takes their
# dents along; whatever comes loose casts its own shadow again.
class_name CarShadow
extends MeshInstance3D

const SHADER := preload("res://shaders/car_shadow.gdshader")
## How far, in metres, the shape may lie off the metal it stands for.
const ROUGHLY := 0.012
## Dents reach the shadow this many seconds later at most. A pile-up reshapes a
## car's panels one by one for several frames; its shadow needn't follow each.
const EVERY := 0.1
## Set on a panel this casts for, so its debris knows to cast for itself.
const CASTS_FOR := &"casts_for"
## Inside the outline of the rest, whatever way the light falls.
const HIDDEN := ["Details/PaintTrim"]

static var _shared: ShaderMaterial
static var _worked_frame := -1

var _car: Node3D
var _visuals: DamageVisuals
var _panels: Array[Dictionary] = []  # {entry, holder, corners, indices}
var _wait := 0.0


## For a car whose panels DamageVisuals has taken over. Null without any.
static func install(car: Node3D) -> CarShadow:
	var visuals := car.get_node_or_null(^"DamageVisuals") as DamageVisuals
	if visuals == null:
		return null
	var shadow := CarShadow.new()
	shadow.name = "Shadow"
	shadow._car = car
	shadow._visuals = visuals
	car.add_child(shadow)
	return shadow


func _ready() -> void:
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = SHADER
	material_override = _shared
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for entry in _visuals._meshes:
		var panel := entry.instance as MeshInstance3D
		if panel.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		if str(_car.get_path_to(panel)) in HIDDEN:
			panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		_panels.append(_outline(entry))
		panel.set_meta(CASTS_FOR, true)
	_visuals.reshaped.connect(func() -> void: _wait = maxf(_wait, EVERY))
	var loose := _car.get_node_or_null(^"LooseParts") as LooseParts
	if loose != null:
		loose.changed.connect(rebuild)
	rebuild()


func _process(delta: float) -> void:
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			# One car a frame: a pile-up dents them all at once.
			if _worked_frame == Engine.get_process_frames():
				_wait = 0.001
				return
			_worked_frame = Engine.get_process_frames()
			rebuild()


## The coarsest version of a panel that's close enough, and the corners it uses.
func _outline(entry: Dictionary) -> Dictionary:
	# Bumpers and extras from the shop list no corners: each three are a triangle.
	var listed = entry.arrays[Mesh.ARRAY_INDEX]
	var indices: PackedInt32Array = listed if listed != null else PackedInt32Array(range(entry.original.size()))
	var best := -1.0
	for error: float in entry.lods:
		if error <= ROUGHLY and error > best:
			best = error
			indices = entry.lods[error]
	var place := {}
	var corners := PackedInt32Array()
	var own := PackedInt32Array()
	# Corners at the same place dent alike: a shadow has no use for the seams
	# between them.
	var at: PackedVector3Array = entry.original
	for corner in indices:
		if not place.has(at[corner]):
			place[at[corner]] = corners.size()
			corners.append(corner)
		own.append(place[at[corner]])
	var panel := entry.instance as MeshInstance3D
	var holder := panel.get_parent() as Node3D
	return {"entry": entry, "holder": holder if holder.has_meta("loose_hinge") else null, "corners": corners, "indices": own}


func rebuild() -> void:
	_wait = 0.0
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for panel in _panels:
		var holder := panel.holder as Node3D
		var in_place := holder == null or (holder.visible and holder.transform.is_equal_approx(Transform3D.IDENTITY))
		var instance := panel.entry.instance as MeshInstance3D
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if in_place else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if in_place:
			indices.append_array(DHCrush.shifted(panel.indices, vertices.size()))
			vertices.append_array(DHCrush.picked(panel.entry.current, panel.corners, panel.entry.to_car))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var shape := mesh as ArrayMesh
	if shape == null:
		shape = ArrayMesh.new()
		mesh = shape
	shape.clear_surfaces()
	if not indices.is_empty():
		shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
