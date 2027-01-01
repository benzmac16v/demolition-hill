// SPDX-License-Identifier: GPL-3.0-or-later
// Woven wire for the photoreal trial's catch fence. The texture holds the
// wire's roundness and depth (scripts/photoreal/pack-fair-textures.py).
shader_type spatial;
render_mode cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;

// rg = lean, b = depth in the weave, a = wire.
uniform sampler2D weave : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

#include "res://shaders/include/weather.gdshaderinc"

// The most of a pixel that wire covers once it's too fine to see: 3.6 mm of it
// every 53 mm, both ways.
const float COVERED = 0.18;

void fragment() {
	vec4 wire = texture(weave, UV);
	// How far the weave has blurred into one grey. What's left of it is flat, and
	// would mirror the sun as a sheet of metal; round wires scatter it instead,
	// and most of each faces away or shades its neighbour.
	vec2 wide = fwidth(UV) * 88.0;  // pixels' width in wires
	float blurred = smoothstep(0.5, 2.0, max(wide.x, wide.y));
	// UV is in tiles of 32 cm.
	float age = texture(macro_noise, UV * 0.07).r;
	float spot = texture(macro_noise, UV * vec2(0.9, 0.5) + 0.4).r;
	float rust = smoothstep(0.66, 0.86, age * 0.6 + spot * 0.5) * 0.8;
	ALBEDO = mix(vec3(0.5, 0.51, 0.52), vec3(0.2, 0.1, 0.055), rust) * mix(0.45, 1.0, wire.b);
	METALLIC = mix(0.75, 0.1, rust);
	ROUGHNESS = mix(0.42, 0.85, rust);
	ALBEDO *= mix(1.0, 0.42, blurred);
	METALLIC *= 1.0 - blurred;
	ROUGHNESS = mix(ROUGHNESS, 1.0, blurred);
	SPECULAR = mix(0.5, 0.1, blurred);
	NORMAL_MAP = vec3(wire.rg, 1.0);
	// Clods stuck in the weave, thick along the wall and rare higher up.
	vec2 at = UV * 0.32;
	float clot = texture(macro_noise, at * vec2(0.9, 1.3)).r * 0.5 + texture(macro_noise, at * vec2(5.1, 6.3) + 0.2).r * 0.5;
	float stuck = smoothstep(0.03, 0.09, clot - mix(0.5, 0.95, smoothstep(0.0, 0.3, at.y)) + (wire.b - 0.5) * 0.12 * wire.a);
	ALBEDO = mix(ALBEDO, mix(vec3(0.2, 0.145, 0.1), vec3(0.13, 0.08, 0.05), dh_wet), stuck);
	METALLIC *= 1.0 - stuck;
	ROUGHNESS = mix(ROUGHNESS, 0.95, stuck);
	// Blended, not cut out: far off a pixel holds several wires, and the
	// mipmaps know how much of it they cover.
	ALPHA = max(min(wire.a, mix(1.0, COVERED, blurred)), stuck * 0.9);
}
