// SPDX-License-Identifier: GPL-3.0-or-later
// The line every tyre has left on the track (TyreLines): finer than the ruts
// the physics digs, which it lies on top of.

// R: pressed in, G: crumbs along the edges, B: smeared by a slide.
uniform sampler2D tyre_lines : hint_default_black, filter_linear, repeat_enable;
// The same at a quarter of the size.
uniform sampler2D tyre_lines_far : hint_default_black, filter_linear, repeat_enable;
// Metres its deepest line goes down, and its crumbs stand up.
uniform float line_depth = 0.05;
uniform float line_heap = 0.026;

// `at`: metres across and along the lap.
float line_height(vec2 at, vec2 track_size) {
	vec2 line = textureLod(tyre_lines, at / track_size, 0.0).rg;
	return line.g * line_heap - line.r * line_depth;
}

// What's seen over a whole pixel, which reaches `ax` and `ay` metres.
vec3 lines_in(vec2 at, vec2 ax, vec2 ay, vec2 track_size) {
	vec2 longer = dot(ax, ax) > dot(ay, ay) ? ax : ay;
	float narrow = min(length(ax), length(ay));
	float reach = min(length(longer), 1.6);
	longer = normalize(longer + vec2(1e-6)) * reach;
	float far = smoothstep(0.02, 0.06, max(narrow, reach * 0.25));
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 uv = (at + longer * (float(i) - 1.5) * 0.25) / track_size;
		vec3 here = far < 1.0 ? textureLod(tyre_lines, uv, 0.0).rgb : vec3(0.0);
		sum += far > 0.0 ? mix(here, textureLod(tyre_lines_far, uv, 0.0).rgb, far) : here;
	}
	return sum * 0.25;
}

// Which way its edges lean: metres it rises per metre across and along.
vec2 line_slope(vec2 at, vec2 track_size) {
	const float STEP = 0.02;
	return vec2(line_height(at + vec2(STEP, 0.0), track_size) - line_height(at - vec2(STEP, 0.0), track_size),
		line_height(at + vec2(0.0, STEP), track_size) - line_height(at - vec2(0.0, STEP), track_size)) / (2.0 * STEP);
}
