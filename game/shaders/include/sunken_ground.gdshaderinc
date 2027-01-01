// SPDX-License-Identifier: GPL-3.0-or-later
// Ruts with depth in the infield: what the plan (PhotorealInfield) says wheels
// have pressed in is looked down into, as track_dirt_photo does on the clay,
// and its sides throw shade. Needs scanned_ground.gdshaderinc.

// Where the infield has been driven, walked and stood on: r how bare, g how deep
// wheels have sunk, b how long water stands. plan_box: its corner and one over
// its size; 0: there's none.
uniform sampler2D plan : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform vec4 plan_box = vec4(0.0);

const float RUT = 0.15;      // m to the bottom of the deepest
const float SQUEEZED = 0.11; // m of what came up beside it, if it were all there
const float GRAINS = 0.035;  // m of the scan's own relief
const float ABOVE = 0.03;    // m the highest of it stands over the turf

vec2 on_plan(vec2 at) {
	return (at - plan_box.xy) * plan_box.zw;
}

bool planned(vec2 at) {
	vec2 on = on_plan(at);
	return plan_box.z > 0.0 && all(greaterThan(on, vec2(0.0))) && all(lessThan(on, vec2(1.0)));
}

// How high the ground lies here in metres, ruts and what they squeezed up.
float pressed(vec2 at) {
	vec2 on = on_plan(at);
	float sunk = textureLod(plan, on, 0.0).g;
	return max(textureLod(plan, on, 1.8).g - sunk, 0.0) * SQUEEZED - sunk * RUT;
}

float lie_of(vec2 at, sampler2D scan, float tile, Patch place, float lod) {
	float bare = textureLod(plan, on_plan(at), 0.0).r;
	return pressed(at) + (soil_height(scan, at, tile, place, lod) - 0.8) * GRAINS * min(bare * 1.6, 1.0);
}

// Moves `at` to where a look along `view` (to the eye) meets the ground, and
// gives back how much of the sun is kept off there. `near` 0-1 fades it out.
float look_down(inout vec2 at, vec2 pixel, vec3 view, float near, sampler2D scan, float tile, Patch place, float lod) {
	const int STEPS = 14;
	const float DEEP = RUT + GRAINS + ABOVE;
	vec2 lean = view.xz / max(view.y, 0.16) * DEEP * near;
	vec2 from = at + lean * (ABOVE / DEEP);
	float jitter = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	float deep = 0.0;
	float last = 0.0;
	float over = 0.0;
	for (int i = 0; i <= STEPS; i++) {
		deep = clamp((float(i) + jitter * 0.5) / float(STEPS), 0.0, 1.0);
		float gap = (ABOVE - lie_of(from - lean * deep, scan, tile, place, lod)) / DEEP - deep;
		if (gap <= 0.0) {
			deep = mix(deep, last, clamp(gap / min(gap - over, -1e-4), 0.0, 1.0));
			break;
		}
		over = gap;
		last = deep;
	}
	at = from - lean * deep;
	if (sun_share <= 0.0 || sun_direction.y <= 0.02) {
		return 0.0;
	}
	float mine = lie_of(at, scan, tile, place, lod);
	vec2 to_sun = sun_direction.xz / max(sun_direction.y, 0.15);
	float covered = 0.0;
	for (int i = 1; i <= 5; i++) {
		float up = float(i * i) * 0.006;
		covered = max(covered, lie_of(at + to_sun * up, scan, tile, place, lod) - mine - up);
	}
	return smoothstep(0.002, 0.016, covered) * near * sun_share;
}

// How far the ground rises per metre.
vec2 pressed_slope(vec2 at) {
	const float STEP = 0.09;
	return vec2(pressed(at + vec2(STEP, 0.0)) - pressed(at - vec2(STEP, 0.0)), pressed(at + vec2(0.0, STEP)) - pressed(at - vec2(0.0, STEP))) / (STEP * 2.0);
}
