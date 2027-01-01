// SPDX-License-Identifier: GPL-3.0-or-later
// What one tyre leaves in clay or snow, drawn into the map of TyreLines:
// R: pressed in, G: crumbs heaped along the edges, B: smeared by a slide.
// UV: metres from the middle of the tyre, and metres it has rolled.
// COLOR: how deep, how much it slid, how well it prints, half its width x 2.
shader_type canvas_item;
render_mode unshaded, blend_mix;

const float LUG = 0.115; // m from one lug to the next

float hash(vec2 at) {
	return fract(sin(dot(at, vec2(127.1, 311.7))) * 43758.5453);
}

float bumpy(vec2 at) {
	vec2 cell = floor(at);
	vec2 f = at - cell;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + 1.0), f.x), f.y);
}

void fragment() {
	float deep = COLOR.r;
	float slid = COLOR.g;
	float half_width = COLOR.a * 0.5;
	float off = abs(UV.x);
	float side = UV.x < 0.0 ? 17.0 : 53.0;
	// Clay breaks off along the edge; it's never a ruled line.
	float ragged = (bumpy(vec2(side, UV.y * 7.0)) - 0.5) * 0.035 + (bumpy(vec2(side + 9.0, UV.y * 1.3)) - 0.5) * 0.03;
	float inside = smoothstep(0.014, -0.014, off - half_width - ragged * 0.6);
	// Lugs slant back from the middle, each side half a step on from the other.
	float turn = UV.y / LUG + off * 5.0 + (UV.x < 0.0 ? 0.5 : 0.0);
	float lug = smoothstep(0.12, 0.3, abs(fract(turn) - 0.5)) * smoothstep(0.004, 0.016, off);
	float print = mix(mix(0.45, 1.0, lug), 0.85, slid);
	// It doesn't take everywhere.
	float taken = mix(0.55, 1.0, smoothstep(0.25, 0.6, bumpy(vec2(side * 3.0, UV.y * 0.9))));
	float heap = smoothstep(half_width - 0.01, half_width + 0.03, off + ragged) * smoothstep(half_width + 0.13 + 0.05 * slid, half_width + 0.05, off + ragged * 1.5);
	heap *= mix(0.35, 1.0, bumpy(vec2(UV.x * 34.0, UV.y * 26.0))) * smoothstep(0.2, 0.6, bumpy(vec2(side + 31.0, UV.y * 2.1)) + slid * 0.3);
	COLOR = vec4(inside * print * deep * taken, heap * deep, slid * inside, COLOR.b * max(inside, heap * 0.9));
}
