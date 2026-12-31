// SPDX-License-Identifier: GPL-3.0-or-later
// Snow lying on things in the photoreal trial: on walls, booths and roofs. The
// mesh is a plain cap; here it gets uneven, by where it is in the world, so a
// thousand copies of one piece make one long drift without seams.
//
// UV.y: how much a corner may move, 0 where the cap meets what it lies on.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(1.0);
// Metres it's higher or lower here and there.
uniform float uneven = 0.09;

varying vec3 world_pos;
varying vec3 world_normal;

float lumps(vec2 at) {
	return (textureLod(macro_noise, at * 0.05, 0.0).r - 0.5) * 1.3 + (textureLod(macro_noise, at * 0.31 + 0.3, 0.0).r - 0.5) * 0.7;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	float up = lumps(world_pos.xz) * uneven * UV.y;
	world_pos.y += up;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world_pos, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec2 at = world_pos.xz + vec2(world_pos.y * 0.7);
	// Two sizes of it at odd angles, or a long roof shows the scan repeating.
	vec2 other = vec2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8) / 4.7;
	float which = smoothstep(0.42, 0.58, texture(macro_noise, at * 0.043).r);
	vec4 seen = mix(texture(surface, at / 2.6), texture(surface, other), which);
	vec3 bumps = mix(texture(detail, at / 2.6), texture(detail, other), which).rgb;
	float here = lumps(world_pos.xz);
	vec2 slope = vec2(lumps(world_pos.xz + vec2(0.15, 0.0)) - here, lumps(world_pos.xz + vec2(0.0, 0.15)) - here) / 0.15 * uneven;
	slope += vec2(-(bumps.x * 2.0 - 1.0), bumps.y * 2.0 - 1.0) * 0.5;
	n = normalize(n - vec3(slope.x, 0.0, slope.y) * max(n.y, 0.0));
	ALBEDO = mix(vec3(dot(seen.rgb, vec3(0.3, 0.6, 0.1))), seen.rgb, 0.5) * tint;
	ROUGHNESS = 0.88;
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
