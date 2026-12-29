// SPDX-License-Identifier: GPL-3.0-or-later
// Hills round the fairground: a patchwork of fields with hedges between
// them, seen from a few hundred metres off, or the same under snow.
shader_type spatial;
render_mode diffuse_burley, specular_disabled, fog_disabled;

uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float snow = 0.0;
// Its own haze, like leaves_far.gdshader.
uniform vec3 haze_color : source_color = vec3(0.5);
uniform float haze = 0.0007;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at = world_pos.xz;
	float broad = texture(macro_noise, at * 0.0011).r;
	float fine = texture(macro_noise, at * 0.012).r;
	// Fields of uneven size, none of them quite square.
	vec2 bent = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * at + (vec2(broad, texture(macro_noise, at * 0.0013 + 0.4).r) - 0.5) * 130.0;
	vec2 scaled = bent / vec2(165.0, 105.0);
	scaled.x += hash(vec2(floor(scaled.y), 3.0)) * 0.8;
	vec2 cell = floor(scaled);
	vec2 edge = min(fract(scaled), 1.0 - fract(scaled)) * vec2(165.0, 105.0);
	float pick = hash(cell);
	vec3 meadow = mix(vec3(0.06, 0.1, 0.025), vec3(0.11, 0.15, 0.04), hash(cell + 7.0));
	vec3 grain = mix(vec3(0.3, 0.23, 0.1), vec3(0.24, 0.2, 0.09), hash(cell + 11.0));
	vec3 soil = vec3(0.13, 0.085, 0.05);
	vec3 field = pick < 0.55 ? meadow : (pick < 0.86 ? grain : soil);
	// Drilled in rows, which only shows as faint streaks from here.
	float across = hash(cell + 5.0) > 0.5 ? bent.x : bent.y;
	field *= 0.88 + 0.24 * texture(macro_noise, vec2(across * 0.05, 0.3)).r;
	field *= mix(0.75, 1.25, fine);
	field = mix(field, vec3(0.8, 0.83, 0.88) * mix(0.82, 1.0, broad) * (pick < 0.55 ? 1.0 : 0.93), snow);
	float width = fwidth(edge.x) + fwidth(edge.y);
	float hedge = 1.0 - smoothstep(2.0, 4.0 + width, min(edge.x, edge.y) + (fine - 0.5) * 4.0);
	ALBEDO = mix(field, vec3(0.025, 0.04, 0.014), hedge * mix(0.85, 0.5, snow));
	ROUGHNESS = 1.0;
	float hazy = 1.0 - exp(-haze * length(VERTEX));
	ALBEDO *= 1.0 - hazy;
	EMISSION = haze_color * hazy;
}
