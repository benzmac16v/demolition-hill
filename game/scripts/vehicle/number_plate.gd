# SPDX-License-Identifier: GPL-3.0-or-later
# Keeps a modelled car's number plate flat-ish in a wreck. Crushed like the skin
# behind it, such a small sheet was pleated until its lettering was swallowed;
# a real one hangs on two screws: it goes where the metal goes, tilts and bends.
class_name NumberPlate

## Vertex alpha that marks it (car_paint_photo.gdshader).
const CODE := 0.5333
## How far, in metres, it may bend out of its plane.
const BEND := 0.007


## Which of a mesh's vertices are the plate's.
static func find(colors: PackedColorArray) -> PackedInt32Array:
	var found := PackedInt32Array()
	for i in colors.size():
		if absf(colors[i].a - CODE) < 0.015:
			found.append(i)
	return found


## Lays the plate's vertices out again where the crushed ones are on the whole.
static func stiffen(current: PackedVector3Array, original: PackedVector3Array, plate: PackedInt32Array) -> PackedVector3Array:
	if plate.is_empty():
		return current
	var was := Vector3.ZERO
	var now := Vector3.ZERO
	for i in plate:
		was += original[i]
		now += current[i]
	was /= plate.size()
	now /= plate.size()
	# It's mounted level, so only its height can lean.
	var up := Vector3.ZERO
	for i in plate:
		up += (original[i] - was) * (original[i].y - was.y)
	var flat := Basis(Vector3.RIGHT, (up * Vector3(0.0, 1.0, 1.0)).normalized(), Vector3.ZERO)
	flat.z = flat.x.cross(flat.y)
	var right := Vector3.ZERO
	up = Vector3.ZERO
	for i in plate:
		var at := original[i] - was
		right += (current[i] - now) * at.dot(flat.x)
		up += (current[i] - now) * at.dot(flat.y)
	if right.length_squared() < 1e-12 or up.length_squared() < 1e-12:
		return current
	right = right.normalized()
	up = (up - right * up.dot(right)).normalized()
	var held := Basis(right, up, right.cross(up))
	# It lies on the foremost fold, or the metal would hide part of it.
	var proud := 0.0
	for i in plate:
		var out := (current[i] - now - held * (flat.transposed() * (original[i] - was))).dot(held.z)
		proud = maxf(proud, out - BEND)
	now += held.z * proud
	for i in plate:
		var at := now + held * (flat.transposed() * (original[i] - was))
		current[i] = at + held.z * clampf((current[i] - at).dot(held.z), -BEND, BEND)
	return current
