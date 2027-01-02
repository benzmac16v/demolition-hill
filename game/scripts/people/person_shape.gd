# SPDX-License-Identifier: GPL-3.0-or-later
# Sculpts people in code: heads with real features, hair (mullets above all),
# hats, beards, hands, cups, cans and cigarettes. The drivers (CabInterior)
# and the crowd (Spectators) are put together from these.
#
# Everything is in metres, facing -Z. A head has its middle at the origin with
# the eyes just above it; person.gdshaderinc paints the face on by the same
# measures. UV is (which limb, how far along), UV2 (sway, Stuff).
class_name PersonShape
extends RefCounted

## What a surface is made of, following on from CabInterior.Stuff.
enum Stuff { SKIN = 7, HAIR, TOP, TROUSERS, SHOES, GEAR, CAN, EMBER, HAT, UNDER, FLAG }
enum Hair { SHORT, MULLET, PERM_MULLET, LONG, PONYTAIL, BALDING, FLATTOP }
enum Hat { NONE, CAP, CAP_BACK, COWBOY, BANDANA, BEER_HELMET }
enum Beard { NONE, MOUSTACHE, HORSESHOE, GOATEE, FULL }

## Up the head: [height, half width, front, back].
const SKULL := [[0.118, 0.0, 0.0, 0.02], [0.1155, 0.022, -0.02, 0.042], [0.107, 0.041, -0.044, 0.063], [0.088, 0.0595, -0.069, 0.083], [0.058, 0.0715, -0.086, 0.097],
	[0.025, 0.0755, -0.0925, 0.101], [0.0, 0.0755, -0.0895, 0.099], [-0.03, 0.073, -0.087, 0.088], [-0.055, 0.0695, -0.086, 0.068], [-0.076, 0.063, -0.0855, 0.046],
	[-0.095, 0.0525, -0.083, 0.028], [-0.109, 0.037, -0.076, 0.01], [-0.117, 0.02, -0.062, -0.01], [-0.12, 0.0, -0.036, -0.036]]
const ROWS := {
	1: [0.118, 0.1, 0.06, 0.012, -0.03, -0.047, -0.076, -0.105, -0.12],
	2: [0.118, 0.107, 0.085, 0.055, 0.026, 0.006, -0.012, -0.03, -0.043, -0.052, -0.066, -0.08, -0.096, -0.111, -0.12],
	3: [0.118, 0.1155, 0.107, 0.095, 0.08, 0.063, 0.047, 0.034, 0.025, 0.018, 0.011, 0.005, -0.002, -0.009, -0.017, -0.025, -0.033, -0.039, -0.044, -0.048, -0.052, -0.056,
		-0.06, -0.0645, -0.068, -0.0705, -0.073, -0.077, -0.082, -0.087, -0.093, -0.1, -0.106, -0.112, -0.117, -0.12],
}
const COLUMNS := {1: 9, 2: 18, 3: 36}

## 1 for people far off, 2 for the crowd up close, 3 for drivers.
var detail := 3
var limb := 0.0
var along := 0.0
var stuff := Stuff.SKIN
var color := Color.WHITE
## Colours by Stuff, for pieces that aren't given one.
var palette := {}
## How far along the limb each row is, for the next grid only.
var rows_along := []
## Where the next pieces go.
var place := Transform3D.IDENTITY
## How far a point sways, by its height; for drivers.
var sway := func(_y: float) -> float: return 0.0

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uvs := PackedVector2Array()
var _uv2s := PackedVector2Array()
var _indices := PackedInt32Array()


func _init(how_fine := 3) -> void:
	detail = how_fine


func triangles() -> int:
	return _indices.size() / 3


## `loose` leaves out the index, for SurfaceTool.append_from().
func mesh(loose := false) -> ArrayMesh:
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
	if loose:
		var st := SurfaceTool.new()
		st.create_from(made, 0)
		st.deindex()
		made = st.commit()
	return made


## What the mesh is made from.
func arrays() -> Array:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _vertices
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_COLOR] = _colors
	data[Mesh.ARRAY_TEX_UV] = _uvs
	data[Mesh.ARRAY_TEX_UV2] = _uv2s
	data[Mesh.ARRAY_INDEX] = _indices
	return data


# --- Surfaces ---------------------------------------------------------------------

## Skin over rows of points, each row once round (or across, if not `closed`).
## Smooth, and faces outward whichever way the rows were made.
func grid(rows: Array, closed := true, shades := []) -> void:
	var n: int = rows[0].size()
	var from := _vertices.size()
	var normals := PackedVector3Array()
	normals.resize(rows.size() * n)
	var faces := PackedInt32Array()
	var outward := 0.0
	var middle := Vector3.ZERO
	for i in rows.size() - 1:
		var centre := Vector3.ZERO
		for k in n:
			centre += (rows[i][k] + rows[i + 1][k]) / (2.0 * n)
		for k in (n if closed else n - 1):
			var m := (k + 1) % n
			var a: Vector3 = rows[i][k]
			var b: Vector3 = rows[i][m]
			var c: Vector3 = rows[i + 1][k]
			var d: Vector3 = rows[i + 1][m]
			var face := (d - a).cross(c - b)
			outward += face.dot((a + b + c + d) * 0.25 - centre)
			middle += face
			for at in [i * n + k, i * n + m, i * n + n + k, i * n + n + m]:
				normals[at] += face
			faces.append_array([i * n + k, i * n + m, i * n + n + m, i * n + k, i * n + n + m, i * n + n + k])
	# An open sheet faces up.
	var flip := (outward if closed else middle.y) < 0.0
	var turn := place.basis.orthonormalized()
	for i in rows.size():
		for k in n:
			var at: Vector3 = place * (rows[i][k] as Vector3)
			var normal := normals[i * n + k]
			normal = normal.normalized() if normal.length_squared() > 1e-16 else Vector3.UP
			_vertices.append(at)
			_normals.append(turn * (-normal if flip else normal))
			_colors.append(shades[i][k] if not shades.is_empty() else palette.get(stuff, color))
			_uvs.append(Vector2(limb, rows_along[i] if not rows_along.is_empty() else along))
			_uv2s.append(Vector2(sway.call(at.y), stuff))
	rows_along = []
	for t in range(0, faces.size(), 3):
		_indices.append_array([from + faces[t], from + faces[t + (1 if flip else 2)], from + faces[t + (2 if flip else 1)]])


## Rounded sections in a row, each [centre, half axis u, half axis v]. `square`
## 2 is an oval, higher is boxier.
func loft(rings: Array, sides: int, caps := true, square := 2.0) -> void:
	var rows := []
	for ring in rings:
		rows.append(_ring(ring[0], ring[1], ring[2], sides, square))
	grid(rows)
	if caps:
		for end in [0, rows.size() - 1]:
			var dot := []
			dot.resize(sides)
			dot.fill(rings[end][0])
			# Its own points, so the edge stays crisp.
			var next: Vector3 = rings[1 if end == 0 else end - 1][0]
			_cap(rows[end], rings[end][0], (rings[end][0] as Vector3) - next)


func _cap(row: Array, centre: Vector3, out: Vector3) -> void:
	var from := _vertices.size()
	var turn := place.basis.orthonormalized()
	for at: Vector3 in [centre] + row:
		_vertices.append(place * at)
		_normals.append((turn * out).normalized())
		_colors.append(palette.get(stuff, color))
		_uvs.append(Vector2(limb, along))
		_uv2s.append(Vector2(sway.call((place * at).y), stuff))
	var n := row.size()
	var flip: bool = (row[0] - centre).cross(row[1] - centre).dot(out) > 0.0
	for k in n:
		_indices.append_array([from, from + 1 + ((k + 1) % n if flip else k), from + 1 + (k if flip else (k + 1) % n)])


static func _ring(centre: Vector3, u: Vector3, v: Vector3, sides: int, square := 2.0) -> Array:
	var row := []
	for k in sides:
		var a := TAU * k / sides
		var c := cos(a)
		var s := sin(a)
		if square != 2.0:
			c = signf(c) * pow(absf(c), 2.0 / square)
			s = signf(s) * pow(absf(s), 2.0 / square)
		row.append(centre + u * c + v * s)
	return row


## A round limb through `path` with a radius at each point.
func tube(path: Array, radii: Array, sides: int, caps := true) -> void:
	var rings := []
	for i in path.size():
		var way: Vector3 = ((path[mini(i + 1, path.size() - 1)] as Vector3) - (path[maxi(i - 1, 0)] as Vector3)).normalized()
		var u := (Vector3.RIGHT - way * way.x).normalized() if absf(way.x) < 0.9 else (Vector3.UP - way * way.y).normalized()
		rings.append([path[i], u * radii[i], way.cross(u) * radii[i]])
	loft(rings, sides, caps)


func ball(centre: Vector3, radii: Vector3, columns := 10, rows := 7) -> void:
	var out := []
	for i in rows + 1:
		var polar := PI * i / rows
		out.append(_ring(centre + Vector3(0, cos(polar) * radii.y, 0), Vector3(radii.x * sin(polar), 0, 0), Vector3(0, 0, radii.z * sin(polar)), columns))
	grid(out)


# --- Heads ------------------------------------------------------------------------

static func _skull(y: float) -> Array:
	for i in SKULL.size() - 1:
		if y >= SKULL[i + 1][0]:
			var f: float = (SKULL[i][0] - y) / (SKULL[i][0] - SKULL[i + 1][0])
			return [lerpf(SKULL[i][1], SKULL[i + 1][1], f), lerpf(SKULL[i][2], SKULL[i + 1][2], f), lerpf(SKULL[i][3], SKULL[i + 1][3], f)]
	return [0.0, -0.036, -0.036]


static func _bump(x: float, y: float, at_x: float, at_y: float, wide: float, high: float) -> float:
	var u := (x - at_x) / wide
	var v := (y - at_y) / high
	return exp(-u * u - v * v)


## How far the features stand out of the face at a spot.
static func features(x: float, y: float) -> float:
	x = absf(x)
	var out := 0.0
	# Nose: a bridge that rises to the tip, with wings, and stops short.
	var down := clampf((0.012 - y) / 0.054, 0.0, 1.0)
	var under := smoothstep(-0.0545, -0.0475, y)
	out += (0.004 + 0.021 * pow(down, 1.35)) * under * smoothstep(0.03, 0.008, y) * exp(-pow(x / lerpf(0.0068, 0.0105, down), 2.0))
	out += 0.009 * _bump(x, y, 0.0125, -0.0445, 0.0055, 0.0065)
	out -= 0.0085 * _bump(x, y, 0.031, 0.004, 0.0165, 0.0115)  # sockets
	out += 0.0045 * _bump(x, y, 0.032, 0.0035, 0.011, 0.0065)  # the eyes in them
	out += 0.0045 * _bump(x, y, 0.028, 0.021, 0.024, 0.008)  # brow
	out += 0.0045 * _bump(x, y, 0.047, -0.024, 0.016, 0.015)  # cheekbones
	out += 0.005 * _bump(x, y, 0.0, -0.069, 0.026, 0.018)  # mouth
	out += 0.0036 * _bump(x, y, 0.0, -0.0655, 0.017, 0.0036) + 0.0042 * _bump(x, y, 0.0, -0.0762, 0.0155, 0.0042)
	out -= 0.0024 * _bump(x, y, 0.0, -0.0706, 0.022, 0.0018)
	out -= 0.003 * _bump(x, y, 0.0, -0.0865, 0.018, 0.005)
	out += 0.0075 * _bump(x, y, 0.0, -0.102, 0.018, 0.012)  # chin
	return out


## The surface at a height and an angle from straight ahead, `off` metres above it.
static func skin_at(y: float, angle: float, off := 0.0) -> Vector3:
	var ring := _skull(y)
	var c := cos(angle)
	var s := sin(angle)
	var middle := minf(0.012, (ring[1] + ring[2]) * 0.5)
	var x: float = ring[0] * signf(s) * pow(absf(s), 0.88)
	var z: float = middle + (ring[1] - middle if c > 0.0 else middle - ring[2]) * absf(c) ** 0.92 * (1.0 if c > 0.0 else -1.0)
	if c > 0.0:
		z -= features(x, y) * smoothstep(0.0, 0.35, c)
	var at := Vector3(x, y, z)
	return at + (at - Vector3(0, 0.0, 0.005)).normalized() * off if off != 0.0 else at


## The face straight behind a spot seen from the front.
static func face_at(x: float, y: float, off := 0.0) -> Vector3:
	var wide: float = maxf(_skull(y)[0], 0.001)
	return skin_at(y, asin(clampf(signf(x) * pow(absf(x) / wide, 1.0 / 0.88), -1.0, 1.0))) + Vector3(0, 0, -off)


## Angles round the head, closer together in front.
func _angles() -> Array:
	var n: int = COLUMNS[detail]
	return range(n).map(func(k):
		var a: float = TAU * k / n
		return a - 0.45 * sin(a))


func head() -> void:
	limb = 3.0
	stuff = Stuff.SKIN
	var angles := _angles()
	grid(ROWS[detail].map(func(y): return angles.map(func(a): return skin_at(y, a))))
	if detail == 1:
		return
	for side in [-1.0, 1.0]:
		var was := place
		place = place * Transform3D(Basis.from_euler(Vector3(-0.2, side * 0.35, side * 0.12)), Vector3(side * 0.0775, -0.008, 0.016))
		ball(Vector3.ZERO, Vector3(0.007, 0.031, 0.0185), 8 if detail == 2 else 14, 5 if detail == 2 else 10)
		if detail == 3:
			ball(Vector3(side * 0.0035, 0.004, -0.002), Vector3(0.008, 0.024, 0.0135), 10, 8)
			ball(Vector3(side * 0.003, -0.024, -0.004), Vector3(0.0065, 0.009, 0.009), 8, 6)
		place = was


## `low` is where the collar is, in head measures.
func neck(low: Vector3, thick := 0.056) -> void:
	limb = 3.0
	stuff = Stuff.SKIN
	loft([[Vector3(0, -0.05, 0.028), Vector3(thick * 0.96, 0, 0), Vector3(0, 0, thick)], [Vector3(0, -0.11, 0.026), Vector3(thick * 0.93, 0, 0), Vector3(0, 0, thick * 0.95)],
		[low, Vector3(thick * 1.16, 0, 0), Vector3(0, 0, thick * 1.04)]], [0, 7, 12, 18][detail], false)


## Hair as a shell that dives under the skin where there's none.
func _shell(thick: Callable, low: float) -> void:
	var angles := _angles()
	var heights: Array = ROWS[detail].filter(func(y): return y > low) + [low]
	if detail == 3:
		heights = range(20).map(func(i): return lerpf(0.118, low, i / 19.0))
	grid(heights.map(func(y): return angles.map(func(a):
		return skin_at(y, a, thick.call(y, absf(wrapf(a, -PI, PI)), a)))))


## Above this is hair: `a` from 0 at the front to PI at the back.
static func _hairline(a: float) -> float:
	if a < 0.75:
		return lerpf(0.077, 0.068, a / 0.75)
	if a < 1.15:
		return lerpf(0.068, 0.03, (a - 0.75) / 0.4)
	if a < 1.32:
		return lerpf(0.03, -0.03, (a - 1.15) / 0.17)
	if a < 1.62:
		return -0.03
	return lerpf(-0.012, -0.085, clampf((a - 1.7) / 0.6, 0.0, 1.0))


func hair(style: Hair, hat := Hat.NONE) -> void:
	limb = 3.0
	stuff = Stuff.HAIR
	var covered := hat != Hat.NONE
	_shell(func(y: float, a: float, whole: float) -> float:
		var grows := smoothstep(-0.007, 0.006, y - _hairline(a))
		var top := smoothstep(0.02, 0.095, y)
		var thick := 0.011
		match style:
			Hair.SHORT:
				thick = lerpf(0.007, 0.014, top) + 0.002 * sin(whole * 17.0 + y * 90.0)
			Hair.MULLET:
				# Business: short at the sides, stood up on top.
				thick = lerpf(0.006, 0.026 + 0.006 * sin(whole * 9.0) * sin(y * 130.0 + whole * 5.0), top) + 0.012 * smoothstep(1.9, 2.5, a)
			Hair.PERM_MULLET:
				thick = 0.024 + 0.006 * sin(whole * 11.0) * sin(y * 110.0) + 0.004 * sin(whole * 23.0 + y * 200.0)
			Hair.LONG:
				thick = 0.013 + 0.003 * top - 0.006 * exp(-pow(sin(whole) * 9.0, 2.0)) * top
			Hair.PONYTAIL:
				thick = 0.007
			Hair.BALDING:
				grows *= smoothstep(0.058, 0.036, y)
				thick = 0.011
			Hair.FLATTOP:
				thick = 0.006 + 0.02 * smoothstep(0.05, 0.1, y) * smoothstep(0.0, 0.05, 0.13 - y)
				if y > 0.07:
					thick += 0.02 * sin(clampf((0.118 - y) / 0.048, 0.0, 1.0) * PI * 0.5)
		if covered:
			thick = minf(thick, lerpf(0.012, 0.002, smoothstep(0.0, 0.04, y)))
		return lerpf(-0.006, thick, grows), -0.092)
	match style:
		Hair.MULLET:
			_tail([[0.035, 0.066, 0.05, 0.03], [0.0, 0.074, 0.064, 0.033], [-0.05, 0.086, 0.069, 0.032], [-0.1, 0.094, 0.072, 0.03], [-0.15, 0.104, 0.07, 0.026], [-0.195, 0.114, 0.06, 0.02], [-0.225, 0.126, 0.04, 0.012]], 0.0035)
		Hair.PERM_MULLET:
			_tail([[0.04, 0.066, 0.058, 0.036], [0.0, 0.074, 0.076, 0.042], [-0.05, 0.08, 0.085, 0.044], [-0.1, 0.088, 0.094, 0.046], [-0.15, 0.095, 0.093, 0.042], [-0.19, 0.1, 0.075, 0.032], [-0.215, 0.104, 0.04, 0.016]], 0.007)
		Hair.LONG:
			_tail([[0.035, 0.066, 0.055, 0.032], [0.0, 0.074, 0.07, 0.034], [-0.08, 0.082, 0.08, 0.032], [-0.16, 0.092, 0.086, 0.028], [-0.24, 0.1, 0.082, 0.022], [-0.29, 0.104, 0.06, 0.012]], 0.0025)
			for side in [-1.0, 1.0]:
				var rings := []
				for p in [[0.03, 0.073, -0.012, 0.01, 0.034], [-0.04, 0.082, -0.006, 0.014, 0.04], [-0.11, 0.09, -0.002, 0.018, 0.04], [-0.18, 0.1, -0.012, 0.018, 0.034], [-0.25, 0.098, -0.034, 0.01, 0.018]]:
					rings.append([Vector3(side * p[1], p[0], p[2]), Vector3(p[3], 0, 0), Vector3(0, 0, p[4])])
				loft(rings, [0, 5, 8, 14][detail])
		Hair.PONYTAIL:
			var knot := Vector3(0, 0.03, 0.118)
			tube([knot + Vector3(0, 0.004, -0.02), knot, knot + Vector3(0, -0.03, 0.03), knot + Vector3(0, -0.1, 0.038), knot + Vector3(0, -0.17, 0.02), knot + Vector3(0, -0.2, 0.014)], [0.016, 0.014, 0.024, 0.024, 0.016, 0.004], [0, 5, 8, 12][detail])


## Party in the back: [height, depth, half width, half depth] each.
func _tail(sections: Array, locks: float) -> void:
	var sides: int = [0, 7, 12, 30][detail]
	var rows := []
	var steps := sections.size() if detail < 3 else 16
	for i in steps:
		var at := float(i) / (steps - 1) * (sections.size() - 1)
		var from: Array = sections[int(at)]
		var to: Array = sections[mini(int(at) + 1, sections.size() - 1)]
		var f := at - int(at)
		var row := []
		for k in sides:
			var a := TAU * k / sides
			var wave := locks * sin(a * 7.0 + i * 0.5) * (1.0 if detail == 3 else 0.4)
			# Ends of different lengths.
			var ragged := (0.012 * sin(a * 5.0 + 1.0) + 0.008 * sin(a * 11.0)) * maxf(0.0, at / (sections.size() - 1) * 2.0 - 1.0) if detail == 3 else 0.0
			row.append(Vector3(cos(a) * (lerpf(from[2], to[2], f) + wave), lerpf(from[0], to[0], f) + ragged, lerpf(from[1], to[1], f) + sin(a) * (lerpf(from[3], to[3], f) + wave)))
		rows.append(row)
	grid(rows)


func beard(style: Beard) -> void:
	if style == Beard.NONE:
		return
	limb = 3.0
	stuff = Stuff.HAIR
	if style in [Beard.FULL, Beard.GOATEE]:
		var angles := _angles()
		var heights := range([0, 5, 9, 18][detail]).map(func(i): return lerpf(0.0 if style == Beard.FULL else -0.048, -0.1195, i / float([0, 4, 8, 17][detail])))
		grid(heights.map(func(y): return angles.map(func(whole):
			var a := absf(wrapf(whole, -PI, PI))
			var at := skin_at(y, whole)
			var x := absf(at.x)
			var edge := lerpf(-0.055, 0.02, smoothstep(0.6, 1.3, a)) if style == Beard.FULL else -0.052
			var grows := smoothstep(0.012, -0.012, y - edge)
			grows *= smoothstep(1.9, 1.45, a) if style == Beard.FULL else smoothstep(0.038, 0.022, x)
			if a < 1.0:
				grows *= 1.0 - _mouth_gap(x, y)
			var thick := 0.012 + (0.022 if style == Beard.FULL else 0.012) * smoothstep(-0.07, -0.115, y) * smoothstep(1.5, 0.2, a)
			return skin_at(y, whole, lerpf(-0.008, thick, grows)) + Vector3(0, -0.028 if style == Beard.FULL else -0.012, 0) * smoothstep(-0.095, -0.119, y) * grows)))
	if style in [Beard.MOUSTACHE, Beard.HORSESHOE, Beard.FULL]:
		var spots := [[-0.036, -0.0705, 0.002], [-0.024, -0.0625, 0.0055], [-0.01, -0.0585, 0.007], [0.0, -0.0585, 0.006], [0.01, -0.0585, 0.007], [0.024, -0.0625, 0.0055], [0.036, -0.0705, 0.002]]
		if style == Beard.HORSESHOE:
			spots = [[-0.03, -0.108, 0.004], [-0.0315, -0.09, 0.0062], [-0.031, -0.074, 0.0065]] + spots.slice(1, 6) + [[0.031, -0.074, 0.0065], [0.0315, -0.09, 0.0062], [0.03, -0.108, 0.004]]
		var rings := []
		for i in spots.size():
			var next: Array = spots[mini(i + 1, spots.size() - 1)]
			var last: Array = spots[maxi(i - 1, 0)]
			var way := Vector2(next[0] - last[0], next[1] - last[1]).normalized()
			rings.append([face_at(spots[i][0], spots[i][1], 0.002), Vector3(-way.y, way.x, 0) * spots[i][2], Vector3(0, 0, spots[i][2] * 0.9)])
		loft(rings, [0, 4, 6, 10][detail])


static func _mouth_gap(x: float, y: float) -> float:
	return smoothstep(0.029, 0.023, x) * smoothstep(-0.088, -0.082, y) * smoothstep(-0.054, -0.06, y)


# --- Hats and things on the face ------------------------------------------------------

## A dome over the head from `low` up, `off` metres clear of it.
func _dome(low: float, off: float, taller: float, paint: Callable) -> void:
	var angles := _angles()
	var rows := []
	var shades := []
	var steps: int = [0, 4, 6, 12][detail]
	for i in steps + 1:
		var t := float(i) / steps
		var row := []
		var shade := []
		for a: float in angles:
			var base := skin_at(low, a, off)
			var round_off := pow(maxf(0.0, 1.0 - pow(1.0 - t, 2.6)), 1.0 / 2.6)
			var lean := Vector3(base.x * round_off, lerpf(low, 0.118 + off + taller, 1.0 - t), lerpf(0.004, base.z, round_off))
			row.append(lean)
			shade.append(paint.call(a, 1.0 - t))
		rows.append(row)
		shades.append(shade)
	grid(rows, true, shades)


## A thin sheet with both its sides.
func _sheet(rows: Array, thick: float) -> void:
	grid(rows, false)
	var under := rows.map(func(row): return row.map(func(p): return p - Vector3(0, thick, 0)))
	var from := _indices.size()
	var first := _vertices.size()
	grid(under, false)
	for i in range(first, _normals.size()):
		_normals[i] = -_normals[i]
	for t in range(from, _indices.size(), 3):
		var swap := _indices[t + 1]
		_indices[t + 1] = _indices[t + 2]
		_indices[t + 2] = swap


func _bill() -> void:
	var across: int = [0, 4, 6, 12][detail]
	var rows := []
	for i in 4:
		var row := []
		for k in across + 1:
			var u := lerpf(-1.0, 1.0, float(k) / across)
			var reach := 0.078 * sqrt(maxf(0.0, 1.0 - u * u * 0.86)) * i / 3.0
			var root := skin_at(0.045, u * 0.92, 0.008)
			row.append(Vector3(root.x * (1.0 - 0.08 * i / 3.0), 0.05 - 0.016 * u * u - 0.014 * i / 3.0, root.z - reach))
		rows.append(row)
	_sheet(rows, 0.0035)


func hat(which: Hat, main: Color, second: Color) -> void:
	limb = 3.0
	stuff = Stuff.HAT
	color = main
	match which:
		Hat.CAP, Hat.CAP_BACK:
			var was := place
			if which == Hat.CAP_BACK:
				place = place * Transform3D(Basis(Vector3.UP, PI).scaled(Vector3(1, 1, 0.98)), Vector3(0, -0.004, 0.012))
			# Foam in front, mesh behind.
			_dome(0.043, 0.009, 0.014, func(a: float, _t: float) -> Color: return second if absf(wrapf(a, -PI, PI)) < 0.95 else main)
			color = main
			_bill()
			place = was
		Hat.COWBOY:
			_dome(0.05, 0.009, 0.045, func(a: float, t: float) -> Color: return second if t < 0.16 else main)
			var around: int = [0, 10, 16, 32][detail]
			var rows := []
			for i in 4:
				var row := []
				for k in around + 1:
					var a := TAU * k / around
					var root := skin_at(0.05, a, 0.005)
					var out := Vector2(sin(a), -cos(a))
					# Rolled up at the sides, down at the front and back.
					var f := i / 3.0
					row.append(Vector3(root.x + out.x * 0.075 * f * (1.0 - 0.25 * absf(out.x) * f), 0.052 + 0.05 * f * f * out.x * out.x - 0.012 * f * out.y * out.y, root.z + out.y * 0.085 * f))
				rows.append(row)
			_sheet(rows, 0.004)
		Hat.BANDANA:
			_shell(func(y: float, a: float, whole: float) -> float:
				return lerpf(-0.006, 0.012 + 0.0015 * sin(whole * 13.0 + y * 60.0), smoothstep(-0.005, 0.004, y - lerpf(0.052, -0.012, smoothstep(0.3, 2.4, a)))), -0.03)
			for side in [-1.0, 1.0]:
				loft([[Vector3(0, -0.004, 0.112), Vector3(0.008, 0, 0), Vector3(0, 0, 0.006)], [Vector3(side * 0.02, -0.04, 0.126), Vector3(0.016, 0, 0), Vector3(0, 0, 0.003)], [Vector3(side * 0.03, -0.085, 0.124), Vector3(0.011, 0, 0), Vector3(0, 0, 0.002)]], 6)
		Hat.BEER_HELMET:
			_beer_helmet(main, second)
	color = Color.WHITE


## A hard hat with a can on each side and a straw from both to the mouth.
func _beer_helmet(main: Color, can_color: Color) -> void:
	stuff = Stuff.GEAR
	color = Color(main, 0.7)
	_dome(0.04, 0.015, 0.006, func(a: float, _t: float) -> Color: return color)
	var sides: int = [0, 6, 10, 18][detail]
	# Ridges over the top, a brim all round and a peak.
	if detail == 3:
		for x in [-0.024, 0.0, 0.024]:
			tube(range(9).map(func(i):
				var t := lerpf(-1.0, 1.0, i / 8.0)
				return Vector3(x, 0.138 - 0.06 * t * t * t * t - 0.016 * t * t - absf(x) * 0.12, 0.004 + t * 0.103)), [0.003, 0.0055, 0.006, 0.006, 0.006, 0.006, 0.006, 0.0055, 0.003], 7)
	var brim := []
	for i in 3:
		brim.append(range(sides * 2 + 1).map(func(k):
			var a: float = TAU * k / (sides * 2)
			var root := skin_at(0.042, a, 0.012)
			var out := Vector2(sin(a), -cos(a))
			var reach := (0.012 + 0.032 * smoothstep(0.35, 0.95, cos(a))) * i / 2.0
			return Vector3(root.x + out.x * reach, 0.044 - 0.007 * i / 2.0, root.z + out.y * reach)))
	_sheet(brim, 0.004)
	for side in [-1.0, 1.0]:
		if detail == 1:
			can(Vector3(side * 0.131, 0.016, 0.006), can_color)
			continue
		var foot := Vector3(side * 0.131, 0.016, 0.006)
		can(foot, can_color)
		# The cradle that holds it.
		stuff = Stuff.GEAR
		limb = 3.0
		color = Color(0.02, 0.02, 0.02, 0.4)
		for y in [0.022, 0.075]:
			loft([[foot + Vector3(0, y - 0.005, 0), Vector3(0.0355, 0, 0), Vector3(0, 0, 0.0355)], [foot + Vector3(0, y + 0.005, 0), Vector3(0.0355, 0, 0), Vector3(0, 0, 0.0355)]], sides)
		ball(foot + Vector3(0, -0.002, 0), Vector3(0.03, 0.005, 0.03), sides, 4)
		# The straw: up out of the can, forward over the brim and down to the lips.
		stuff = Stuff.GEAR
		color = Color(0.75, 0.12, 0.1, 0.6)
		var mouth := face_at(side * 0.006, -0.0705, 0.004)
		tube([foot + Vector3(-side * 0.004, 0.11, -0.012), foot + Vector3(-side * 0.004, 0.14, -0.02), foot + Vector3(-side * 0.006, 0.138, -0.05), foot + Vector3(-side * 0.012, 0.09, -0.098), foot + Vector3(-side * 0.026, 0.025, -0.122),
			foot + Vector3(-side * 0.055, -0.04, -0.13), mouth.lerp(foot, 0.3) + Vector3(0, -0.022, -0.036), mouth + Vector3(side * 0.012, -0.004, -0.018), mouth], [0.0032, 0.0032, 0.0032, 0.0032, 0.0032, 0.0032, 0.0032, 0.0032, 0.003], [0, 3, 4, 7][detail])


func shades(aviators := true) -> void:
	limb = 3.0
	stuff = Stuff.GEAR
	for side in [-1.0, 1.0]:
		color = Color(0.012, 0.011, 0.01, 0.95)
		var lens := face_at(side * 0.031, 0.0, 0.0) + Vector3(0, 0, -0.011)
		var tilt := Basis(Vector3.UP, -side * 0.22)
		var drop := 0.021 if aviators else 0.0145
		var rows := []
		for i in 4:
			var f: float = [1.0, 0.9, 0.5, 0.05][i]
			rows.append(_ring(lens + tilt * Vector3(side * 0.001, -0.002, -[0.0, 0.002, 0.0038, 0.0042][i]), tilt * Vector3(0.0245 * f, 0, 0), Vector3(0, drop * f, 0), [0, 6, 8, 18][detail], 2.6))
		grid(rows)
		color = Color(0.55, 0.42, 0.16, 0.85) if aviators else Color(0.02, 0.02, 0.02, 0.7)
		if detail == 3:
			var rim := range(19).map(func(k): return lens + tilt * Vector3(cos(TAU * k / 18.0) * 0.0248, sin(TAU * k / 18.0) * (drop + 0.0004) - 0.002, 0.0))
			tube(rim, range(19).map(func(_k): return 0.0011), 5, false)
		if detail > 1:
			tube([lens + tilt * Vector3(side * 0.024, 0.007, 0), Vector3(side * 0.078, 0.008, -0.045), Vector3(side * 0.082, 0.006, 0.012)], [0.0014, 0.0014, 0.0014], 4)
	if detail > 1:
		var bridge := face_at(0.0, 0.004, 0.007)
		tube([bridge + Vector3(-0.012, 0, 0.002), bridge, bridge + Vector3(0.012, 0, 0.002)], [0.0014, 0.0014, 0.0014], 4)
	color = Color.WHITE


## In the corner of the mouth, or anywhere else `from` points `way`.
func cigarette(from: Vector3, way: Vector3, part := 3.0) -> void:
	if detail == 1:
		return  # finer than a pixel
	limb = part
	stuff = Stuff.GEAR
	way = way.normalized()
	var sides: int = [0, 4, 5, 9][detail]
	var thick := 0.004 if detail == 3 else 0.0055
	color = Color(0.62, 0.36, 0.13, 0.1)
	tube([from, from + way * 0.024], [thick, thick], sides)
	color = Color(0.8, 0.79, 0.75, 0.05)
	tube([from + way * 0.024, from + way * 0.066], [thick, thick], sides)
	color = Color(0.25, 0.24, 0.23, 0.0)
	tube([from + way * 0.066, from + way * 0.073], [thick * 0.98, thick * 0.85], sides)
	stuff = Stuff.EMBER
	color = Color(1.0, 0.3, 0.05, 0.0)
	ball(from + way * 0.0735, Vector3.ONE * thick * 0.95, sides, 4)
	color = Color.WHITE


# --- Drinks ---------------------------------------------------------------------------

## An aluminium can standing on `foot`, 12.2 cm tall.
func can(foot: Vector3, paint: Color) -> void:
	stuff = Stuff.CAN
	var metal := Color(0.75, 0.76, 0.78, 0.9)
	if detail == 1:
		color = Color(paint, 0.75)
		loft([[foot, Vector3(0.033, 0, 0), Vector3(0, 0, 0.033)], [foot + Vector3(0, 0.12, 0), Vector3(0.031, 0, 0), Vector3(0, 0, 0.031)]], 5)
		color = Color.WHITE
		return
	var sides: int = [0, 7, 10, 20][detail]
	var rows := []
	var shades := []
	for step in [[0.0, 0.024, metal], [0.008, 0.0325, metal], [0.0095, 0.033, Color(paint, 0.75)], [0.045, 0.033, Color(paint, 0.75)], [0.046, 0.033, Color(0.8, 0.8, 0.78, 0.7)], [0.072, 0.033, Color(0.8, 0.8, 0.78, 0.7)],
			[0.073, 0.033, Color(paint, 0.75)], [0.106, 0.033, Color(paint, 0.75)], [0.107, 0.0325, metal], [0.119, 0.027, metal], [0.122, 0.0265, metal], [0.119, 0.024, metal], [0.1185, 0.0, metal]]:
		rows.append(_ring(foot + Vector3(0, step[0], 0), Vector3(step[1], 0, 0), Vector3(0, 0, step[1]), sides))
		var shade := []
		shade.resize(sides)
		shade.fill(step[2])
		shades.append(shade)
	grid(rows, true, shades)


## The red one, or any colour, with something in it.
func cup(foot: Vector3, paint: Color, straw := false) -> void:
	stuff = Stuff.GEAR
	if detail == 1:
		color = Color(paint, 0.4)
		loft([[foot, Vector3(0.029, 0, 0), Vector3(0, 0, 0.029)], [foot + Vector3(0, 0.118, 0), Vector3(0.0445, 0, 0), Vector3(0, 0, 0.0445)]], 5)
		color = Color.WHITE
		return
	var sides: int = [0, 7, 10, 20][detail]
	var rows := []
	var shades := []
	var white := Color(0.8, 0.79, 0.76, 0.35)
	var foam := Color(0.75, 0.68, 0.5, 0.1) if not straw else Color(0.07, 0.03, 0.015, 0.6)
	for step in [[0.0, 0.0, Color(paint, 0.4)], [0.0, 0.029, Color(paint, 0.4)], [0.05, 0.036, Color(paint, 0.4)], [0.112, 0.0435, Color(paint, 0.4)], [0.116, 0.0455, Color(paint, 0.4)], [0.118, 0.0435, white], [0.1, 0.0405, white], [0.099, 0.04, foam], [0.101, 0.0, foam]]:
		rows.append(_ring(foot + Vector3(0, step[0], 0), Vector3(step[1], 0, 0), Vector3(0, 0, step[1]), sides))
		var shade := []
		shade.resize(sides)
		shade.fill(step[2])
		shades.append(shade)
	grid(rows, true, shades)
	if straw:
		color = Color(0.8, 0.8, 0.8, 0.5)
		tube([foot + Vector3(0.008, 0.08, 0), foot + Vector3(-0.004, 0.165, 0.012), foot + Vector3(-0.01, 0.185, 0.032)], [0.0032, 0.0032, 0.0032], 5)
		color = Color.WHITE


## A flag on a stick, held at `grip`. The shader has its colours.
func flag(grip: Vector3) -> void:
	stuff = Stuff.GEAR
	color = Color(0.3, 0.2, 0.1, 0.2)
	tube([grip + Vector3(0, -0.12, 0), grip + Vector3(0, 0.92, 0)], [0.008, 0.007], 3 if detail == 1 else 6)
	stuff = Stuff.FLAG
	color = Color.WHITE
	var across := 4 if detail == 1 else 10
	for face: float in [1.0, -1.0]:
		var rows := []
		for y: float in [0.52, 0.9]:
			var row := []
			for k in across + 1:
				row.append(grip + Vector3(0.58 * k / across, y, 0.002 * face))
			if face < 0.0:
				row.reverse()
			rows.append(row)
		grid(rows, false)


# --- Hands ------------------------------------------------------------------------------

## A hand from the wrist along `reach`, its palm facing `palm`. `curl` 0 is
## flat, 1 a fist round something `wide` metres across. `raised` is a finger
## (0 the index) that stays straight.
func hand(wrist: Vector3, reach: Vector3, palm: Vector3, side: float, curl: float, wide := 0.06, raised := -1) -> void:
	stuff = Stuff.SKIN
	reach = reach.normalized()
	palm = (palm - reach * palm.dot(reach)).normalized()
	var across := reach.cross(palm)  # toward the thumb
	across *= signf(side)
	var sides: int = [0, 5, 8, 12][detail]
	var knuckles := wrist + reach * 0.088
	loft([[wrist - reach * 0.035, across * 0.018, palm * 0.016], [wrist - reach * 0.004, across * 0.0255, palm * 0.0215], [wrist + reach * 0.02, across * 0.031, palm * 0.019], [wrist + reach * 0.055, across * 0.041, palm * 0.017], [knuckles, across * 0.041, palm * 0.0145]], sides, true, 2.6)
	var bend := func(root: Vector3, length: float, turn: float) -> Array:
		# Three bones, each bent a third of the way.
		var path := [root]
		var way := reach
		for i in 3:
			way = reach * cos(turn * (i + 0.6)) + palm * sin(turn * (i + 0.6))
			path.append(path[-1] + way * length * [0.42, 0.32, 0.26][i])
		return path
	var turn := curl * lerpf(1.05, 0.72, clampf(wide / 0.08, 0.0, 1.0))
	if detail == 3:
		for i in 4:
			var root := knuckles + across * lerpf(0.032, -0.032, i / 3.0) - reach * 0.004
			tube(bend.call(root, [0.078, 0.086, 0.08, 0.063][i], turn if i != raised else 0.04), [0.0096, 0.0092, 0.0084, 0.0066], 8)
	else:
		var path: Array = bend.call(knuckles - reach * 0.004, 0.082, turn)
		var rings := []
		for i in path.size():
			var way: Vector3 = (path[mini(i + 1, 3)] - path[maxi(i - 1, 0)]).normalized()
			rings.append([path[i], across * [0.039, 0.038, 0.035, 0.026][i], way.cross(across).normalized() * [0.012, 0.0105, 0.0095, 0.006][i]])
		loft(rings, sides, true, 2.6)
	var base := wrist + reach * 0.024 + across * 0.027 + palm * 0.004
	if raised >= 0:
		curl = 1.0  # over the fingers that are down
	tube([base, base + across * 0.022 + reach * 0.022 + palm * 0.006, base + across * lerpf(0.032, 0.02, curl) + reach * 0.044 + palm * lerpf(0.008, 0.026, curl), base + across * lerpf(0.036, 0.008, curl) + reach * 0.062 + palm * lerpf(0.01, 0.042, curl)],
		[0.0135, 0.0118, 0.0105, 0.0075], [0, 4, 6, 8][detail])


# --- Bodies -----------------------------------------------------------------------------

## Hem to collar, from the hips: [height, depth offset, half width, half depth].
const TORSO := [[-0.045, 0.0, 0.176, 0.126], [0.03, 0.0, 0.17, 0.12], [0.1, 0.0, 0.163, 0.114], [0.18, 0.0, 0.158, 0.108], [0.27, 0.0, 0.168, 0.111], [0.355, 0.002, 0.182, 0.117],
	[0.42, 0.006, 0.186, 0.112], [0.468, 0.01, 0.174, 0.1], [0.505, 0.014, 0.143, 0.086], [0.532, 0.016, 0.104, 0.074], [0.552, 0.016, 0.074, 0.065]]
const TORSO_WOMAN := [[-0.045, 0.0, 0.178, 0.122], [0.03, 0.0, 0.17, 0.114], [0.1, 0.0, 0.148, 0.1], [0.18, 0.0, 0.133, 0.09], [0.27, 0.0, 0.143, 0.095], [0.355, 0.002, 0.155, 0.101],
	[0.42, 0.006, 0.16, 0.098], [0.468, 0.01, 0.148, 0.088], [0.505, 0.014, 0.115, 0.075], [0.532, 0.016, 0.082, 0.064], [0.552, 0.016, 0.06, 0.055]]
const SQUARE := 2.4

## 0-1: how far the belly has got.
var stout := 0.0
var woman := false
## How far back the collar is from the hips.
var lean := 0.0


func _section(y: float) -> Array:
	var table := TORSO_WOMAN if woman else TORSO
	var i := 0
	while i < table.size() - 2 and y > table[i + 1][0]:
		i += 1
	var f := clampf((y - table[i][0]) / (table[i + 1][0] - table[i][0]), 0.0, 1.0)
	var wide := 1.0 + stout * 0.16 * smoothstep(0.5, 0.2, y)
	return [lerpf(table[i][1], table[i + 1][1], f) + lean * smoothstep(-0.05, 0.55, y), lerpf(table[i][2], table[i + 1][2], f) * wide, lerpf(table[i][3], table[i + 1][3], f)]


## How far the front stands out: chest and belly.
func _front(x: float, y: float) -> float:
	var out := stout * 0.105 * exp(-pow((y - 0.13) / 0.12, 2.0)) * exp(-pow(x / 0.13, 2.0))
	return out + (0.045 * _bump(absf(x), y, 0.072, 0.345, 0.052, 0.055) if woman else 0.011 * _bump(absf(x), y, 0.08, 0.37, 0.06, 0.05))


## The front of the shirt, for belts and bibs to lie on.
func chest_at(x: float, y: float, off := 0.0) -> Vector3:
	var s := _section(y)
	var deep: float = s[2] * pow(maxf(0.0, 1.0 - pow(minf(absf(x) / s[1], 1.0), SQUARE)), 1.0 / SQUARE)
	return Vector3(x, y, s[0] - deep - _front(x, y) - off)


func torso() -> void:
	limb = 4.0
	var sides: int = [0, 9, 16, 32][detail]
	stuff = Stuff.TROUSERS
	loft([[Vector3(0, -0.09, 0.012), Vector3(0.12, 0, 0), Vector3(0, 0, 0.085)], [Vector3(0, -0.05, 0.004), Vector3(0.162, 0, 0), Vector3(0, 0, 0.114)], [Vector3(0, 0.04, 0.0), Vector3(0.16, 0, 0), Vector3(0, 0, 0.11)]], sides, true, SQUARE)
	stuff = Stuff.TOP
	var heights: Array = [[], [-0.03, 0.12, 0.27, 0.42, 0.505, 0.552], [-0.045, 0.03, 0.1, 0.18, 0.27, 0.34, 0.42, 0.468, 0.505, 0.532, 0.552], range(25).map(func(i): return lerpf(-0.045, 0.552, i / 24.0))][detail]
	var rows := []
	for y: float in heights:
		var s := _section(y)
		var row := _ring(Vector3(0, y, s[0]), Vector3(s[1], 0, 0), Vector3(0, 0, s[2]), sides, SQUARE)
		for k in sides:
			var at: Vector3 = row[k]
			if at.z < s[0]:
				at.z -= _front(at.x, y) * smoothstep(0.0, 0.05, s[0] - at.z)
			row[k] = at
		rows.append(row)
	grid(rows)


## Shoulder to wrist, all skin: the shader draws the sleeve by how far along it is.
func arm(shoulder: Vector3, elbow: Vector3, wrist: Vector3, side: float, part: float, thick := 1.0) -> void:
	limb = part
	stuff = Stuff.SKIN
	if woman:
		thick *= 0.8
	var steps: int = [0, 4, 9, 15][detail]
	var rings := []
	var alongs := []
	var root := shoulder + Vector3(-side * 0.07, 0.028, 0.0)
	for i in steps + 1:
		var t := float(i) / steps
		var at: Vector3
		if t < 0.12:
			at = root.lerp(shoulder.lerp(elbow, 0.1), t / 0.12)
		elif t < 0.5:
			at = shoulder.lerp(elbow, lerpf(0.1, 1.0, (t - 0.12) / 0.38))
		else:
			at = elbow.lerp(wrist, (t - 0.5) / 0.5)
		# Round the elbow off.
		var bend := maxf(0.0, 1.0 - absf(t - 0.5) / 0.12)
		at += ((shoulder.lerp(elbow, 0.85) + elbow.lerp(wrist, 0.15)) * 0.5 - elbow) * bend * 0.5
		var radius := 0.0
		var table := [[0.0, 0.044], [0.12, 0.061], [0.3, 0.051], [0.46, 0.041], [0.5, 0.041], [0.62, 0.044], [0.8, 0.036], [1.0, 0.0265]]
		for j in table.size() - 1:
			if t >= table[j][0]:
				radius = lerpf(table[j][1], table[j + 1][1], (t - table[j][0]) / (table[j + 1][0] - table[j][0]))
		var way := ((elbow - shoulder) if t < 0.5 else (wrist - elbow)).normalized()
		if absf(t - 0.5) < 0.05:
			way = (wrist - shoulder).normalized()
		elif t < 0.05:
			way = Vector3(side, -0.35, 0.0).normalized()
		var u := (Vector3.RIGHT - way * way.x).normalized() if absf(way.x) < 0.95 else Vector3.UP
		rings.append(_ring(at, u * radius * thick, way.cross(u) * radius * thick * 1.06, [0, 5, 9, 16][detail]))
		alongs.append(t)
	rows_along = alongs
	grid(rings)
	along = 1.0


## Hip to ankle in trousers. The shader makes shorts of some.
func leg(hip: Vector3, knee: Vector3, ankle: Vector3, part := 0.0) -> void:
	limb = part
	stuff = Stuff.TROUSERS
	var path := []
	var alongs := []
	var radii := []
	for step in [[0.0, 0.088], [0.2, 0.084], [0.4, 0.07], [0.5, 0.063], [0.6, 0.06], [0.74, 0.06], [0.9, 0.054], [1.0, 0.056]] if detail > 1 else [[0.0, 0.088], [0.42, 0.067], [0.58, 0.06], [1.0, 0.053]]:
		var t: float = step[0]
		path.append(hip.lerp(knee, t * 2.0) if t <= 0.5 else knee.lerp(ankle, t * 2.0 - 1.0))
		alongs.append(t)
		radii.append(step[1])
	var rings := []
	for i in path.size():
		var way: Vector3 = (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
		var u := (Vector3.RIGHT - way * way.x).normalized()
		rings.append(_ring(path[i], u * radii[i], way.cross(u) * radii[i], [0, 5, 9, 14][detail]))
	rows_along = alongs
	grid(rings)
	along = 0.0


## A boot under `ankle`, pointing forward.
func shoe(ankle: Vector3, part := 0.0) -> void:
	limb = part
	stuff = Stuff.SHOES
	var rings := []
	for step in ([[0.062, 0.05, 0.026, 0.036], [0.045, 0.045, 0.036, 0.046], [-0.02, 0.045, 0.039, 0.046], [-0.07, 0.03, 0.043, 0.031], [-0.13, 0.024, 0.047, 0.025], [-0.17, 0.02, 0.04, 0.021], [-0.187, 0.016, 0.02, 0.014]] if detail > 1 else [[0.06, 0.045, 0.034, 0.045], [-0.03, 0.042, 0.04, 0.042], [-0.18, 0.02, 0.036, 0.02]]):
		rings.append([ankle + Vector3(0, step[1] - 0.075, step[0]), Vector3(step[2], 0, 0), Vector3(0, step[3], 0)])
	loft(rings, [0, 5, 8, 14][detail], true, 3.0)
	if detail > 1:
		tube([ankle + Vector3(0, -0.04, 0.012), ankle + Vector3(0, 0.05, 0.008)], [0.043, 0.046], [0, 5, 8, 14][detail])


## Something held upright in a fist: where its foot goes.
static func held(wrist: Vector3, reach: Vector3, palm: Vector3, radius: float, tall: float) -> Vector3:
	return wrist + reach.normalized() * 0.074 + palm.normalized() * (radius + 0.012) - Vector3(0, tall * 0.5, 0)
