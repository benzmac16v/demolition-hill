// SPDX-License-Identifier: GPL-3.0-or-later
// The windows of parked cars and, with SERVICE, of the trucks on the infield.
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/photoreal/parked_swap.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float snow = 0.0;

varying flat float seed;
varying vec3 at;
varying vec3 world_pos;
varying vec3 world_up;

void vertex() {
	seed = INSTANCE_CUSTOM.a;
	at = VERTEX;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_up = normalize(mat3(MODEL_MATRIX) * NORMAL);
	if (hidden(MODEL_MATRIX, MAIN_CAM_INV_VIEW_MATRIX[3].xyz)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 up = normalize(world_up);
	float broad = texture(macro_noise, at.zy * 0.5 + at.x * 0.4 + seed * 7.0).r;
	float fine = texture(macro_noise, at.zy * 2.9 + at.x * 1.7).r;
	float film = (0.03 + 0.07 * smoothstep(0.3, 0.75, broad * 0.6 + fine * 0.4) + 0.12 * smoothstep(1.12, 0.94, at.y)) * mix(0.4, 1.0, fract(seed * 17.0)) * mix(1.0, 0.2, dh_wet);
	// The wipers' sweep is clean.
	bool screen = at.z < 0.0 && up.y > 0.25;
	float swept = screen ? smoothstep(0.62, 0.56, distance(at.xy * vec2(1.0, 1.5), vec2(at.x < 0.05 ? -0.35 : 0.35, 1.33))) : 0.0;
#ifdef SERVICE
	// Out on the track every weekend: dust in streaks, and nobody washes it.
	float run = texture(macro_noise, vec2((at.x + at.z) * 2.3, at.y * 0.25) + seed).r;
	film = (0.2 + 0.4 * smoothstep(0.3, 0.7, broad * 0.5 + run * 0.5) + 0.25 * smoothstep(0.62, 0.7, texture(macro_noise, at.zy * 9.0 + at.x * 7.0).r)) * mix(1.0, 0.35, dh_wet);
#endif
	film *= 1.0 - 0.8 * swept;
	float lying = snow * smoothstep(0.3, 0.55, up.y + (broad - 0.5) * 0.4);
	vec3 albedo = mix(vec3(0.3, 0.215, 0.145), vec3(0.78, 0.8, 0.83), lying);
	float glancing = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	// What's mirrored has to cover what's behind it.
	float mirrored = 0.04 + 0.96 * glancing;
	float cover = max(film, lying);
	ALBEDO = albedo * cover / (cover + 0.5);
	SPECULAR = 0.5;
	METALLIC = 0.0;
	ROUGHNESS = mix(0.04, 0.7, cover);
	ALPHA = clamp(0.5 + cover + mirrored * 0.6, 0.0, 1.0);
	EMISSION = spilled(ALBEDO, up, world_pos, 0.4);
}
