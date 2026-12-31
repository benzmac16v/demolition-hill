// SPDX-License-Identifier: GPL-3.0-or-later
// The hills of the photoreal ground trial: farmland.gdshader's patchwork of
// fields, with scanned turf and earth in them, rows, tractor lines and
// uneven growth.
shader_type spatial;
render_mode diffuse_burley, specular_disabled, fog_disabled;

#include "res://shaders/include/distance.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"

uniform sampler2D turf_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 turf_mean = vec3(0.106, 0.135, 0.027);
uniform vec3 worn_mean = vec3(0.131, 0.098, 0.038);
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 haze_color : source_color = vec3(0.5);
uniform float haze = 0.0007;
// 1 in December: all but the hedges and some stubble lies under it.
uniform float snow = 0.0;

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
	float finer = texture(macro_noise, at * 0.05 + 0.3).r;
	vec2 bent = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * at + (vec2(broad, texture(macro_noise, at * 0.0013 + 0.4).r) - 0.5) * 130.0;
	vec2 scaled = bent / vec2(165.0, 105.0);
	scaled.x += fract(floor(scaled.y) * 0.618034) * 0.8; // as in PhotoGround.hedge_at
	vec2 cell = floor(scaled);
	vec2 edge = min(fract(scaled), 1.0 - fract(scaled)) * vec2(165.0, 105.0);
	float pick = hash(cell);
	vec3 meadow = mix(vec3(0.075, 0.092, 0.03), vec3(0.125, 0.128, 0.05), hash(cell + 7.0));
	vec3 grain = mix(vec3(0.27, 0.205, 0.1), vec3(0.2, 0.17, 0.085), hash(cell + 11.0));
	vec3 soil = vec3(0.13, 0.09, 0.058);
	vec3 field = pick < 0.62 ? meadow : (pick < 0.88 ? grain : soil);
	// Next to the fairground it's the same grass.
	vec3 turf = texture(turf_surface, at / 3.1).rgb / turf_mean;
	vec3 worn = texture(worn_surface, at / 4.3).rgb / worn_mean;
	field *= mix(turf, worn, smoothstep(0.35, 0.65, pick + (finer - 0.5) * 0.6));
	float across = hash(cell + 5.0) > 0.5 ? bent.x : bent.y;
	field *= 0.82 + 0.36 * texture(macro_noise, vec2(across * 0.05, 0.3)).r;
	if (pick >= 0.62) {
		// Where the tractor goes, every 12 metres.
		float line = abs(fract(across / 12.0) - 0.5) * 12.0;
		float width = fwidth(line);
		field *= 1.0 - 0.35 * (1.0 - smoothstep(0.5, 0.8 + width, line)) * smoothstep(3.0, 0.5, width);
	}
	field *= mix(0.62, 1.38, fine) * mix(0.85, 1.15, finer);
	// Bleached on the tops, lush in the dips.
	field = mix(field, field * vec3(1.2, 1.04, 0.85), smoothstep(15.0, 80.0, world_pos.y) * 0.6);
	float wide = fwidth(edge.x) + fwidth(edge.y);
	float hedge = 1.0 - smoothstep(1.5, 3.5 + wide, min(edge.x, edge.y) + (fine - 0.5) * 7.0 + (finer - 0.5) * 4.0);
	ALBEDO = mix(field, vec3(0.028, 0.036, 0.014) * mix(0.6, 1.6, finer), hedge * 0.85);
	vec3 up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (snow > 0.0) {
		// Ploughed land and stubble show through in rows; the wind has swept the
		// tops, and the drifts are in the lee of the hedges.
		float rows = texture(macro_noise, vec2(across * 0.09, 0.7)).r;
		float shows = (pick < 0.62 ? 0.1 : 0.36) * smoothstep(0.25, 0.8, rows * 0.55 + finer * 0.35 + fine * 0.35);
		shows += smoothstep(0.55, 0.8, broad * 0.5 + fine * 0.5) * 0.2;
		vec3 white = vec3(0.62, 0.66, 0.72) * mix(0.86, 1.06, fine) * mix(0.93, 1.04, finer);
		vec3 bushes = mix(vec3(0.075, 0.066, 0.056), white, 0.14 + 0.35 * finer);
		ALBEDO = mix(mix(white, field * vec3(1.25, 1.0, 0.8), clamp(shows, 0.0, 0.7)), bushes, hedge * 0.9);
	}
	ROUGHNESS = 1.0;
	float hazy = 1.0 - exp(-haze * length(VERTEX));
	ALBEDO *= cloud_shade(macro_noise, at) * (1.0 - hazy);
	// Against the night sky a hill in moonlight is more than an outline.
	EMISSION = haze_color * hazy + spilled(ALBEDO, up, world_pos, 0.3) + ALBEDO * vec3(0.45, 0.6, 0.85) * (0.3 + 0.7 * up.y) * dh_spill.w * (1.0 - snow * 0.6);
}
