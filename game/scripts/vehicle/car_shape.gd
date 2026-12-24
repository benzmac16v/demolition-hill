# SPDX-License-Identifier: GPL-3.0-or-later
# Car body and greenhouse surfaces lofted along the car from a style's
# profile curves: rounded shoulders, tumblehome, a tucked sill, flared
# arches, tapered ends, fender crowns either side of a sunken hood, and a
# bowed, leaning nose and tail. The result is a dense, smooth-shaded
# single-surface mesh with panel codes in the vertex colours, which is what
# DamageVisuals crushes and car_paint.gdshader paints.
class_name CarShape
extends RefCounted

## Vertices around one body section and one cabin section.
const RING := 60
const CABIN_RING := 36
## Stations along the cabin between its rounded ends.
const CABIN_STATIONS := 12
## Distances from each end of the cabin (m) sampled to round the windscreen
## pillars and the leading edge of the roof, and how round they are.
const CABIN_STEPS := [0.0, 0.007, 0.022, 0.05]
const CABIN_ROUND := 0.05
## Columns across the windscreen and rear window.
const GLASS_COLUMNS := 14
## How far curved glass stands out of the flat, halfway up: the screens and
## the side windows. car_paint.gdshader lays the openings out on the same curve.
const GLASS_SWELL := 0.035
const SIDE_SWELL := 0.018
## Distances from each end (m) sampled densely to round the nose and tail.
const END_STEPS := [0.0, 0.012, 0.045, 0.1, 0.17, 0.25]
const BODY_SPACING := 0.1
## How far inside the body's sides the hood and trunk gaps run.
const LID_INSET := 0.17
## Columns across the nose and tail faces.
const CAP_COLUMNS := 10
## How far along the body (m) the bow and lean of an end fade out.
const END_REACH := 0.6
## How much a rounded end pulls the top down and the bottom up, as a
## fraction of its plan inset.
const TOP_ROUND := 0.35
const BOTTOM_ROUND := 0.45
## Pressed lines in the metal: how far a crease stands out (m) and how fast
## it fades to either side. Vertices crowd round each one (CREASE_CROWD times
## as dense) so it stays crisp without a finer mesh.
const CREASE := 0.022
const CREASE_FADE := 0.05
## The side line is a shelf: the metal swells out slowly up to it, then tucks
## back in within a few centimetres, so the top edge catches the light.
const LINE_BELOW := 0.16
const LINE_ABOVE := 0.045
const CREASE_CROWD := 4.0
## Where the hood's raised middle ends (m either side of the centreline).
const HOOD_LINE := 0.34
## How far the middle of the cowl stands above the `top` curve.
const COWL_CROWN := 0.03


## Lower body from a style profile (see CarBodyBuilder.STYLES):
## `length`, `half_width`, `top` and `bottom` ([z, y] centreline curves),
## `shoulder` (top edge radius), `plan_radius`, `crown`, `tumble`, `tuck`,
## `flare`. `arch` is CarBodyBuilder.arch_for() (flares sit over the
## wheels). `tints` holds one vertex colour per panel, nose to tail. Top
## faces behind `bed_from` get the dark pickup-bed colour.
static func body(p: Dictionary, arch: Vector4, tints: Array, bed_from := INF) -> ArrayMesh:
	var half_length: float = p.length * 0.5
	var stations := _stations(-half_length, half_length, p.get("spacing", BODY_SPACING))
	# A row of vertices right on each cut, so panels part along their gaps.
	var cuts: Vector2 = p.get("cuts", Vector2.ZERO)
	for cut in [cuts.x, cuts.y]:
		if cut != 0.0:
			var nearest := 0
			for i in stations.size():
				if absf(stations[i] - cut) < absf(stations[nearest] - cut):
					nearest = i
			stations[nearest] = cut
	var plan_radius: float = p.get("plan_radius", 0.18)
	var rings: Array[PackedVector3Array] = []
	for z in stations:
		var d := minf(z + half_length, half_length - z)
		var inset := _corner_inset(d, plan_radius)
		var half_width: float = p.half_width * taper(p, z) - inset
		var top := _curve(p.top, z) - inset * TOP_ROUND
		var bottom := _curve(p.bottom, z) + inset * BOTTOM_ROUND
		var section := _body_section(half_width, bottom, top, p, z)
		var ring := PackedVector3Array()
		for point in section:
			var x := point.x
			# Flares over the wheels, on the sides only.
			var flare: float = p.get("flare", 0.02)
			if arch.w > 0.0 and absf(x) > half_width * 0.75:
				var along := minf(absf(z - arch.x), absf(z - arch.y))
				var height := point.y - arch.z
				x += signf(x) * flare * exp(-along * along / 0.3) * exp(-height * height / 0.12)
			ring.append(Vector3(x, point.y, z - signf(z) * end_inset(p, signf(z), x, point.y) * (1.0 - smoothstep(0.0, END_REACH, d))))
		rings.append(ring)
	if p.has("cuts"):
		_pin_lid_edges(rings, stations, p.half_width - LID_INSET)
	var panels := tints.size()
	var colors: Array[Color] = []
	for ring_index in rings.size():
		var z: float = stations[ring_index]
		var panel := clampi(int((z + half_length) / p.length * panels), 0, panels - 1)
		colors.append(tints[panel])
	return _loft(rings, colors, true, func(v: Vector3, base: Color) -> Color:
		# Pickup bed floor: black liner, flat like primer.
		if v.z > bed_from and v.y > _curve(p.top, v.z) - 0.03 and absf(v.x) < p.half_width - 0.08:
			return Color(0.25, 0.25, 0.26, 0.66)
		return base,
		func(end: int, y: float) -> float:
			var sign := -1.0 if end == 0 else 1.0
			return sign * (half_length - end_inset(p, sign, 0.0, y)))


## Slides one lengthwise line of vertices each side onto the hood and trunk
## gaps, so the lids and wings part along them and not in steps.
static func _pin_lid_edges(rings: Array[PackedVector3Array], stations: PackedFloat32Array, edge: float) -> void:
	var middle := 0
	for i in stations.size():
		if absf(stations[i] + 1.5) < absf(stations[middle] + 1.5):
			middle = i
	var count := rings[middle].size()
	var column := count / 4
	for j in range(count / 4, count / 2):
		if absf(rings[middle][j].x - edge) < absf(rings[middle][column].x - edge) and rings[middle][j].y > rings[middle][column].y - 0.05:
			column = j
	for ring in rings.size():
		var points := rings[ring]
		for j in [column, count - column]:
			var x := signf(points[j].x) * minf(edge, (absf(points[column - 1].x) + edge) * 0.5)
			var to: Vector3 = points[j - 1] if (absf(points[j - 1].x) > absf(points[j].x)) == (absf(x) > absf(points[j].x)) else points[j + 1]
			var share := clampf((x - points[j].x) / (to.x - points[j].x), 0.0, 0.9) if absf(to.x - points[j].x) > 1e-4 else 0.0
			points[j] = points[j].lerp(to, share)
		rings[ring] = points


## Share of the full width left at `z`: bodies narrow toward both ends, and
## some swell over the rear wheels (`hip`).
static func taper(p: Dictionary, z: float) -> float:
	var half_length: float = p.length * 0.5
	var t := smoothstep(1.0, half_length, absf(z))
	var hip: float = p.get("hip", 0.0) * smoothstep(0.4, 1.35, z) * (1.0 - smoothstep(1.6, half_length, z))
	return 1.0 + hip - t * float(p.get("nose_taper", 0.06) if z < 0.0 else p.get("tail_taper", 0.05))


## How far back from the very end the nose (`end` -1) or tail (+1) face
## sits at (x, y): bowed in plan and leaning under at the bottom.
static func end_inset(p: Dictionary, end: float, x: float, y: float) -> float:
	var top := _curve(p.top, end * p.length * 0.5)
	var bow: float = p.get("bow", 0.07)
	var lean: float = p.get("nose_lean", 0.07) if end < 0.0 else p.get("tail_lean", 0.05)
	var across: float = x / p.half_width
	return bow * across * across + lean * clampf((top - y) / 0.6, 0.0, 1.0)


## Where the skin is at height `y` on the +X side at station `z`.
static func side_x(p: Dictionary, z: float, y: float, arch := Vector4.ZERO) -> float:
	return side_x_on(section_at(p, z), p, z, y, arch)


## The body's cross-section at `z`. Slow to work out: keep it for side_x_on()
## when you need several heights at one station.
static func section_at(p: Dictionary, z: float) -> PackedVector2Array:
	return _body_section(p.half_width * taper(p, z), _curve(p.bottom, z), _curve(p.top, z), p, z)


static func side_x_on(section: PackedVector2Array, p: Dictionary, z: float, y: float, arch := Vector4.ZERO) -> float:
	var half_width: float = p.half_width * taper(p, z)
	var x := half_width
	for i in section.size() / 2:
		if section[i].x > half_width * 0.75 and section[i + 1].y >= y:
			var span := maxf(section[i + 1].y - section[i].y, 1e-5)
			x = lerpf(section[i].x, section[i + 1].x, clampf((y - section[i].y) / span, 0.0, 1.0))
			break
	if arch.w > 0.0:
		var along := minf(absf(z - arch.x), absf(z - arch.y))
		var height := y - arch.z
		x += float(p.get("flare", 0.02)) * exp(-along * along / 0.3) * exp(-height * height / 0.12)
	return x


## Greenhouse: `length` and `height` at the base, `front_rake` and
## `rear_rake` (how far the glass leans in at the roof), `roof_inset`
## (fraction narrower at the roof), `crown`, optional `half_width`.
## Centred on the origin like the cabin box it replaces.
static func cabin(c: Dictionary) -> ArrayMesh:
	var length: float = c.length
	var height: float = c.height
	var half_width: float = c.get("half_width", 0.88)
	var inset: float = c.roof_inset
	var section := _cabin_section(half_width, height, inset, c.get("crown", 0.045))
	var rings: Array[PackedVector3Array] = []
	var colors: Array[Color] = []
	var share := func(y: float) -> float: return clampf((y + height * 0.5) / height, 0.0, 1.0)
	# Distance from the nearer end and which end that is, or how far between.
	var stations: Array[Vector2] = []
	for d in CABIN_STEPS:
		stations.append(Vector2(0.0, d))
	for i in range(1, CABIN_STATIONS):
		stations.append(Vector2(float(i) / CABIN_STATIONS, CABIN_STEPS[-1]))
	for i in CABIN_STEPS.size():
		stations.append(Vector2(1.0, CABIN_STEPS[-1 - i]))
	for station in stations:
		var s := station.x
		var pull := _corner_inset(station.y, CABIN_ROUND) if s == 0.0 or s == 1.0 else 0.0
		var ring := PackedVector3Array()
		for point in section:
			var f: float = share.call(point.y)
			var front := cabin_end(c, -1.0, point.x, f) + CABIN_STEPS[-1]
			var rear := cabin_end(c, 1.0, point.x, f) - CABIN_STEPS[-1]
			var z := lerpf(front, rear, s)
			if s == 0.0:
				z -= CABIN_STEPS[-1] - station.y
			elif s == 1.0:
				z += CABIN_STEPS[-1] - station.y
			var x := signf(point.x) * maxf(absf(point.x) - pull * 0.6, 0.0)
			ring.append(Vector3(x, point.y - pull * 0.6 * smoothstep(0.6, 1.0, f), z))
		rings.append(ring)
		colors.append(CarBodyBuilder.PANEL_TINTS[0])
	return _loft(rings, colors, true, func(v: Vector3, base: Color) -> Color:
		var f := (v.y + height * 0.5) / height
		return CarBodyBuilder.WINDOW_TINT if f > 0.1 and f < 0.9 else base,
		Callable(), GLASS_COLUMNS, func(end: int, row: int, across: float) -> float:
			return cabin_end(c, -1.0 if end == 0 else 1.0, section[row].x * across, share.call(section[row].y)))


## Half the cabin's width at height fraction `f`: leaning in, and bulging a
## little on the way like curved side glass.
static func cabin_side(c: Dictionary, f: float) -> float:
	return float(c.get("half_width", 0.88)) * (1.0 - float(c.roof_inset) * f) + SIDE_SWELL * 4.0 * f * (1.0 - f)


## Z of the windscreen (`end` -1) or rear window (+1) at half width `x` and
## height fraction `f`: raked, wrapped round toward the pillars in plan (by
## `bow` or `rear_bow` metres at the very edge), curved from sill to roof, and
## rolled over into the roof at the top.
static func cabin_end(c: Dictionary, end: float, x: float, f: float) -> float:
	var rake: float = c.front_rake if end < 0.0 else c.rear_rake
	var across := minf(absf(x) / cabin_side(c, f), 1.0)
	var wrap := 0.6 * across * across + 0.4 * pow(across, 5.0)
	return end * (c.length * 0.5 - rake * f + GLASS_SWELL * 4.0 * f * (1.0 - f) - glass_bow(c, end) * wrap)


static func glass_bow(c: Dictionary, end: float) -> float:
	return c.get("bow", 0.16) if end < 0.0 else c.get("rear_bow", 0.12)


## Body section: bottom centre, round the +X side, over the top and back
## down the -X side; RING points spaced evenly by arc length.
static func _body_section(half_width: float, bottom: float, top: float, p: Dictionary, z := 0.0) -> PackedVector2Array:
	var height := top - bottom
	# Ahead of the cabin the fenders crown up either side of the hood, which
	# has its own bulge down the middle; behind it, softer over the trunk.
	var cabin: Dictionary = p.get("cabin", {})
	var fender := 0.0
	var bulge := 0.0
	if not cabin.is_empty():
		var cowl: float = cabin.z - cabin.length * 0.5
		var back: float = cabin.z + cabin.length * 0.5
		var ahead := smoothstep(0.0, 0.3, cowl - z)
		var behind := smoothstep(0.0, 0.3, z - back)
		# Flat across at the very ends, where the nose and tail faces meet it.
		var fade := smoothstep(0.0, 0.3, float(p.length) * 0.5 - absf(z))
		fender = p.get("fender", 0.032) * (ahead + 0.6 * behind) * fade
		bulge = p.get("bulge", 0.02) * ahead * fade * (1.0 - 0.6 * smoothstep(1.8, 2.7, -z))
	var shoulder := minf(p.get("shoulder", 0.07), height * 0.35)
	var sill := minf(0.05, height * 0.2)
	var dense := PackedVector2Array()
	_line(dense, Vector2(0.0, bottom), Vector2(half_width - sill, bottom), 8)
	_arc(dense, Vector2(half_width - sill, bottom + sill), sill, -PI * 0.5, 0.0, 6)
	_line(dense, Vector2(half_width, bottom + sill), Vector2(half_width, top - shoulder), 72)
	_arc(dense, Vector2(half_width - shoulder, top - shoulder), shoulder, 0.0, PI * 0.5, 12)
	_line(dense, Vector2(half_width - shoulder, top), Vector2(0.0, top), 72)
	dense.append(Vector2(0.0, top))
	var tumble: float = p.get("tumble", 0.045)
	var tuck: float = p.get("tuck", 0.07)
	var crown: float = p.get("crown", 0.03)
	var belt := bottom + height * float(p.get("line", 0.62))
	var crease: float = p.get("crease", CREASE)
	# Fainter toward the ends, where the sides wrap round.
	crease *= 1.0 - 0.7 * smoothstep(2.0, 2.7, absf(z))
	var line_at := 0
	var hood_at := 0
	for i in dense.size():
		if dense[i].x > half_width - 0.001 and absf(dense[i].y - belt) < absf(dense[line_at].y - belt):
			line_at = i
		if dense[i].y >= top - 0.001 and absf(dense[i].x - HOOD_LINE) < absf(dense[hood_at].x - HOOD_LINE) or hood_at == 0 and dense[i].y >= top - 0.001:
			hood_at = i
	for i in dense.size():
		var v := dense[i]
		var low := clampf((bottom + 0.2 - v.y) / 0.2, 0.0, 1.0)
		var high := clampf((v.y - (top - 0.25)) / 0.25, 0.0, 1.0)
		var rise := v.y - belt
		var line := exp(-rise / LINE_ABOVE if rise > 0.0 else rise / LINE_BELOW) if i > 8 else 0.0
		v.x *= 1.0 - tuck * low * low - tumble * high * high
		v.x += crease * line
		var roof := clampf((v.y - (top - shoulder)) / maxf(shoulder, 0.01), 0.0, 1.0)
		v.y += crown * roof * (1.0 - (v.x / half_width) * (v.x / half_width))
		var ridge := (v.x - (half_width - 0.1)) / 0.075
		v.y += roof * (fender * exp(-ridge * ridge) + bulge * (1.0 - smoothstep(HOOD_LINE, HOOD_LINE + 0.05, v.x)))
		dense[i] = v
	return _mirror(_resample(dense, int(p.get("ring", RING)) / 2 + 1, [line_at, hood_at]))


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
		var f := clampf((v.y - bottom) / height, 0.0, 1.0)
		if i >= 6:
			v.x += SIDE_SWELL * 4.0 * f * (1.0 - f) * minf(v.x / roof_half, 1.0)
		if v.y > top - radius:
			var w := clampf((v.y - (top - radius)) / radius, 0.0, 1.0)
			v.y += crown * w * (1.0 - (v.x / roof_half) * (v.x / roof_half))
		dense[i] = v
	return _mirror(_resample(dense, CABIN_RING / 2 + 1))


## Joins rings into a smooth surface and closes both ends with gridded caps
## (so the faces can curve, and crumple). `end_at` gives a cap's z from its
## end, row and place across (1 to -1); without it caps bow to `middle_of`.
## Every triangle is wound clockwise seen from outside (Godot's front).
static func _loft(rings: Array[PackedVector3Array], colors: Array[Color], caps: bool, color_of: Callable, middle_of := Callable(), columns := CAP_COLUMNS, end_at := Callable()) -> ArrayMesh:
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
	# Caps get their own vertices (and smoothing groups) so the edge of the
	# face stays crisp. Each row spans the loop from +X to -X.
	var cap_info: Array = []  # [first vertex, end]
	var rows := count / 2 + 1
	if caps:
		var base := rings.size() * count
		for end in [0, rings.size() - 1]:
			var ring := rings[end]
			st.set_smooth_group(1 + end)
			for j in rows:
				var right := ring[j]
				var left := ring[(count - j) % count]
				# The middle column belongs to the bow's furthest point.
				var middle: float = middle_of.call(end, (right.y + left.y) * 0.5) if middle_of.is_valid() else (right.z + left.z) * 0.5
				for k in columns + 1:
					var t := float(k) / columns
					var v := right.lerp(left, t)
					var across := absf(t * 2.0 - 1.0)
					v.z = end_at.call(end, j, 1.0 - t * 2.0) if end_at.is_valid() else lerpf(middle, right.z, across * across)
					st.set_color(color_of.call(v, colors[end]))
					st.set_uv(Vector2(v.x, v.y))
					st.add_vertex(v)
			cap_info.append([base, end])
			base += rows * (columns + 1)
	for i in rings.size() - 1:
		for j in count:
			var a := i * count + j
			var b := (i + 1) * count + j
			var c := i * count + (j + 1) % count
			var d := (i + 1) * count + (j + 1) % count
			# Rings run up the +X side and stack toward +Z, so this order is
			# clockwise from outside whichever way the metal faces.
			for index in [a, b, c, b, d, c]:
				st.add_index(index)
	for info in cap_info:
		var base: int = info[0]
		for j in rows - 1:
			for k in columns:
				var a := base + j * (columns + 1) + k
				var b := a + 1
				var c := a + columns + 1
				var d := c + 1
				# Rows climb and columns run toward -X: clockwise from outside
				# depends on which end it is.
				var order := [a, c, b, b, c, d] if info[1] == 0 else [a, b, c, b, d, c]
				for index in order:
					st.add_index(index)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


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
## They crowd toward the points listed in `creases`, and one lands on each.
static func _resample(dense: PackedVector2Array, count: int, creases := []) -> PackedVector2Array:
	var lengths := PackedFloat32Array([0.0])
	for i in range(1, dense.size()):
		var step := dense[i].distance_to(dense[i - 1])
		var crowd := 1.0
		for at in creases:
			crowd += (CREASE_CROWD - 1.0) * exp(-dense[i].distance_to(dense[at]) / CREASE_FADE)
		lengths.append(lengths[i - 1] + step * crowd)
	var total := lengths[lengths.size() - 1]
	var out := PackedVector2Array()
	var seg := 0
	for k in count:
		var target := total * k / (count - 1)
		while seg < dense.size() - 2 and lengths[seg + 1] < target:
			seg += 1
		var span := maxf(lengths[seg + 1] - lengths[seg], 1e-6)
		out.append(dense[seg].lerp(dense[seg + 1], clampf((target - lengths[seg]) / span, 0.0, 1.0)))
	for at in creases:
		var nearest := 1
		for k in range(1, count - 1):
			if out[k].distance_squared_to(dense[at]) < out[nearest].distance_squared_to(dense[at]):
				nearest = k
		out[nearest] = dense[at]
	return out


## Half section (bottom centre to top centre, +X side) to a closed loop.
static func _mirror(half: PackedVector2Array) -> PackedVector2Array:
	var loop := half.duplicate()
	for k in range(half.size() - 2, 0, -1):
		loop.append(Vector2(-half[k].x, half[k].y))
	return loop
