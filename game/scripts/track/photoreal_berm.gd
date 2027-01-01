# SPDX-License-Identifier: GPL-3.0-or-later
# Loose clay that passing cars have thrown up against the foot of a wall, for
# the photoreal trial: heaped here, scraped nearly bare there, slumped into
# tongues and full of clods. Nothing to hit, so it stays low and soft enough
# that nobody expects to (TrackDetails has the plain one).
class_name PhotorealBerm
extends RefCounted

const STEP := 0.25  # metres along the lap
## Across it, from the wall to where it runs out.
const ACROSS: Array[float] = [0.0, 0.05, 0.11, 0.18, 0.26, 0.35, 0.45, 0.56, 0.68, 0.81, 1.0]
## However it's heaped, no higher than this above the track.
const HIGHEST := 0.27

var _high: float
var _wide: float
var _broad := _noise(3, 0.09, 3)
var _heaps := _noise(11, 0.42, 2)
var _lumps := _noise(5, 1.7, 2)
var _clods := _noise(7, 5.5, 2)


func _init(high: float, wide: float) -> void:
	_high = high
	_wide = wide


static func _noise(seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	return noise


## How far it reaches from the wall's foot at `foot` (x, z), in metres.
func reach(foot: Vector2) -> float:
	return _wide * clampf(0.72 + 0.85 * _broad.get_noise_2d(foot.y + 90.0, foot.x) + 0.22 * _lumps.get_noise_2d(foot.x * 0.5, foot.y * 0.5), 0.35, 1.25)


## How high it lies at `at`, `away` metres from the wall's foot at `foot`.
func rise(foot: Vector2, at: Vector2, away: float) -> float:
	var t := away / reach(foot)
	if t >= 1.0:
		return 0.0
	var heaped := clampf(0.55 + 1.1 * _broad.get_noise_2d(foot.x, foot.y) + 0.9 * _heaps.get_noise_2d(foot.x, foot.y), 0.1, 1.3)
	# As steep as loose clay lies where it's heaped, then long and thin.
	var slope := 0.74 * pow(1.0 - t, 3.2) + 0.26 * pow(1.0 - t, 1.2)
	var loose := smoothstep(0.0, 0.3, 1.0 - t)
	var lumpy := 0.075 * _lumps.get_noise_2d(at.x, at.y) + 0.06 * maxf(0.0, _clods.get_noise_2d(at.x, at.y))
	return clampf(_high * heaped * slope + lumpy * loose, 0.0, HIGHEST)


## `wall` is its lateral place, `inward` the way from it to the racing surface.
func mesh(track: RaceTrack, wall: float, inward: float) -> ArrayMesh:
	var length := track.lap_length()
	var steps := int(length / STEP)
	var columns := ACROSS.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i in steps + 1:
		var f := float(i % steps) / steps
		var from := track.point_at(length * f, wall)
		var foot := Vector2(from.x, from.z)
		var wide := reach(foot)
		var to := track.point_at(length * f, wall + inward * wide)
		for t in ACROSS:
			var at := from.lerp(to, t)
			at.y += rise(foot, Vector2(at.x, at.z), t * wide) + (0.012 if t < 1.0 else 0.003)
			st.set_uv(Vector2((wall + inward * t * wide) / track.track_width + 0.5, float(i) / steps))
			st.add_vertex(at)
	for i in steps:
		if not track.has_wall(length * (i + 0.5) / steps, signf(wall)):
			continue
		for k in columns - 1:
			var a := i * columns + k
			var b := a + columns
			for index: int in ([a, b, a + 1, a + 1, b, b + 1] if inward > 0.0 else [a, a + 1, b, a + 1, b + 1, b]):
				st.add_index(index)
	st.generate_normals()
	st.generate_tangents()
	return st.commit()
