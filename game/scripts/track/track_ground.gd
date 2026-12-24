# SPDX-License-Identifier: GPL-3.0-or-later
# Tells the physics where the grip is: the same packed groove, loose cushion
# and damp patches that shaders/track_dirt.gdshader draws, or the ice in
# track_snow.gdshader. Rain spreads the damp patches and wets what's between
# them (see SurfaceMaterials.soak). Keep the numbers here in step with those shaders.
class_name TrackGround
extends RefCounted

const DAMP_COLUMNS := 36  # half a metre each
const DAMP_ROWS := 256  # about 1.6 m each; more on long laps
# From the shader, as fractions of the groove's width.
const GROOVE_PACKED := 0.55
const GROOVE_LOOSE := 1.05


static func build(track: RaceTrack) -> DHGroundMap:
	var width := track.track_width
	var ground := DHGroundMap.new()
	ground.set_path(track.path)
	if track.paving == RaceTrack.Paving.PAVED:
		ground.set_kind(DHGroundMap.PAVED)
		if track.is_raining():
			ground.set_damp_map(damp_map(width, track.lap_length(), SurfaceMaterials.RAIN_PATCHES, 0.75, false), DAMP_COLUMNS)
		return ground
	if track.paving == RaceTrack.Paving.SNOW:
		ground.set_kind(DHGroundMap.SNOW)  # the damp patches have frozen
	var groove := track.groove()
	ground.set_groove(
		(groove.x - 0.5) * width,
		GROOVE_PACKED * groove.y * width,
		(GROOVE_LOOSE - GROOVE_PACKED) * groove.y * width,
	)
	if track.is_raining() and track.paving == RaceTrack.Paving.DIRT:
		ground.set_damp_map(damp_map(width, track.lap_length(), SurfaceMaterials.RAIN_PATCHES, 0.55), DAMP_COLUMNS)
	else:
		ground.set_damp_map(damp_map(width, track.lap_length()), DAMP_COLUMNS)
	return ground


## How wet the ground is, 0-1, inner wall to outer for each step along the
## lap. `patches`: from where to where in the noise the wet patches fade in;
## `least`: how wet it is between them.
static func damp_map(width: float, lap: float, patches := SurfaceMaterials.DAMP_PATCHES, least := 0.0, cushioned := true) -> PackedFloat32Array:
	var noise := SurfaceMaterials.macro_noise_image()
	var map := PackedFloat32Array()
	var rows := maxi(DAMP_ROWS, int(lap / 2.5))
	map.resize(DAMP_COLUMNS * rows)
	for row in rows:
		var along := (row + 0.5) / rows * lap
		for column in DAMP_COLUMNS:
			var u := (column + 0.5) / DAMP_COLUMNS
			var patchy := _sample(noise, Vector2(u * width * 0.035, along * 0.012) + Vector2.ONE * 0.21)
			var cushion := smoothstep(0.82, 0.98, u) + (1.0 - smoothstep(0.0, 0.06, u)) * 0.6
			var wet := smoothstep(patches.x, patches.y, patchy) * (1.0 - cushion if cushioned else 1.0)
			map[row * DAMP_COLUMNS + column] = maxf(wet, least)
	return map


## Repeating bilinear lookup, like the shader's sampler.
static func _sample(image: Image, uv: Vector2) -> float:
	var size := image.get_size()
	var at := uv * Vector2(size) - Vector2.ONE * 0.5
	var cell := Vector2i(at.floor())
	var f := at - at.floor()
	var value := func(x: int, y: int) -> float:
		return image.get_pixel(posmod(cell.x + x, size.x), posmod(cell.y + y, size.y)).r
	return lerpf(lerpf(value.call(0, 0), value.call(1, 0), f.x), lerpf(value.call(0, 1), value.call(1, 1), f.x), f.y)
