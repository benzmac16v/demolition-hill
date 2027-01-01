# SPDX-License-Identifier: GPL-3.0-or-later
# What the concrete barrier looks like in the photoreal trial. RaceTrack decides
# where it stands and what's solid; here six castings (see
# scripts/photoreal/build-wall-panels.py) are strung along it, none quite in line
# with the next, and every few of them become one mesh: cheap to draw, and far
# off simpler.
class_name PhotorealWalls
extends RefCounted

const SHADER := preload("res://shaders/photoreal/wall.gdshader")
const FOLDER := PhotorealFair.FOLDER + "walls/"
const PANELS := 6
const LEVELS := 3
## How long the panels are in their model, and the gap they're set with.
const LENGTH := 3.0
const JOINT := 0.014
const PER_PIECE := 9
## Metres each simpler version may be off by: the engine picks by what a pixel
## covers where the piece is.
const LEVEL_ERRORS := [0.0, 0.011, 0.045]
## How far a panel may stand from where it should, metres: a crane put them
## there, and cars have leaned on them since. The solid wall knows nothing of it.
const ASKEW := 0.015
const SUNK := 0.03
## Share of the signs that are boards on the wall rather than paint.
const BOARDS := 0.27

static var _castings := []


## [[vertices, normals, uvs, uv2s, colours, indices] for each level] for each
## casting. `uv2s` is metres along it and up from the ground.
static func castings() -> Array:
	if _castings.is_empty():
		var scene := (load(FOLDER + "panels.glb") as PackedScene).instantiate()
		for k in PANELS:
			var levels := []
			for level in LEVELS:
				var arrays := (scene.find_child("panel%d_lod%d" % [k, level], true, false) as MeshInstance3D).mesh.surface_get_arrays(0)
				var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var along := PackedVector2Array()
				along.resize(points.size())
				for i in points.size():
					along[i] = Vector2(points[i].z, points[i].y)
				levels.append([points, arrays[Mesh.ARRAY_NORMAL], arrays[Mesh.ARRAY_TEX_UV], along, arrays[Mesh.ARRAY_COLOR], arrays[Mesh.ARRAY_INDEX]])
			_castings.append(levels)
		scene.free()
	return _castings


## Where panel `i` of a wall stands, given the solid box it's drawn for.
static func set_down(place: Transform3D, i: int, tall: float, footing: float, rng: RandomNumberGenerator) -> Transform3D:
	var length := place.basis.z.length()
	var at := place.orthonormalized()
	# The castings stand on the ground, the boxes round their middle.
	at.origin -= at.basis.y * ((tall + footing) * 0.5 - footing)
	at.origin += at.basis.x * rng.randf_range(-ASKEW, ASKEW) + Vector3.DOWN * SUNK * rng.randf()
	at.basis = at.basis * Basis.from_euler(Vector3(rng.randf_range(-0.004, 0.004), rng.randf_range(-0.006, 0.006), rng.randf_range(-0.014, 0.014)))
	# Turned round, a casting shows its other side.
	if (i * 7 + i / 5) % 3 == 0:
		at.basis = at.basis.rotated(at.basis.y.normalized(), PI)
	# The solid ones overlap by 15 cm, these stop just short.
	return at.scaled_local(Vector3(1.0, 1.0, (length - 0.15 - JOINT * rng.randf_range(0.7, 2.0)) / LENGTH))


## The wall on `side` of the track (+1 right, -1 left). `places` are the solid
## boxes, a metre long and scaled to length; `signs` where sponsors' signs go.
static func build(places: Array[Transform3D], side: float, thickness: float, tall: float, footing: float, signs: Array[Dictionary], paving := RaceTrack.Paving.DIRT) -> Node3D:
	var root := Node3D.new()
	root.name = "Panels"
	var material := _material(tall, paving)
	var rng := RandomNumberGenerator.new()
	rng.seed = 300 + int(side)
	var before := -1
	var along := 0.0
	for from in range(0, places.size(), PER_PIECE):
		var centre := places[from].origin
		var levels := []
		for level in LEVELS:
			levels.append([PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedVector2Array(), PackedColorArray(), PackedInt32Array(), PackedFloat32Array(), PackedFloat32Array()])
		for i in range(from, mini(from + PER_PIECE, places.size())):
			var which := rng.randi_range(0, PANELS - 1)
			if which == before:
				which = (which + 1) % PANELS
			before = which
			var at := set_down(places[i], i, tall, footing, rng)
			along += places[i].basis.z.length() - 0.15
			var number := rng.randf_range(0.02, 0.98)
			at.origin -= centre
			for level in LEVELS:
				_append(levels[level], castings()[which][level], at, places[i], along, side, number, _lettering(places[i], along, signs))
		var piece := MeshInstance3D.new()
		piece.name = "Piece%d" % (from / PER_PIECE)
		piece.mesh = _joined(levels)
		piece.position = centre
		piece.material_override = material
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(piece)
	root.add_child(_shade(places, thickness, tall, footing))
	return root


## What throws the wall's shadow: plain boxes just inside the panels. Every lamp
## would have to go through the panels' own triangles.
static func _shade(places: Array[Transform3D], thickness: float, tall: float, footing: float) -> MultiMeshInstance3D:
	const WITHIN := 0.04
	var box := BoxMesh.new()
	box.size = Vector3(thickness - WITHIN * 2.0, tall + footing - WITHIN * 2.0, 1.0)
	var shade := PhotorealFairground.many("Shade", box, places)
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return shade


static func _append(to: Array, casting: Array, at: Transform3D, place: Transform3D, along: float, side: float, number: float, lettering: Vector4) -> void:
	var first: int = to[0].size()
	to[0].append_array(at * (casting[0] as PackedVector3Array))
	to[1].append_array(Transform3D(at.basis.orthonormalized(), Vector3.ZERO) * (casting[1] as PackedVector3Array))
	to[2].append_array(casting[2])
	# Its boxes look down the lap along -Z; some castings are turned round.
	var with_lap := -signf(at.basis.z.dot(place.basis.z))
	to[3].append_array(Transform2D(Vector2(with_lap * at.basis.z.length(), 0.0), Vector2(0.0, 1.0), Vector2(along, 0.0)) * (casting[3] as PackedVector2Array))
	to[4].append_array(casting[4])
	var indices: PackedInt32Array = casting[5].duplicate()
	for i in indices.size():
		indices[i] += first
	to[5].append_array(indices)
	var turn := at.basis.orthonormalized()
	# The track is on the left of the right wall: toward -X of its boxes.
	var track_side := side * with_lap
	var panel := PackedVector4Array()
	panel.resize(casting[0].size())
	panel.fill(Vector4(turn.x.x, -turn.x.z, number * track_side, with_lap))
	to[6].append_array(panel.to_byte_array().to_float32_array())
	panel.fill(lettering)
	to[7].append_array(panel.to_byte_array().to_float32_array())


## Which signs run over a panel: see wall.gdshader.
static func _lettering(place: Transform3D, along: float, signs: Array[Dictionary]) -> Vector4:
	var found := PackedFloat32Array()
	var forward := -place.basis.z.normalized()
	for sign_ in signs:
		var off: Vector3 = sign_.at - place.origin
		if Vector2(off.x, off.z).length() < (TrackDetails.SIGN_SIZE.x + LENGTH) * 0.5 + 0.1:
			found.append_array([sign_.row + sign_.age, along + off.dot(forward)])
	found.resize(4)
	return Vector4(found[0], found[1], found[2], found[3])


static func _joined(levels: Array) -> ArrayMesh:
	var all: Array = levels[0]
	var simpler := {}
	for level in range(1, LEVELS):
		var indices: PackedInt32Array = levels[level][5]
		var first: int = all[0].size()
		for i in indices.size():
			indices[i] += first
		simpler[LEVEL_ERRORS[level]] = indices
		for k in [0, 1, 2, 3, 4, 6, 7]:
			all[k].append_array(levels[level][k])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	for pair in [[Mesh.ARRAY_VERTEX, 0], [Mesh.ARRAY_NORMAL, 1], [Mesh.ARRAY_TEX_UV, 2], [Mesh.ARRAY_TEX_UV2, 3], [Mesh.ARRAY_COLOR, 4], [Mesh.ARRAY_INDEX, 5], [Mesh.ARRAY_CUSTOM0, 6], [Mesh.ARRAY_CUSTOM1, 7]]:
		arrays[pair[0]] = all[pair[1]]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], simpler,
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	return mesh


static func _material(tall: float, paving: int) -> ShaderMaterial:
	var material := PhotorealFair.wall_material(SHADER, tall, paving)
	material.set_shader_parameter("relief", load(FOLDER + "relief.webp"))
	material.set_shader_parameter("damage", load(FOLDER + "damage.webp"))
	material.set_shader_parameter("stones", load(PhotoGround.TEXTURES + "gravel_ground_01/surface.webp"))
	material.set_shader_parameter("signs", load(PhotorealFair.FOLDER + "signs/signs.jpg"))
	material.set_shader_parameter("sign_middle", tall * 0.54)
	material.set_shader_parameter("sign_size", TrackDetails.SIGN_SIZE)
	return material
