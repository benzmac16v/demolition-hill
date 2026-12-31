// SPDX-License-Identifier: GPL-3.0-or-later
// Wheel tracks worn into the grass behind the fence. UV.x is across them, -1
// to 1, UV.y metres along; COLOR.r fades the ends.
shader_type spatial;
render_mode depth_draw_never, diffuse_burley;

#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Toward the eye a little, or far off it flickers against the ground.
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
	VERTEX += eye * 0.002;
}

void fragment() {
	vec2 at = world_pos.xz;
	float broad = texture(macro_noise, at * 0.06).r;
	float fine = texture(macro_noise, at * 0.7).r;
	float wander = (broad - 0.5) * 0.35;
	float rut = exp(-pow((abs(UV.x + wander) - 0.45) / 0.17, 2.0));
	float worn = rut * smoothstep(0.25, 0.6, broad * 0.6 + fine * 0.5) + 0.35 * smoothstep(1.0, 0.3, abs(UV.x)) * smoothstep(0.45, 0.7, fine);
	vec3 dirt = texture(soil, at * 0.4).rgb;
	dirt = mix(vec3(dot(dirt, vec3(0.33))), dirt, 0.55);
	ALBEDO = dirt * mix(1.35, 0.8, rut) * mix(1.0, 0.55, dh_wet);
	ROUGHNESS = mix(0.95, 0.4, dh_wet * rut);
	SPECULAR = 0.25;
	ALPHA = clamp(worn * COLOR.r * 0.85, 0.0, 1.0);
}
