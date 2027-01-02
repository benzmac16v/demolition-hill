# SPDX-License-Identifier: GPL-3.0-or-later
# The people of the photorealistic look: who's in the grandstand and about the
# stalls, where they sit, and with whom. They're made by
# scripts/photoreal/build-crowd.py and paint-crowd.py and drawn by
# person.gdshader, or far off by person_far.gdshader. Everybody has the same
# clothes on all year, so there's another cast for snow and a few more for rain.
class_name PhotorealCrowd
extends RefCounted

enum Season { SUMMER, WINTER, RAIN }

const FOLDER := "res://assets/photoreal/fair/people/"
const PERSON_SHADER := preload("res://shaders/photoreal/person.gdshader")
const FAR_SHADER := preload("res://shaders/photoreal/person_far.gdshader")
const CONTACT_SHADER := preload("res://shaders/photoreal/contact.gdshader")
const WEAVE := preload("res://assets/photoreal/weave.png")
## The casts, as build-crowd.py names them.
const CASTS: Array[String] = ["summer", "winter", "rain"]
## Which of them come in which season. In the rain most trust the roof.
const WHO_COMES := {Season.SUMMER: [0], Season.WINTER: [1], Season.RAIN: [0, 2]}
const COATS_IN_THE_RAIN := 0.4
## The stand is seated in stretches this long, and each swaps to simpler
## people as it gets further off than these.
const SECTION := 7.0
const RANGES := [15.0, 34.0, 62.0]
## Metres of the picture of one person; it reaches from under their feet to
## their hands in the air.
const FAR_CARD := Vector2(1.48, 2.4)
## Dots of one picture.
const FAR_CELL := Vector2i(96, 156)
const FAR_SIDES := 5
## How far through each clip (crowd_poses.py) its picture is taken.
const FAR_POSES := [0.1, 0.2, 0.2, 0.3, 0.35, 0.3, 0.2, 0.3, 0.3, 0.3, 0.0, 0.06, 0.3, 0.3, 0.3, 0.4, 0.3, 0.1, 0.06, 0.0, 0.1, 0.2]
## The seat a person is built on is this far above the step.
const SEAT := 0.46
## As in the shaders: people side by side in the motions.
const ABREAST := 6

## Faded cottons, mostly blue, grey, black and white; now and then a loud one.
const DYES := [
	[Color(0.6, 0.59, 0.56), 0.16], [Color(0.36, 0.36, 0.35), 0.11], [Color(0.16, 0.165, 0.17), 0.1], [Color(0.022, 0.022, 0.026), 0.14],
	[Color(0.03, 0.042, 0.085), 0.12], [Color(0.1, 0.15, 0.24), 0.08], [Color(0.28, 0.35, 0.42), 0.06], [Color(0.24, 0.028, 0.03), 0.07],
	[Color(0.11, 0.022, 0.03), 0.04], [Color(0.05, 0.085, 0.055), 0.05], [Color(0.15, 0.15, 0.09), 0.04], [Color(0.4, 0.33, 0.22), 0.05],
	[Color(0.34, 0.21, 0.06), 0.015], [Color(0.34, 0.1, 0.035), 0.018], [Color(0.45, 0.27, 0.28), 0.03], [Color(0.07, 0.24, 0.24), 0.02]]
## How many come together, by how often.
const PARTIES := [[1, 0.1], [2, 0.36], [3, 0.2], [4, 0.19], [5, 0.09], [6, 0.06]]

static var season := Season.SUMMER
static var _casts := {}
static var _far := {}
static var _still_person: Shader
static var _moves := {}
## Who's in the stand, to be told what happens.
static var _stand: CrowdMind


## Everyone who comes this season: [{"meshes": near to far, "material",
## "cast", "number" in it, "woman", "cloth", "hat", "lettered"}].
static func people() -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for which: int in WHO_COMES[season]:
		all.append_array(cast(which))
	return all


## One cast, built once from the assets.
static func cast(which: int) -> Array[Dictionary]:
	if _casts.has(which):
		return _casts[which]
	var crowd := told(which)
	var motions := ImageTexture.create_from_image(load(FOLDER + "moves_%s.res" % CASTS[which]))
	var made: Array[Dictionary] = []
	for i in crowd.people.size():
		var one: Dictionary = crowd.people[i]
		var file := FOLDER + "person_%d" % int(one.number)
		var material := ShaderMaterial.new()
		material.shader = PERSON_SHADER
		material.set_shader_parameter("albedo_tex", load(file + ".webp"))
		material.set_shader_parameter("detail_tex", load(file + "_detail.webp"))
		material.set_shader_parameter("shade_tex", load(file + "_shade.png"))
		material.set_shader_parameter("motions", motions)
		material.set_shader_parameter("moves", float(rows_of(crowd)))
		material.set_shader_parameter("minds", CrowdMind.texture())
		material.set_shader_parameter("weave", WEAVE)
		material.set_shader_parameter("person", float(i))
		material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		material.set_shader_parameter("neck", Vector3(one.neck[0], one.neck[1], one.neck[2]))
		var thatch: Array = one.get("thatch", [])
		if thatch.size() == 3:
			material.set_shader_parameter("thatch", Vector4(thatch[0], thatch[1], thatch[2], 1.0))
		var scene := (load(file + ".glb") as PackedScene).instantiate()
		var meshes: Array[Mesh] = []
		for level in 3:
			meshes.append((scene.find_child("lod%d" % level, true, false) as MeshInstance3D).mesh)
		scene.free()
		made.append({"meshes": meshes, "material": material, "cast": which, "number": i, "woman": one.woman, "cloth": one.cloth, "hat": one.hat, "lettered": one.lettered})
	_casts[which] = made
	return made


## What build-crowd.py says about a cast.
static func told(which: int) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "crowd_%s.json" % CASTS[which]))


## Everything they can do: {name: {"first": its row in the motions, "rows",
## "seconds", "kind": loop, take or gesture, "lit": whose light it has}}.
static func moves() -> Dictionary:
	if _moves.is_empty():
		for move: Dictionary in told(0).moves:
			_moves[move.name] = move
	return _moves


## How many rows one person's moves take.
static func rows_of(crowd: Dictionary) -> int:
	var last: Dictionary = crowd.moves.back()
	return int(last.first + last.rows)


## 0-1: how much there is to shout about, by how the race stands.
static func set_excitement(amount: float) -> void:
	if is_instance_valid(_stand):
		_stand.tension = clampf(amount, 0.0, 1.0)


## Something happened at `where`, `strength` 0-1: the stand takes it in.
static func react(strength: float, where: Vector3) -> void:
	if is_instance_valid(_stand):
		_stand.react(clampf(strength, 0.0, 1.0), where, ShaderClock.now())


## Gives everybody in `places` (as _draw wants them) a mind of their own.
static func _wake(root: Node3D, places: Dictionary) -> CrowdMind:
	var mind := CrowdMind.new(moves(), places.size())
	var now := ShaderClock.now()
	for key: Vector2i in places:
		for one: Array in places[key]:
			var who: Color = one[1]
			var at: Transform3D = one[0]
			# In the whole part of their red, which is under 1 (person.gdshader).
			who.r = minf(who.r, 0.99) + mind.add(at.origin, who.a > 1.0 or who.a < 0.07, now)
			one[1] = who
	root.add_child(mind)
	return mind


# --- Who sits where -----------------------------------------------------------

## A number for someone who stands or sits, and turns this way or that.
static func somebody(rng: RandomNumberGenerator, on_feet: bool, mirrored: bool) -> float:
	# As is_up() and is_mirrored() read it: under 0.07 stands, and the first
	# half of each fiftieth is mirrored. Kept off the edges, for rounding.
	var fiftieth := rng.randi_range(0, 2) if on_feet else rng.randi_range(4, 49)
	return (fiftieth + rng.randf_range(0.03, 0.47) + (0.0 if mirrored else 0.5)) / 50.0


static func by_odds(rng: RandomNumberGenerator, from: Array) -> int:
	var total := 0.0
	for one: Array in from:
		total += one[1]
	var at := rng.randf() * total
	for i in from.size():
		at -= from[i][1]
		if at < 0.0:
			return i
	return from.size() - 1


## Fills the stand the way people fill one: in parties with room between,
## thick toward the middle and a few rows up, thin at the ends. `seats`: a
## transform for every place on a bench, facing the track; `along`: how far
## down the stand each is, metres, row by row.
static func seat(root: Node3D, seats: Array[Transform3D], along: PackedFloat32Array) -> void:
	var sat := seating(seats, along)
	_stand = _wake(root, sat.places)
	_draw(root, "Crowd", sat.places)
	_draw_far(root, sat.places)
	if not sat.contacts.is_empty():
		root.add_child(_contact_shade(sat.contacts))


## Who sits where: "places" as _draw wants them, and the "contacts" they shade.
static func seating(seats: Array[Transform3D], along: PackedFloat32Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var rows := _rows(along)
	var longest := 0.0
	var bottom := INF
	var top := -INF
	for i in seats.size():
		longest = maxf(longest, along[i])
		bottom = minf(bottom, seats[i].origin.y)
		top = maxf(top, seats[i].origin.y)
	var taste := FastNoiseLite.new()
	taste.seed = 5
	taste.frequency = 0.11
	var places := {}
	var seated: Array[Dictionary] = []
	var contacts: Array = []
	for row in rows.size():
		var i := int(rows[row].x)
		var end := int(rows[row].y)
		while i < end:
			# 0-1: how full it is about here.
			var middle := 1.0 - absf(along[i] / maxf(longest, 1.0) * 2.0 - 1.0)
			var full := clampf(0.5 + 0.55 * smoothstep(0.0, 0.55, middle) + 0.6 * taste.get_noise_2d(along[i], seats[i].origin.y * 5.0) - (0.18 if seats[i].origin.y < bottom + 0.1 else 0.0), 0.12, 0.97)
			if rng.randf() > full:
				i += rng.randi_range(1, 3)
				continue
			var party: int = PARTIES[by_odds(rng, PARTIES)][0]
			party = mini(party, end - i)
			var up := rng.randf() < (0.14 if seats[i].origin.y > top - 0.1 else 0.02)
			for k in party:
				var at := seats[i + k]
				# They sit close, and turn a little to each other.
				var inward := (party - 1) * 0.5 - k
				at.origin -= at.basis.x * signf(_sideways(seats, i)) * inward * 0.045
				at = at.rotated_local(Vector3.UP, clampf(inward, -1.0, 1.0) * 0.1 * signf(_sideways(seats, i)) * -1.0)
				var toward_left := inward * signf(_sideways(seats, i)) < 0.0
				_sit(rng, at, along[i + k], up and rng.randf() < 0.8, not toward_left, seated, places, contacts)
			i += party + (0 if rng.randf() < full * 0.55 else rng.randi_range(1, 2))
	return {"places": places, "contacts": contacts}


## Where each row of seats begins and ends; steps end one too.
static func _rows(along: PackedFloat32Array) -> Array[Vector2i]:
	var rows: Array[Vector2i] = []
	var from := 0
	for i in range(1, along.size() + 1):
		if i == along.size() or along[i] < along[i - 1] or along[i] > along[i - 1] + 1.3:
			rows.append(Vector2i(from, i))
			from = i
	return rows


## Which side of someone the next seat is on: over 0 is their right.
static func _sideways(seats: Array[Transform3D], i: int) -> float:
	var other := i + 1 if i + 1 < seats.size() and seats[i + 1].origin.distance_to(seats[i].origin) < 2.0 else i - 1
	var way := (seats[maxi(other, 0)].origin - seats[i].origin).dot(seats[i].basis.x)
	return way if other > i else -way


static func _sit(rng: RandomNumberGenerator, at: Transform3D, along: float, on_feet: bool, mirrored: bool, seated: Array[Dictionary], places: Dictionary, contacts: Array) -> void:
	var near := seated.filter(func(one: Dictionary) -> bool: return at.origin.distance_to(one.at) < 3.4)
	var person := someone_else(rng, near)
	var dye := by_odds(rng, DYES)
	for tries in 5:
		if not near.any(func(one: Dictionary) -> bool: return one.dye == dye and at.origin.distance_to(one.at) < 1.6):
			break
		dye = by_odds(rng, DYES)
	seated.append({"at": at.origin, "person": person, "dye": dye})
	if seated.size() > 260:  # two rows are all that's near
		seated.pop_front()
	var size := rng.randf_range(0.93, 1.05)
	var girth := size * rng.randf_range(0.95, 1.08)
	var place := at
	# Sized from the feet, which stay on the step.
	place.origin += Vector3.UP * SEAT * (size - 1.0)
	place.basis = place.basis.scaled_local(Vector3(girth, size, girth))
	var who := Color((DYES[dye][0] as Color) * rng.randf_range(0.8, 1.15), somebody(rng, on_feet, mirrored or people()[person].lettered))
	places.get_or_add(Vector2i(int(along / SECTION), person), []).append([place, who])
	contacts.append([at, who])


## Someone who isn't among those `near`, and isn't their double, if it can.
static func someone_else(rng: RandomNumberGenerator, near: Array) -> int:
	var here := people()
	var best := 0
	var least := INF
	for tries in 14:
		var person := rng.randi_range(0, here.size() - 1)
		if here[person].cast == Season.RAIN and rng.randf() > COATS_IN_THE_RAIN * 2.0:
			continue
		if season == Season.RAIN and here[person].cast != Season.RAIN and rng.randf() < COATS_IN_THE_RAIN * 0.75:
			continue
		var clashes := 0.0
		for one: Dictionary in near:
			if one.person == person:
				clashes += 3.0
			elif here[one.person].cloth == here[person].cloth and here[person].cloth != "plain" and here[person].cast != Season.WINTER:
				clashes += 1.0
			elif here[one.person].hat == here[person].hat and here[person].hat == "cowboy":
				clashes += 1.0
		if clashes < least:
			least = clashes
			best = person
		if least == 0.0:
			break
	return best


## The dark under people who sit and round their feet, which no lamp's or
## screen's shadows are fine enough for.
static func _contact_shade(contacts: Array) -> MultiMeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for patch: Array in [[Vector3(0.0, 0.006, 0.02), Vector2(0.34, 0.24)], [Vector3(0.0, 0.008 - SEAT, -0.42), Vector2(0.32, 0.26)]]:
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			st.set_uv(corner)
			st.set_normal(Vector3.UP)
			st.add_vertex(patch[0] + Vector3(corner.x * patch[1].x, 0.0, corner.y * patch[1].y))
	var node := _many(st.commit(), contacts)
	node.name = "Contact_0_0"
	var material := ShaderMaterial.new()
	material.shader = CONTACT_SHADER
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


# --- Drawing them -------------------------------------------------------------

## `places`: who sits or stands where, [transform, custom data], by
## Vector2i(stretch, person).
static func _draw(root: Node3D, prefix: String, places: Dictionary) -> void:
	var here := people()
	for key: Vector2i in places:
		for level in 3:
			var node := _many(here[key.y].meshes[level], places[key])
			node.name = "%s%d_%d_%d" % [prefix, key.x, key.y, level]
			node.material_override = here[key.y].material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_begin = RANGES[level - 1] if level > 0 else 0.0
			# The stand has pictures past the last; people about the stalls don't.
			node.visibility_range_end = RANGES[level] if level < 2 or prefix == "Crowd" else 0.0
			root.add_child(node)


## Past the last range the stand is flat pictures of the same people, a draw
## for each stretch and cast (scripts/photoreal/bake-crowd-views.gd).
static func _draw_far(root: Node3D, places: Dictionary) -> void:
	var stretches := _far_places(places)
	var card := QuadMesh.new()
	card.size = FAR_CARD
	for stretch: Vector2i in stretches:
		var node := _many(card, stretches[stretch])
		node.name = "Far%d_%d_3" % [stretch.x, stretch.y]
		node.material_override = far_material(stretch.y)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_begin = RANGES[2]
		root.add_child(node)


## The same people by Vector2i(stretch, cast), told which picture is theirs.
static func _far_places(places: Dictionary) -> Dictionary:
	var here := people()
	var stretches := {}
	for key: Vector2i in places:
		for one: Array in places[key]:
			# Whole numbers: which person. The rest: who they are.
			var who: Color = one[1]
			who.a += here[key.y].number
			stretches.get_or_add(Vector2i(key.x, here[key.y].cast), []).append([one[0], who])
	return stretches


static func far_material(which: int) -> ShaderMaterial:
	if not _far.has(which):
		var material := ShaderMaterial.new()
		material.shader = FAR_SHADER
		var file := FOLDER + "far_%s" % CASTS[which]
		material.set_shader_parameter("views", load(file + ".webp"))
		material.set_shader_parameter("leans", load(file + "_detail.webp"))
		material.set_shader_parameter("minds", CrowdMind.texture())
		material.set_shader_parameter("cells", Vector2(far_cells(cast(which).size())))
		_far[which] = material
	return _far[which]


## How the pictures of so many people are laid out, across and down.
static func far_cells(count: int) -> Vector2i:
	var all := count * FAR_POSES.size() * FAR_SIDES
	var across := ceili(sqrt(all * FAR_CELL.y / float(FAR_CELL.x)))
	return Vector2i(across, ceili(all / float(across)))


## People on their feet about the fairground; `spots` on the ground, -Z the
## way they face.
static func stand_about(root: Node3D, spots: Array[Transform3D]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var places := {}
	for i in spots.size():
		var person := someone_else(rng, [])
		var size := rng.randf_range(0.94, 1.04)
		var at := spots[i].translated(Vector3.UP * SEAT * size).scaled_local(Vector3.ONE * size)
		var mirrored: bool = rng.randf() < 0.5 or people()[person].lettered
		var who := somebody(rng, rng.randf() < 0.07, mirrored)
		places.get_or_add(Vector2i(int(spots[i].origin.x / 20.0) * 100 + int(spots[i].origin.z / 20.0), person), []).append(
			[at, Color(DYES[by_odds(rng, DYES)][0], 1.0 + who)])
	# The shadows are of people without a mind, who just stand.
	for key: Vector2i in places:
		root.add_child(_still_shadows(key.y, places[key]))
	_wake(root, places)
	_draw(root, "Folk", places)


## What people on their feet throw on the ground. They stand still in it: a
## shader that moves would have the lamps redraw their shadows every frame.
static func _still_shadows(person: int, here: Array) -> MultiMeshInstance3D:
	var moving := people()[person].material as ShaderMaterial
	if _still_person == null:
		_still_person = Shader.new()
		_still_person.code = moving.shader.code.replace("TIME", "0.0")
	var still := moving.duplicate() as ShaderMaterial
	still.shader = _still_person
	for uniform in moving.shader.get_shader_uniform_list():
		still.set_shader_parameter(uniform.name, moving.get_shader_parameter(uniform.name))
	still.set_shader_parameter("slimmer", 0.045)
	var node := _many(people()[person].meshes[1], here)
	node.name = "FolkShadow"
	node.material_override = still
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	node.visibility_range_end = 60.0
	return node


static func _many(mesh: Mesh, here: Array) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = here.size()
	var box := AABB(here[0][0].origin, Vector3.ZERO)
	for i in here.size():
		multimesh.set_instance_transform(i, here[i][0])
		multimesh.set_instance_custom_data(i, here[i][1])
		box = box.expand(here[i][0].origin)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	# The bones move them out of the box the engine works out.
	node.custom_aabb = box.grow(1.6)
	return node
