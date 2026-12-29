// SPDX-License-Identifier: GPL-3.0-or-later
// The ruts the tires have dug, as the physics has them (TrackRuts hands the
// map over): what's drawn is what's driven on.

// Metres below the track as built; negative where it's heaped up.
uniform sampler2D rut_map : hint_default_black, filter_linear, repeat_enable;
// Laid out along the lap, or from above over this area (x, z, width, length).
uniform bool ruts_from_above = false;
uniform vec4 rut_area = vec4(0.0, 0.0, 1.0, 1.0);

const float RUT_STEP = 0.07; // m to each side, for the slope
const float DEEPEST = 0.13; // m
const float HIGHEST = 0.05; // m, a heap

struct Ground {
	float depth; // m
	vec2 slope; // m it rises per metre along the tangent and the binormal
};

float rut_depth(vec2 at, vec2 track_size) {
	return textureLod(rut_map, ruts_from_above ? (at - rut_area.xy) / rut_area.zw : at / track_size, 0.0).r;
}

// How deep it is and which way it leans, seen from `view` (tangent, binormal,
// normal; m): what's down in a rut shows further over than its rim. `at`:
// metres across and along the lap, or x and z from above. `right` and `back`:
// the tangent and binormal along the ground, in those coordinates.
Ground look_into_ruts(inout vec2 at, vec2 right, vec2 back, vec3 view, vec2 track_size, float close) {
	vec2 lean = (right * view.x + back * view.y) / max(view.z, 0.22);
	// Two steps down along the line of sight find the floor well enough.
	vec2 from = at;
	at = from - lean * rut_depth(from, track_size) * close;
	at = from - lean * rut_depth(at, track_size) * close;
	Ground g;
	g.depth = rut_depth(at, track_size);
	g.slope = vec2(rut_depth(at - right * RUT_STEP, track_size) - rut_depth(at + right * RUT_STEP, track_size),
		rut_depth(at - back * RUT_STEP, track_size) - rut_depth(at + back * RUT_STEP, track_size)) / (2.0 * RUT_STEP);
	return g;
}
