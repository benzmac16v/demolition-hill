// SPDX-License-Identifier: GPL-3.0-or-later
// Woven wire for the photoreal trial's catch fence. The texture holds the
// wire's roundness and depth (scripts/photoreal/pack-fair-textures.py).
shader_type spatial;
render_mode cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;

// rg = lean, b = depth in the weave, a = wire.
uniform sampler2D weave : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec4 wire = texture(weave, UV);
	// UV is in tiles of 32 cm.
	float age = texture(macro_noise, UV * 0.07).r;
	float spot = texture(macro_noise, UV * vec2(0.9, 0.5) + 0.4).r;
	float rust = smoothstep(0.66, 0.86, age * 0.6 + spot * 0.5) * 0.8;
	ALBEDO = mix(vec3(0.5, 0.51, 0.52), vec3(0.2, 0.1, 0.055), rust) * mix(0.45, 1.0, wire.b);
	METALLIC = mix(0.75, 0.1, rust);
	ROUGHNESS = mix(0.42, 0.85, rust);
	NORMAL_MAP = vec3(wire.rg, 1.0);
	// Blended, not cut out: far off a pixel holds several wires, and the
	// mipmaps know how much of it they cover.
	ALPHA = wire.a;
}
