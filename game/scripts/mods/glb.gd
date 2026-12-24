# SPDX-License-Identifier: GPL-3.0-or-later
# Reads .glb models from mods. The engine's own reader does the real work, but
# only gets to see what a car or an accessory needs (shapes, materials and
# pictures) after everything it points at has been checked: a broken or
# spiteful file must end in a message, not a crash. Nothing outside the file is
# ever read.
class_name Glb
extends RefCounted

const MAX_BYTES := 64 << 20
const MAX_JSON := 8 << 20
const MAX_TRIANGLES := 500000
const MAX_IMAGE := 4096
const MAX_IMAGES := 16
const MAX_NODES := 4096
const MAX_DEPTH := 32

const MAGIC := 0x46546C67
const JSON_CHUNK := 0x4E4F534A
const BIN_CHUNK := 0x004E4942
const NUMBERS_IN := {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
const BYTES_IN := {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}
## What each attribute has to be.
const ATTRIBUTES := {"POSITION": ["VEC3"], "NORMAL": ["VEC3"], "TANGENT": ["VEC4"], "TEXCOORD_0": ["VEC2"], "COLOR_0": ["VEC3", "VEC4"]}
const TEXTURE_SLOTS := ["normalTexture", "occlusionTexture", "emissiveTexture"]


## {json, bin, names, bounds, triangles, materials, body_points, widest_image},
## or {} with the reasons in `problems`. `json` holds only what we use.
static func read(bytes: PackedByteArray, problems: PackedStringArray) -> Dictionary:
	if bytes.size() > MAX_BYTES:
		problems.append("the file is larger than %d MB" % (MAX_BYTES >> 20))
		return {}
	if bytes.size() < 20 or bytes.decode_u32(0) != MAGIC or bytes.decode_u32(4) != 2:
		problems.append("it isn't a .glb (glTF 2.0) file")
		return {}
	var length := bytes.decode_u32(12)
	if bytes.decode_u32(16) != JSON_CHUNK or length > MAX_JSON or 20 + length > bytes.size():
		problems.append("the file is damaged")
		return {}
	var json := JSON.new()
	if json.parse(bytes.slice(20, 20 + length).get_string_from_utf8()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		problems.append("the file is damaged")
		return {}
	var bin := PackedByteArray()
	var at := 20 + length
	if at + 8 <= bytes.size() and bytes.decode_u32(at + 4) == BIN_CHUNK:
		var size := bytes.decode_u32(at)
		if at + 8 + size > bytes.size():
			problems.append("the file is cut short")
			return {}
		bin = bytes.slice(at + 8, at + 8 + size)
	return _sift(json.data, bin, problems)


## The scene in a model that read() was happy with. The caller frees it.
static func scene(model: Dictionary) -> Node:
	var text := JSON.stringify(model.json).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(0x20)
	var bin: PackedByteArray = model.bin.duplicate()
	while bin.size() % 4 != 0:
		bin.append(0)
	var out := StreamPeerBuffer.new()
	for number in [MAGIC, 2, 28 + text.size() + bin.size(), text.size(), JSON_CHUNK]:
		out.put_u32(number)
	out.put_data(text)
	out.put_u32(bin.size())
	out.put_u32(BIN_CHUNK)
	out.put_data(bin)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_buffer(out.data_array, "", state) != OK:
		return null
	return document.generate_scene(state)


# --- Checking -------------------------------------------------------------------

static func _sift(raw: Dictionary, bin: PackedByteArray, problems: PackedStringArray) -> Dictionary:
	var needs = raw.get("extensionsRequired", [])
	if typeof(needs) == TYPE_ARRAY and not needs.is_empty():
		problems.append("it needs %s: export it again without compression or extensions" % ", ".join(needs.slice(0, 4).map(func(n): return str(n).left(40))))
		return {}
	var buffers := _list(raw, "buffers")
	var images := _list(raw, "images")
	for thing in buffers + images:
		if typeof(thing) != TYPE_DICTIONARY or thing.has("uri"):
			problems.append("it keeps something in another file: export it as one .glb")
			return {}
	if buffers.size() > 1 or (buffers.size() == 1 and _whole(buffers[0].get("byteLength")) > bin.size()):
		problems.append("the file is cut short")
		return {}
	var damaged := func(what: String) -> Dictionary:
		problems.append("the file is damaged (%s)" % what)
		return {}

	var views := []
	for view in _list(raw, "bufferViews"):
		if typeof(view) != TYPE_DICTIONARY:
			return damaged.call("bufferViews")
		var from := _whole(view.get("byteOffset", 0))
		var size := _whole(view.get("byteLength"))
		var stride := _whole(view.get("byteStride", 0))
		if from < 0 or size < 1 or from + size > bin.size() or stride < 0 or stride > 252:
			return damaged.call("bufferViews")
		var kept := {"buffer": 0, "byteOffset": from, "byteLength": size}
		if stride > 0:
			kept.byteStride = stride
		views.append(kept)

	var accessors := []
	for accessor in _list(raw, "accessors"):
		if typeof(accessor) != TYPE_DICTIONARY:
			return damaged.call("accessors")
		# Animations and the like may be of other kinds: nothing here uses those.
		var kept := {}
		var view := _whole(accessor.get("bufferView"))
		var kind = accessor.get("type")
		var component := _whole(accessor.get("componentType"))
		var count := _whole(accessor.get("count"))
		var from := _whole(accessor.get("byteOffset", 0))
		if typeof(kind) == TYPE_STRING and NUMBERS_IN.has(kind) and BYTES_IN.has(component) and not accessor.has("sparse") \
				and view >= 0 and view < views.size() and count > 0 and from >= 0:
			var each: int = NUMBERS_IN[kind] * BYTES_IN[component]
			var stride: int = views[view].get("byteStride", each)
			if stride < each or from % BYTES_IN[component] != 0 or from + (count - 1) * stride + each > views[view].byteLength:
				return damaged.call("accessors")
			kept = {"bufferView": view, "byteOffset": from, "componentType": component, "count": count, "type": kind}
			if accessor.get("normalized") == true:
				kept.normalized = true
			for key in ["min", "max"]:
				if _numbers(accessor.get(key), NUMBERS_IN[kind]):
					kept[key] = accessor[key]
		accessors.append(kept)

	var widest := 0
	var kept_images := []
	if images.size() > MAX_IMAGES:
		problems.append("it has %d pictures; the most is %d" % [images.size(), MAX_IMAGES])
		return {}
	for image in images:
		var view := _whole(image.get("bufferView"))
		if view < 0 or view >= views.size():
			return damaged.call("images")
		var size := image_size(bin.slice(views[view].byteOffset, views[view].byteOffset + views[view].byteLength))
		if size.x < 1 or size.y < 1:
			problems.append("its pictures must be PNG or JPEG")
			return {}
		widest = maxi(widest, maxi(size.x, size.y))
		if widest > MAX_IMAGE:
			problems.append("it has a picture %d pixels wide or tall; the most is %d" % [widest, MAX_IMAGE])
			return {}
		kept_images.append({"bufferView": view, "mimeType": image.get("mimeType", "image/png")})
		if not kept_images[-1].mimeType in ["image/png", "image/jpeg"]:
			return damaged.call("images")
	var samplers := []
	for sampler in _list(raw, "samplers"):
		samplers.append(_only(sampler, ["magFilter", "minFilter", "wrapS", "wrapT"], func(v): return _whole(v) >= 0))
	var textures := []
	for texture in _list(raw, "textures"):
		if typeof(texture) != TYPE_DICTIONARY or _whole(texture.get("source")) < 0 or _whole(texture.source) >= kept_images.size():
			return damaged.call("textures")
		var kept := {"source": _whole(texture.source)}
		if _whole(texture.get("sampler")) >= 0 and _whole(texture.sampler) < samplers.size():
			kept.sampler = _whole(texture.sampler)
		textures.append(kept)
	var materials := []
	for material in _list(raw, "materials"):
		materials.append(_material(material, textures.size()))

	# Shapes, counted as often as they're used.
	var plain := -1  # what has no material is painted like the car
	var meshes := []
	var about := []  # of each mesh: {triangles, points, bounds}
	for mesh in _list(raw, "meshes"):
		if typeof(mesh) != TYPE_DICTIONARY:
			return damaged.call("meshes")
		var primitives := []
		var sum := {"triangles": 0, "points": 0, "bounds": AABB()}
		for primitive in _list(mesh, "primitives"):
			if typeof(primitive) != TYPE_DICTIONARY or typeof(primitive.get("attributes")) != TYPE_DICTIONARY:
				return damaged.call("meshes")
			if _whole(primitive.get("mode", 4)) != 4:
				continue  # loose edges and points
			var attributes := {}
			var points := -1
			for name: String in ATTRIBUTES:
				var number := _whole(primitive.attributes.get(name))
				if number < 0:
					continue
				if number >= accessors.size() or accessors[number].is_empty() or not accessors[number].type in ATTRIBUTES[name]:
					return damaged.call(name)
				if name in ["POSITION", "NORMAL", "TANGENT"] and accessors[number].componentType != 5126:
					return damaged.call(name)
				points = accessors[number].count if points < 0 else points
				if accessors[number].count != points:
					return damaged.call(name)
				attributes[name] = number
			if not attributes.has("POSITION"):
				return damaged.call("POSITION")
			var corners := points
			var kept := {"attributes": attributes, "mode": 4}
			if primitive.has("indices"):
				var number := _whole(primitive.indices)
				if number < 0 or number >= accessors.size() or accessors[number].is_empty() or accessors[number].type != "SCALAR":
					return damaged.call("indices")
				corners = accessors[number].count
				if corners > MAX_TRIANGLES * 3:
					problems.append("it has more than %d triangles" % MAX_TRIANGLES)
					return {}
				if _highest(bin, accessors[number], views) >= points:
					return damaged.call("indices")
				kept.indices = number
			if corners % 3 != 0:
				return damaged.call("indices")
			if _whole(primitive.get("material")) >= 0 and _whole(primitive.material) < materials.size():
				kept.material = _whole(primitive.material)
			else:
				if plain < 0:
					plain = materials.size()
					materials.append({"name": "Paint"})
				kept.material = plain
			primitives.append(kept)
			var place: Dictionary = accessors[attributes.POSITION]
			if place.has("min") and place.has("max"):
				var low := Vector3(place.min[0], place.min[1], place.min[2])
				var box := AABB(low, Vector3(place.max[0], place.max[1], place.max[2]) - low)
				sum.bounds = box if sum.points == 0 else sum.bounds.merge(box)
			sum.triangles += corners / 3
			sum.points += points
		meshes.append({"name": str(mesh.get("name", "")).left(80), "primitives": primitives})
		about.append(sum)

	var nodes := []
	var parents := {}
	var raw_nodes := _list(raw, "nodes")
	if raw_nodes.size() > MAX_NODES:
		problems.append("it has more than %d objects" % MAX_NODES)
		return {}
	for i in raw_nodes.size():
		var node = raw_nodes[i]
		if typeof(node) != TYPE_DICTIONARY:
			return damaged.call("nodes")
		var kept := {"name": str(node.get("name", "Object%d" % i)).left(80)}
		if _numbers(node.get("matrix"), 16):
			kept.matrix = node.matrix
		else:
			for part in [["translation", 3], ["rotation", 4], ["scale", 3]]:
				if _numbers(node.get(part[0]), part[1]):
					kept[part[0]] = node[part[0]]
		var mesh := _whole(node.get("mesh"))
		if mesh >= 0 and mesh < meshes.size() and not meshes[mesh].primitives.is_empty():
			kept.mesh = mesh
		var children := []
		for child in _list(node, "children"):
			var number := _whole(child)
			if number < 0 or number >= raw_nodes.size() or parents.has(number):
				return damaged.call("nodes")
			parents[number] = i
			children.append(number)
		if not children.is_empty():
			kept.children = children
		nodes.append(kept)

	# From the top down: whatever hangs in a ring is never reached.
	var tops := range(nodes.size()).filter(func(i): return not parents.has(i))
	var found := {"names": {}, "bounds": AABB(), "triangles": 0, "body_points": 0}
	var stack := tops.map(func(i): return [i, Transform3D.IDENTITY, 0])
	var first := true
	while not stack.is_empty():
		var next: Array = stack.pop_back()
		if next[2] > MAX_DEPTH:
			return damaged.call("nodes")
		var node: Dictionary = nodes[next[0]]
		var place: Transform3D = next[1] * _place(node)
		found.names[node.name] = node.has("mesh")
		if node.has("mesh"):
			var sum: Dictionary = about[node.mesh]
			found.triangles += sum.triangles
			if CarModels.role(node.name) == "body":
				found.body_points += sum.points
			var box: AABB = place * sum.bounds
			if not box.is_finite():
				return damaged.call("nodes")
			found.bounds = box if first else found.bounds.merge(box)
			first = false
		for child in node.get("children", []):
			stack.append([child, place, next[2] + 1])
	if first:
		problems.append("there's nothing to see in it")
		return {}
	if found.triangles > MAX_TRIANGLES:
		problems.append("it has %d triangles; the most is %d" % [found.triangles, MAX_TRIANGLES])
		return {}
	found.merge({"bin": bin, "materials": materials.size(), "widest_image": widest,
		"json": {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": tops}], "nodes": nodes, "meshes": meshes,
			"accessors": accessors.map(func(a): return a if not a.is_empty() else {"componentType": 5126, "count": 1, "type": "SCALAR"}),
			"bufferViews": views, "buffers": [{"byteLength": bin.size()}], "materials": materials, "textures": textures, "images": kept_images, "samplers": samplers}})
	for key in ["materials", "textures", "images", "samplers"]:
		if found.json[key].is_empty():
			found.json.erase(key)
	return found


static func _material(raw, textures: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var kept := {"name": str(raw.get("name", "")).left(80), "doubleSided": raw.get("doubleSided") == true}
	var surface = raw.get("pbrMetallicRoughness")
	if typeof(surface) == TYPE_DICTIONARY:
		var to := _only(surface, ["metallicFactor", "roughnessFactor"], func(v): return _numbers([v], 1))
		if _numbers(surface.get("baseColorFactor"), 4):
			to.baseColorFactor = surface.baseColorFactor
		_slots(surface, to, ["baseColorTexture", "metallicRoughnessTexture"], textures)
		kept.pbrMetallicRoughness = to
	_slots(raw, kept, TEXTURE_SLOTS, textures)
	if _numbers(raw.get("emissiveFactor"), 3):
		kept.emissiveFactor = raw.emissiveFactor
	if raw.get("alphaMode") in ["MASK", "BLEND"]:
		kept.alphaMode = raw.alphaMode
		if _numbers([raw.get("alphaCutoff")], 1):
			kept.alphaCutoff = raw.alphaCutoff
	return kept


static func _slots(from: Dictionary, to: Dictionary, names: Array, textures: int) -> void:
	for name in names:
		var slot = from.get(name)
		if typeof(slot) == TYPE_DICTIONARY and _whole(slot.get("index")) >= 0 and _whole(slot.index) < textures:
			to[name] = {"index": _whole(slot.index)}
			for key in ["scale", "strength"]:
				if _numbers([slot.get(key)], 1):
					to[name][key] = slot[key]


static func _only(from, keys: Array, fine: Callable) -> Dictionary:
	var kept := {}
	if typeof(from) == TYPE_DICTIONARY:
		for key in keys:
			if from.has(key) and fine.call(from[key]):
				kept[key] = from[key]
	return kept


static func _place(node: Dictionary) -> Transform3D:
	if node.has("matrix"):
		var m: Array = node.matrix
		return Transform3D(Vector3(m[0], m[1], m[2]), Vector3(m[4], m[5], m[6]), Vector3(m[8], m[9], m[10]), Vector3(m[12], m[13], m[14]))
	var t: Array = node.get("translation", [0, 0, 0])
	var r: Array = node.get("rotation", [0, 0, 0, 1])
	var s: Array = node.get("scale", [1, 1, 1])
	var turn := Quaternion(r[0], r[1], r[2], r[3])
	turn = turn.normalized() if turn.length_squared() > 1e-6 else Quaternion.IDENTITY
	return Transform3D(Basis(turn) * Basis.from_scale(Vector3(s[0], s[1], s[2])), Vector3(t[0], t[1], t[2]))


## The highest vertex number a list of corners asks for.
static func _highest(bin: PackedByteArray, accessor: Dictionary, views: Array) -> int:
	var each: int = BYTES_IN[accessor.componentType]
	var from: int = views[accessor.bufferView].byteOffset + accessor.byteOffset
	var stride: int = views[accessor.bufferView].get("byteStride", each)
	var highest := 0
	for i in int(accessor.count):
		var at := from + i * stride
		highest = maxi(highest, bin.decode_u16(at) if each == 2 else (bin.decode_u32(at) if each == 4 else bin.decode_u8(at)))
	return highest


## Of a PNG or JPEG, from its header; zero for anything else.
static func image_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() > 24 and bytes.slice(0, 8) == PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]):
		return Vector2i(_big(bytes, 16, 4), _big(bytes, 20, 4))
	if bytes.size() > 4 and bytes[0] == 0xFF and bytes[1] == 0xD8:
		var at := 2
		while at + 9 < bytes.size() and bytes[at] == 0xFF:
			var kind := bytes[at + 1]
			if kind == 0xFF:
				at += 1
				continue
			if kind >= 0xC0 and kind <= 0xCF and not kind in [0xC4, 0xC8, 0xCC]:
				return Vector2i(_big(bytes, at + 7, 2), _big(bytes, at + 5, 2))
			at += 2 + maxi(_big(bytes, at + 2, 2), 2)
	return Vector2i.ZERO


static func _big(bytes: PackedByteArray, at: int, count: int) -> int:
	var value := 0
	for i in count:
		value = value << 8 | bytes[at + i]
	return value


static func _list(from: Dictionary, key: String) -> Array:
	return from[key] if typeof(from.get(key)) == TYPE_ARRAY else []


## A whole number that isn't negative, or -1.
static func _whole(value) -> int:
	return int(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= 0 and value < 4e9 and value == floorf(value) else -1


static func _numbers(value, count: int) -> bool:
	return typeof(value) == TYPE_ARRAY and value.size() == count and value.all(func(v): return typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(v) and absf(v) < 1e6)
