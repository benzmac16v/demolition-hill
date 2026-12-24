# SPDX-License-Identifier: GPL-3.0-or-later
# Bolts a car's accessories on (AccessoryCatalog) and takes their effect away
# again when they're knocked off. One on the hood, the trunk or a bumper is
# part of that piece: it flaps, hangs and flies with it. The rest are loose
# pieces of their own (LooseParts).
class_name Accessories
extends Node

## The room on a mount our own were drawn for, metres: across, and along.
const ROOM := {"roof": Vector2(1.45, 1.5), "hood": Vector2(1.6, 1.3), "trunk": Vector2(1.6, 0.8), "front": Vector2(1.9, 0.0), "rear": Vector2(1.9, 0.0), "sides": Vector2(0.0, 2.1)}
const RIDES_ON := {"hood": "HoodPanel", "trunk": "TrunkPanel", "front": "FrontBumper", "rear": "RearBumper"}
## A trunk shorter than this is a tailgate: what goes on it goes on the back
## of the roof instead.
const SHORT_DECK := 0.35

var _car: DHVehicle
## {pieces, share, effect, at, on}: what it does while its piece is there.
var _doing: Array[Dictionary] = []


## Call after the body is built and before LooseParts and DamageVisuals.
static func install(car: Car) -> void:
	if car.accessories.is_empty() or car.body_style < 0:
		return
	var fitted := Accessories.new()
	fitted.name = "Accessories"
	fitted._car = car
	car.add_child(fitted)
	var p := CarBodyBuilder.profile(car.body_style)
	for number: int in car.accessories:
		var made := AccessoryCatalog.recipe(number)
		if not made.is_empty():
			fitted._bolt_on(made, p, "Accessory%d" % number, ModModels.accessory(number))


func _bolt_on(made: Dictionary, p: Dictionary, title: String, model: Dictionary) -> void:
	var mount: String = made.mount
	var details := _car.get_node(^"Details") as Node3D
	var places := places_for(p, mount, _car.get_node_or_null(^"Cabin") as MeshInstance3D, _car.wheelbase - 2.0 * _car.wheel_radius, made.stretch)
	var own_mounts: Dictionary = details.get_meta("mounts", {})
	for i in places.size():
		var place: Transform3D = places[i].xform
		if own_mounts.has(mount):
			# A modelled car says where things go.
			var there: Transform3D = own_mounts[mount]
			place = Transform3D(there.basis.orthonormalized() * Basis.from_scale(place.basis.get_scale().abs()), there.origin)
			if i == 1:
				place = Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), Vector3.ZERO) * place
		var parts := CarParts.new()
		for part: Dictionary in made.parts if model.is_empty() else []:
			_add_part(parts, place, part)
			if part.mirror:
				_add_part(parts, place * Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), Vector3.ZERO), part)
		var piece: Node3D = details.get_node_or_null(RIDES_ON.get(mount, "none")) if not places[i].high else null
		var own := piece == null
		if own:
			piece = Node3D.new()
			piece.name = title + ("" if i == 0 else "Left")
			details.add_child(piece)
		var made_here := Node3D.new()
		parts.commit(made_here)
		for piece_parts: Array in model.get("parts", {}).values():
			for mesh in CarBodyBuilder._model_parts(piece_parts):
				mesh.mesh = CarModels.moved(mesh.mesh, place)
				made_here.add_child(mesh)
		var bounds := AABB(place.origin, Vector3.ZERO)
		var biggest: MeshInstance3D
		for mesh: MeshInstance3D in made_here.get_children():
			made_here.remove_child(mesh)
			# The panel may have a "Chrome" of its own.
			mesh.name = "Extra" + mesh.name
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if biggest == null or mesh.mesh.get_aabb().size.length() > biggest.mesh.get_aabb().size.length():
				biggest = mesh
			bounds = bounds.merge(mesh.mesh.get_aabb())
			piece.add_child(mesh)
		made_here.free()
		if biggest != null:
			# A grid of sixteen wearing everything is a lot of shadows.
			biggest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if own:
			_hang(piece, mount, made, bounds, i)
		var entry := {"piece": piece, "share": 1.0 / places.size(), "effect": made.effect, "at": bounds.get_center(), "on": false}
		_doing.append(entry)
		_switch(entry, true)
	_car.body_strength = clampf(_car.body_strength * made.effect.get("body", 1.0), 0.1, 10.0)


## How a piece of its own lets go: off the roof it's blown over backward, and
## on a side it drops at the back and drags.
func _hang(piece: Node3D, mount: String, made: Dictionary, bounds: AABB, index: int) -> void:
	var middle := bounds.get_center()
	var hinge := Vector3(middle.x, bounds.position.y, bounds.end.z)
	var reach := Vector3(0.0, 0.0, -maxf(bounds.size.z, 0.4))
	if mount == "sides":
		hinge = Vector3(middle.x, middle.y, bounds.position.z)
		reach = Vector3(0.0, 0.0, maxf(bounds.size.z, 0.4))
	var sides := [Car.Zone.RIGHT, Car.Zone.LEFT]
	var zone: int = {"front": Car.Zone.FRONT, "hood": Car.Zone.FRONT, "rear": Car.Zone.REAR, "trunk": Car.Zone.REAR, "sides": sides[index]}.get(mount, sides[hash(_car.name) % 2])
	for pair in [["zone", zone], ["hinge", hinge], ["reach", reach], ["axis", Vector3.RIGHT], ["dangle_at", made.loosens], ["drop_at", made.drops],
			["max_angle", 1.3], ["lift", mount != "sides"], ["air", 0.3]]:
		piece.set_meta("loose_" + pair[0], pair[1])


## LooseParts calls this when a piece breaks off, or is back on.
func piece_there(piece: Node, there: bool) -> void:
	for entry in _doing:
		if entry.piece == piece and entry.on != there:
			_switch(entry, there)


func _switch(entry: Dictionary, on: bool) -> void:
	entry.on = on
	var effect: Dictionary = entry.effect
	var sign := 1.0 if on else -1.0
	for pair in [["power", "engine_torque_scale"], ["grip", "grip_scale"]]:
		if effect.has(pair[0]):
			# None at all can't be divided out again.
			_car.set(pair[1], _car.get(pair[1]) * pow(maxf(effect[pair[0]], 0.001), entry.share * sign))
	_car.drag_area += effect.get("drag", 0.0) * entry.share * sign
	var weight: float = effect.get("weight", 0.0) * entry.share * sign
	if weight != 0.0:
		var before := _car.mass
		var from: Vector3 = entry.at - _car.center_of_mass
		_car.mass = before + weight
		# Turning it takes more the further out the weight sits.
		var shared := weight * before / (before + weight) if on else weight * (before + weight) / before
		if not on:
			from *= before / (before + weight)
		_car.inertia += Vector3(from.y * from.y + from.z * from.z, from.x * from.x + from.z * from.z, from.x * from.x + from.y * from.y) * shared
		_car.center_of_mass += (entry.at - _car.center_of_mass) * weight / _car.mass


## Where `mount` is on a car of this shape: {xform, high}, one or (sides) two.
## An accessory is drawn in metres round that point, x to the right, y up and
## z to the back, and shrinks on a car without the room for it.
static func places_for(p: Dictionary, mount: String, cabin: MeshInstance3D, between_wheels: float, stretch: bool) -> Array[Dictionary]:
	var c: Dictionary = p.cabin
	var half: float = p.length * 0.5
	var at := Vector3.ZERO
	var tilt := 0.0
	var room := Vector2(2.0 * p.half_width, 9.0)
	var roof_y: float = CarBodyBuilder.cabin_position(p).y + c.height * 0.5
	if cabin != null and cabin.visible and cabin.mesh != null:
		roof_y = (cabin.transform * cabin.mesh.get_aabb()).end.y
	var roof_from: float = c.z - c.length * 0.5 + c.front_rake
	var roof_to: float = c.z + c.length * 0.5 - c.rear_rake
	var roof_width := 2.0 * CarShape.cabin_side(c, 1.0)
	var high := false
	match mount:
		"roof":
			at = Vector3(0.0, roof_y, (roof_from + roof_to) * 0.5)
			room = Vector2(roof_width, roof_to - roof_from)
		"hood", "trunk":
			var from: float = -half + 0.12 if mount == "hood" else c.z + c.length * 0.5 + 0.08
			var to: float = c.z - c.length * 0.5 - 0.03 if mount == "hood" else half - 0.05
			if mount == "trunk" and to - from < SHORT_DECK:
				high = true
				at = Vector3(0.0, roof_y, roof_to - 0.2)
				room.x = roof_width
			else:
				var z: float = (from + to) * 0.5
				at = Vector3(0.0, CarShape._curve(p.top, z) + 0.035, z)
				tilt = atan2(CarShape._curve(p.top, z - 0.2) - CarShape._curve(p.top, z + 0.2), 0.4)
				room = Vector2(2.0 * (p.half_width - CarShape.LID_INSET), maxf(to - from, 0.1))
		"front", "rear":
			var end := -1.0 if mount == "front" else 1.0
			at = Vector3(0.0, p.bumper.y, end * (half + 0.1))
		"sides":
			var z := 0.0
			var y: float = CarShape._curve(p.bottom, z)
			at = Vector3(CarShape.side_x(p, z, y + 0.3), y, z)
			room.y = between_wheels
	var ours: Vector2 = ROOM[mount]
	var size := 1.0
	if ours.x > 0.0:
		size = minf(size, room.x / ours.x)
	if ours.y > 0.0:
		size = minf(size, room.y / ours.y)
	size = maxf(size, 0.35)
	var scale := Vector3(size, size, size)
	if stretch:
		if mount == "sides":
			scale = Vector3(1.0, 1.0, room.y / ours.y)
		else:
			scale.x = room.x / ours.x
	var place := Transform3D(Basis(Vector3.RIGHT, tilt) * Basis.from_scale(scale), at)
	var places: Array[Dictionary] = [{"xform": place, "high": high}]
	if mount == "sides":
		places.append({"xform": Transform3D(Basis.from_scale(Vector3(-1.0, 1.0, 1.0)), Vector3.ZERO) * place, "high": false})
	return places


func _add_part(parts: CarParts, place: Transform3D, part: Dictionary) -> void:
	var st: SurfaceTool = {"chrome": parts.chrome, "paint": parts.paint, "lamp": parts.lamps}.get(part.look, parts.dark)
	var here := place * Transform3D(Basis.from_euler(part.turn), part.at)
	match part.is:
		"box":
			var box := BoxMesh.new()
			box.size = part.size
			parts.add_mesh(st, box, here, part.color)
		"ball":
			var ball := SphereMesh.new()
			ball.radius = 0.5
			ball.height = 1.0
			ball.radial_segments = 14
			ball.rings = 7
			parts.add_mesh(st, ball, here * Transform3D(Basis.from_scale(part.size), Vector3.ZERO), part.color)
		"cylinder":
			parts.add_mesh(st, _cylinder(part.radius, part.get("top", part.radius), part.height, 16), here, part.color)
		"pipe":
			var points: Array = part.points
			for i in points.size() - 1:
				var along: Vector3 = points[i + 1] - points[i]
				var up := along.normalized()
				var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.UP).normalized()
				parts.add_mesh(st, _cylinder(part.radius, part.radius, along.length(), 10), place * Transform3D(Basis(side, up, side.cross(up)), (points[i] + points[i + 1]) * 0.5), part.color)
				if i > 0:
					var joint := SphereMesh.new()
					joint.radius = part.radius
					joint.height = part.radius * 2.0
					joint.radial_segments = 10
					joint.rings = 4
					parts.add_mesh(st, joint, place * Transform3D(Basis.IDENTITY, points[i]), part.color)
		"plate":
			_add_plate(parts, st, place, part)
		"text":
			var words := TextMesh.new()
			words.font = FairTheme.SLAB
			words.text = str(part.say).replace("{number}", str((_car as Car).number))
			words.font_size = 32
			words.curve_step = 3.0
			words.depth = 0.012
			words.pixel_size = part.height / 32.0
			# Mirrored writing is turned back round.
			var flip := Basis.from_scale(Vector3(-1.0, 1.0, 1.0)) if here.basis.determinant() < 0.0 else Basis.IDENTITY
			if words.get_surface_count() > 0:
				parts.add_mesh(st, words, here * Transform3D(flip, Vector3.ZERO), part.color)


## A flat sheet with this outline, which mustn't have dents in it.
func _add_plate(parts: CarParts, st: SurfaceTool, place: Transform3D, part: Dictionary) -> void:
	var points: Array = part.points
	var normal := Vector3.ZERO
	var middle := Vector3.ZERO
	for i in points.size():
		normal += (points[i] as Vector3).cross(points[(i + 1) % points.size()])
		middle += points[i] / points.size()
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	var off := normal * float(part.thick) * 0.5
	var turned := place.basis.inverse().transposed()
	var face := (turned * normal).normalized()
	for i in points.size():
		var a: Vector3 = points[i]
		var b: Vector3 = points[(i + 1) % points.size()]
		if a.distance_squared_to(b) < 1e-8:
			continue
		for side in [1.0, -1.0]:
			if i > 0 and i < points.size() - 1:
				parts._tri(st, [place * (points[0] + off * side), place * (a + off * side), place * (b + off * side)], [face * side, face * side, face * side], part.color)
		var out := (b - a).cross(normal).normalized()
		if out.dot(a - middle) < 0.0:
			out = -out
		out = (turned * out).normalized()
		parts._tri(st, [place * (a + off), place * (b + off), place * (b - off)], [out, out, out], part.color)
		parts._tri(st, [place * (a + off), place * (b - off), place * (a - off)], [out, out, out], part.color)


static func _cylinder(bottom: float, top: float, height: float, segments: int) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 0
	return mesh
