# SPDX-License-Identifier: GPL-3.0-or-later
# How a modelled car's bumper gives. It's a beam, or a cover over one: struck, it
# bends along its length and keeps its section, where sheet metal behind it folds
# every way. So the dent is worked out on a line along the bumper, and everything
# at one place along it moves together; a plastic cover only partly.
class_name BumperBeam

## How much of a part's own folding the beam takes away.
const METAL := 0.94
const PLASTIC := 0.55
## How far, in metres, the ends of a cover spring out once its clips have let go.
const SPRUNG := 0.085
## It gives a little less than the nose behind it, or that would come through it.
const HOLDS := 0.80
const BINS := 24
const META := &"bumper_line"

static var _halves := PackedFloat32Array()


## Where the face of a bumper runs: {"wide", "high", "end", "face"}, the last its z
## at BINS places from the middle out to either side. Kept with the mesh.
static func line_of(mesh: ArrayMesh) -> Dictionary:
	if mesh.has_meta(META):
		return mesh.get_meta(META)
	var points: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var box := mesh.get_aabb()
	var end := signf(box.get_center().z)
	var wide := maxf(box.end.x, -box.position.x)
	var face := PackedFloat32Array()
	face.resize(BINS)
	for p in points:
		var bin := mini(int(absf(p.x) / wide * BINS), BINS - 1)
		face[bin] = maxf(face[bin], p.z * end)
	for bin in range(1, BINS):
		if face[bin] < face[bin - 1] - 0.12:  # nothing there, or only its side
			face[bin] = face[bin - 1] - 0.01
	var line := {"wide": wide, "high": box.get_center().y, "end": end, "face": face}
	mesh.set_meta(META, line)
	return line


## The place on the line that each point goes with; `stiff` 1 all the way, 0 stays.
static func spine(points: PackedVector3Array, line: Dictionary, stiff: float) -> PackedVector3Array:
	var found := PackedVector3Array()
	found.resize(points.size())
	var wide: float = line.wide
	var face: PackedFloat32Array = line.face
	for i in points.size():
		var p := points[i]
		var out := clampf(absf(p.x) / wide * BINS - 0.5, 0.0, BINS - 1.001)
		var ahead := Vector3(p.x, line.high, lerpf(face[int(out)], face[int(out) + 1], fposmod(out, 1.0)) * line.end)
		var beside := Vector3(signf(p.x) * wide, line.high, p.z)
		found[i] = p.lerp(ahead.lerp(beside, smoothstep(wide - 0.18, wide - 0.05, absf(p.x))), stiff)
	return found


## Which way each point of a cover goes once its ends are off their clips: one
## side further than the other, as it does.
static func sprung(points: PackedVector3Array, line: Dictionary, left: bool) -> PackedVector3Array:
	var found := PackedVector3Array()
	found.resize(points.size())
	var tip := INF
	for p in points:
		tip = minf(tip, p.z * line.end)
	var corner: float = line.face[BINS - 2] - 0.05
	for i in points.size():
		var p := points[i]
		var back := clampf((corner - p.z * line.end) / maxf(corner - tip, 0.05), 0.0, 1.0) * smoothstep(line.wide - 0.16, line.wide - 0.06, absf(p.x))
		var far := 1.0 if (p.x < 0.0) == left else 0.35
		found[i] = Vector3(signf(p.x), -0.35, 0.0) * SPRUNG * far * back * back
	return found


## The points, each moved as its place on the line was. All in native code: a
## bumper has thousands, and they're moved in the middle of a pile-up.
static func moved(points: PackedVector3Array, from: PackedVector3Array, to: PackedVector3Array) -> PackedVector3Array:
	if _halves.size() != points.size():
		_halves.resize(points.size())
		_halves.fill(0.5)
	var twice := Transform3D(Basis.from_scale(Vector3.ONE * 2.0), Vector3.ZERO)
	var less := Transform3D(Basis.from_scale(-Vector3.ONE), Vector3.ZERO)
	return twice * DHCrush.give(twice * DHCrush.give(points, to, _halves), less * from, _halves)
