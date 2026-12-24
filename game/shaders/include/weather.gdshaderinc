// SPDX-License-Identifier: GPL-3.0-or-later
// What rain does to anything outdoors.

// 0 dry, 1 raining. Set by FairDressing for each round.
global uniform float dh_wet;

// Rings spreading from drops on standing water: how far to lean a tangent
// space normal (add to NORMAL_MAP's xy). `at` is in metres.
vec2 rain_rings(vec2 at) {
	vec2 lean = vec2(0.0);
	for (int layer = 0; layer < 2; layer++) {
		vec2 p = at * (3.1 + float(layer) * 1.3) + float(layer) * 7.7;
		vec2 cell = floor(p);
		vec3 h = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9)))) * 43758.5);
		float age = fract(TIME * 1.7 + h.z);
		vec2 off = fract(p) - 0.3 - h.xy * 0.4;
		float r = length(off);
		float ring = sin((r - age * 0.45) * 55.0) * smoothstep(0.09, 0.0, abs(r - age * 0.45)) * (1.0 - age);
		lean += off / max(r, 0.01) * ring * 0.16;
	}
	return lean;
}
