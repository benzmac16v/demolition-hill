# SPDX-License-Identifier: GPL-3.0-or-later
# Car body and greenhouse surfaces lofted along the car from a style's
# profile curves: rounded shoulders, tumblehome, a tucked sill, flared
# arches and rounded corners in plan. The result is a dense, smooth-shaded
# single-surface mesh with panel codes in the vertex colours, which is what
# DamageVisuals crushes and car_paint.gdshader paints.
class_name CarShape
extends RefCounted

## Vertices around one body section and one cabin section.
const RING := 44
const CABIN_RING := 36
## Stations along the cabin.
const CABIN_STATIONS := 18
## Distances from each end (m) sampled densely to round the nose and tail.
const END_STEPS := [0.0, 0.012, 0.045, 0.1, 0.17, 0.25]
const BODY_SPACING := 0.11
## How much a rounded end pulls the top down and the bottom up, as a
## fraction of its plan inset.
const TOP_ROUND := 0.35
const BOTTOM_ROUND := 0.45


## Lower body from a style profile (see CarBodyBuilder.STYLES):
## `length`, `half_width`, `top` and `bottom` ([z, y] centreline curves),
## `shoulder` (top edge radius), `plan_radius`, `crown`, `tumble`, `tuck`,
## `flare`. `arch` is CarBodyBuilder.arch_for() (flares sit over the
## wheels). `tints` holds one vertex colour per panel, nose to tail. Top
## faces behind `bed_from` get the dark pickup-bed colour.
static func body(p: Dictionary, arch: Vector4, tints: Array, bed_from := INF) -> ArrayMesh:
	var half_length: float = p.length * 0.5
	var stations := _stations(-half_length, half_length, p.get("spacing", BODY_SPACING))
	var plan_radius: float = p.get("plan_radius", 0.18)
	var rings: Array[PackedVector3Array] = []
	var centres: Array[Vector3] = []
	for z in stations:
		var d := minf(z + half_length, half_length - z)
		var inset := _corner_inset(d, plan_radius)
		var half_width: float = p.half_width - inset
		var top := _curve(p.top, z) - inset * TOP_ROUND
		var bottom := _curve(p.bottom, z) + inset * BOTTOM_ROUND
		var section := _body_section(half_width, bottom, top, p)
		var ring := PackedVector3Array()
		for point in section:
			var x := point.x
			# Flares over the wheels, on the sides only.
			var flare: float = p.get("flare", 0.02)
			if arch.w > 0.0 and absf(x) > half_width * 0.75:
				var along := minf(absf(z - arch.x), absf(z - arch.y))
				var height := point.y - arch.z
				x += signf(x) * flare * exp(-along * along / 0.3) * exp(-height * height / 0.12)
			ring.append(Vector3(x, point.y, z))
		rings.append(ring)
		centres.append(Vector3(0.0, (top + bottom) * 0.5, z))
	var panels := tints.size()
	var colors: Array[Color] = []
	for ring_index in rings.size():
		var z: float = stations[ring_index]
		var panel := clampi(int((z + half_length) / p.length * panels), 0, panels - 1)
		colors.append(tints[panel])
	return _loft(rings, centres, colors, true, func(v: Vector3, base: Color) -> Color:
		# Pickup bed floor: black liner, flat like primer.
		if v.z > bed_from and v.y > _curve(p.top, v.z) - 0.03 and absf(v.x) < p.half_width - 0.08:
			return Color(0.25, 0.25, 0.26, 0.66)
		return base)


## Greenhouse: `length` and `height` at the base, `front_rake` and
## `rear_rake` (how far the glass leans in at the roof), `roof_inset`
## (fraction narrower at the roof), `crown`, optional `half_width`.
## Centred on the origin like the cabin box it replaces.
static func cabin(c: Dictionary) -> ArrayMesh:
	var length: float = c.length
	var height: float = c.height
	var half_width: float = c.get("half_width", 0.88)
	var inset: float = c.roof_inset
	var section := _cabin_section(half_width, height, inset, c.get("crown", 0.035))
	var rings: Array[PackedVector3Array] = []
	var centres: Array[Vector3] = []
	var colors: Array[Color] = []
	for i in CABIN_STATIONS:
		var s := float(i) / (CABIN_STATIONS - 1)
		var ring := PackedVector3Array()
		for point in section:
			var f := clampf((point.y + height * 0.5) / height, 0.0, 1.0)
			var front: float = -length * 0.5 + c.front_rake * f
			var rear: float = length * 0.5 - c.rear_rake * f
			ring.append(Vector3(point.x, point.y, lerpf(front, rear, s)))
		rings.append(ring)
		centres.append(Vector3(0.0, 0.0, lerpf(-length * 0.5 + c.front_rake * 0.5, length * 0.5 - c.rear_rake * 0.5, s)))
		colors.append(CarBodyBuilder.PANEL_TINTS[0])
	return _loft(rings, centres, colors, true, func(v: Vector3, base: Color) -> Color:
		var f := (v.y + height * 0.5) / height
		return CarBodyBuilder.WINDOW_TINT if f > 0.1 and f < 0.9 else base)


## Body section: bottom centre, round the +X side, over the top and back
## down the -X side; RING points spaced evenly by arc length.
static func _body_section(half_width: float, bottom: float, top: float, p: Dictionary) -> PackedVector2Array:
	var height := top - bottom
	var shoulder := minf(p.get("shoulder", 0.07), height * 0.35)
	var sill := minf(0.05, height * 0.2)
	var dense := PackedVector2Array()
	_line(dense, Vector2(0.0, bottom), Vector2(half_width - sill, bottom), 8)
	_arc(dense, Vector2(half_width - sill, bottom + sill), sill, -PI * 0.5, 0.0, 6)
	_line(dense, Vector2(half_width, bottom + sill), Vector2(half_width, top - shoulder), 18)
	_arc(dense, Vector2(half_width - shoulder, top - shoulder), shoulder, 0.0, PI * 0.5, 12)
	_line(dense, Vector2(half_width - shoulder, top), Vector2(0.0, top), 10)
	dense.append(Vector2(0.0, top))
	var tumble: float = p.get("tumble", 0.045)
	var tuck: float = p.get("tuck", 0.07)
	var crown: float = p.get("crown", 0.03)
	var belt := bottom + height * 0.62
	for i in dense.size():
		var v := dense[i]
		var low := clampf((bottom + 0.2 - v.y) / 0.2, 0.0, 1.0)
		var high := clampf((v.y - (top - 0.25)) / 0.25, 0.0, 1.0)
		var line := (v.y - belt) / 0.035
		v.x *= 1.0 - tuck * low * low - tumble * high * high + 0.012 * exp(-line * line)
		var roof := clampf((v.y - (top - shoulder)) / maxf(shoulder, 0.01), 0.0, 1.0)
		v.y += crown * roof * (1.0 - (v.x / half_width) * (v.x / half_width))
		dense[i] = v
	return _mirror(_resample(dense, int(p.get("ring", RING)) / 2 + 1))


## Cabin section: flat base, sides leaning in to the roof, rounded roof
## edges and a crowned roof.
static func _cabin_section(half_width: float, height: float, inset: float, crown: float) -> PackedVector2Array:
	var bottom := -height * 0.5
	var top := height * 0.5
	var roof_half := half_width * (1.0 - inset)
	var radius := minf(0.1, height * 0.2)
	var corner := Vector2(roof_half, top)
	var base := Vector2(half_width, bottom)
	var a := corner + (base - corner).normalized() * radius
	var b := corner + Vector2(-radius, 0.0)
	var dense := PackedVector2Array()
	_line(dense, Vector2(0.0, bottom), base, 6)
	_line(dense, base, a, 18)
	for i in 10:
		var t := float(i) / 10.0
		dense.append(a.lerp(corner, t).lerp(corner.lerp(b, t), t))
	_line(dense, b, Vector2(0.0, top), 10)
	dense.append(Vector2(0.0, top))
	for i in dense.size():
		var v := dense[i]
		if v.y > top - radius:
			var w := clampf((v.y - (top - radius)) / radius, 0.0, 1.0)
			v.y += crown * w * (1.0 - (v.x / roof_half) * (v.x / roof_half))
		dense[i] = v
	return _mirror(_resample(dense, CABIN_RING / 2 + 1))


## Joins rings into a smooth surface and closes both ends with flat caps.
## Every triangle is wound clockwise seen from outside (Godot's front).
static func _loft(rings: Array[PackedVector3Array], centres: Array[Vector3], colors: Array[Color], caps: bool, color_of: Callable) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var count := rings[0].size()
	for i in rings.size():
		var ring := rings[i]
		var run := 0.0
		for j in count:
			if j > 0:
				run += ring[j].distance_to(ring[j - 1])
			st.set_color(color_of.call(ring[j], colors[i]))
			st.set_uv(Vector2(ring[j].z, run))
			st.add_vertex(ring[j])
	# Caps get their own vertices (and smoothing groups) so the end faces
	# stay flat-shaded: [first vertex, ring, centre, outward].
	var cap_info: Array = []
	if caps:
		var base := rings.size() * count
		for end in [0, rings.size() - 1]:
			var ring := rings[end]
			var centre := Vector3.ZERO
			for v in ring:
				centre += v
			centre /= count
			st.set_smooth_group(1 + end)
			st.set_color(color_of.call(centre, colors[end]))
			st.set_uv(Vector2(centre.x, centre.y))
			st.add_vertex(centre)
			for v in ring:
				st.set_color(color_of.call(v, colors[end]))
				st.set_uv(Vector2(v.x, v.y))
				st.add_vertex(v)
			cap_info.append([base, ring, centre, Vector3(0.0, 0.0, -1.0 if end == 0 else 1.0)])
			base += count + 1
	for i in rings.size() - 1:
		var axis := (centres[i] + centres[i + 1]) * 0.5
		for j in count:
			var a := i * count + j
			var b := (i + 1) * count + j
			var c := i * count + (j + 1) % count
			var d := (i + 1) * count + (j + 1) % count
			_tri(st, rings, count, a, b, c, axis)
			_tri(st, rings, count, b, d, c, axis)
	for info in cap_info:
		var base: int = info[0]
		var ring: PackedVector3Array = info[1]
		var centre: Vector3 = info[2]
		var outward: Vector3 = info[3]
		for j in count:
			var p0 := base + 1 + j
			var p1 := base + 1 + (j + 1) % count
			# Clockwise from outside: the right-hand normal points inward.
			var n := (ring[j] - centre).cross(ring[(j + 1) % count] - centre)
			st.add_index(base)
			if n.dot(outward) < 0.0:
				st.add_index(p0)
				st.add_index(p1)
			else:
				st.add_index(p1)
				st.add_index(p0)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


static func _tri(st: SurfaceTool, rings: Array[PackedVector3Array], count: int, a: int, b: int, c: int, axis: Vector3) -> void:
	var pa: Vector3 = rings[a / count][a % count]
	var pb: Vector3 = rings[b / count][b % count]
	var pc: Vector3 = rings[c / count][c % count]
	var centroid := (pa + pb + pc) / 3.0
	var outward := Vector3(centroid.x - axis.x, centroid.y - axis.y, 0.0)
	# Clockwise from outside: the right-hand normal points inward.
	if (pb - pa).cross(pc - pa).dot(outward) < 0.0:
		st.add_index(a)
		st.add_index(b)
		st.add_index(c)
	else:
		st.add_index(a)
		st.add_index(c)
		st.add_index(b)


static func _stations(from: float, to: float, spacing: float) -> PackedFloat32Array:
	var zs := PackedFloat32Array()
	for d in END_STEPS:
		zs.append(from + d)
	var inner_from: float = from + END_STEPS[-1]
	var inner_to: float = to - END_STEPS[-1]
	var steps := maxi(1, int(roundf((inner_to - inner_from) / spacing)))
	for i in range(1, steps):
		zs.append(lerpf(inner_from, inner_to, float(i) / steps))
	for k in END_STEPS.size():
		zs.append(to - END_STEPS[END_STEPS.size() - 1 - k])
	return zs


## How far a rounded end pulls in at distance `d` from the very end.
static func _corner_inset(d: float, radius: float) -> float:
	if d >= radius:
		return 0.0
	var t := radius - d
	return radius - sqrt(maxf(radius * radius - t * t, 0.0))


## Catmull-Rom through [x, y] control points (clamped at the ends).
static func _curve(points: Array, x: float) -> float:
	var n := points.size()
	if x <= points[0][0]:
		return points[0][1]
	if x >= points[n - 1][0]:
		return points[n - 1][1]
	var i := 0
	while i < n - 2 and x > points[i + 1][0]:
		i += 1
	var p0: Array = points[maxi(i - 1, 0)]
	var p1: Array = points[i]
	var p2: Array = points[i + 1]
	var p3: Array = points[mini(i + 2, n - 1)]
	var span: float = p2[0] - p1[0]
	var t: float = (x - p1[0]) / span
	var m1: float = (p2[1] - p0[1]) / maxf(p2[0] - p0[0], 1e-4) * span
	var m2: float = (p3[1] - p1[1]) / maxf(p3[0] - p1[0], 1e-4) * span
	var t2 := t * t
	var t3 := t2 * t
	return (2.0 * t3 - 3.0 * t2 + 1.0) * p1[1] + (t3 - 2.0 * t2 + t) * m1 + (-2.0 * t3 + 3.0 * t2) * p2[1] + (t3 - t2) * m2


static func _line(out: PackedVector2Array, from: Vector2, to: Vector2, steps: int) -> void:
	for i in steps:
		out.append(from.lerp(to, float(i) / steps))


static func _arc(out: PackedVector2Array, centre: Vector2, radius: float, from: float, to: float, steps: int) -> void:
	for i in steps:
		var a := lerpf(from, to, float(i) / steps)
		out.append(centre + Vector2(cos(a), sin(a)) * radius)


## Evenly spaced points along a polyline, ending exactly on its last point.
static func _resample(dense: PackedVector2Array, count: int) -> PackedVector2Array:
	var lengths := PackedFloat32Array([0.0])
	for i in range(1, dense.size()):
		lengths.append(lengths[i - 1] + dense[i].distance_to(dense[i - 1]))
	var total := lengths[lengths.size() - 1]
	var out := PackedVector2Array()
	var seg := 0
	for k in count:
		var target := total * k / (count - 1)
		while seg < dense.size() - 2 and lengths[seg + 1] < target:
			seg += 1
		var span := maxf(lengths[seg + 1] - lengths[seg], 1e-6)
		out.append(dense[seg].lerp(dense[seg + 1], clampf((target - lengths[seg]) / span, 0.0, 1.0)))
	return out


## Half section (bottom centre to top centre, +X side) to a closed loop.
static func _mirror(half: PackedVector2Array) -> PackedVector2Array:
	var loop := half.duplicate()
	for k in range(half.size() - 2, 0, -1):
		loop.append(Vector2(-half[k].x, half[k].y))
	return loop
