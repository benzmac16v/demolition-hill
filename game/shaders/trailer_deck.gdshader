// SPDX-License-Identifier: GPL-3.0-or-later
// Trailer deck and ramp: photographed steel plate or planks in local space,
// with the clay a night of cars has carried aboard. Mud lies thickest in two
// wheel tracks and is worn through on whatever stands proud.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orh_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float texture_scale = 0.9;
uniform float metal = 0.75;
uniform float mud_amount = 1.0;

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	vec3 n = abs(local_normal);
	float top = step(0.7, n.y);
	vec3 right = n.x > 0.7 ? vec3(0.0, 0.0, -sign(local_normal.x)) : vec3(1.0, 0.0, 0.0);
	vec3 up = top > 0.5 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	vec2 uv = vec2(dot(local_pos, right), -dot(local_pos, up)) * texture_scale;
	vec3 albedo = texture(albedo_tex, uv).rgb;
	vec4 orh = texture(orh_tex, uv);
	float broad = texture(macro_noise, local_pos.xz * 0.09 + 0.2).r;
	float fine = texture(macro_noise, local_pos.xz * vec2(0.9, 0.45) + 0.6).r;

	float rust = smoothstep(0.5, 0.68, broad * 0.6 + fine * 0.4) * metal;
	albedo = mix(albedo, texture(rust_albedo, uv * 1.3).rgb * 0.75, rust * 0.6);

	float track = exp(-pow((abs(local_pos.x) - 0.78) / 0.24, 2.0));
	float lie = track * 0.75 + broad * 0.45 + (fine - 0.5) * 0.9 - orh.b * 0.28;
	float mud = smoothstep(0.42, 0.72, lie) * mix(0.35, 1.0, top) * mud_amount;
	float tread = 0.8 + 0.2 * smoothstep(0.35, 0.6, abs(fract(local_pos.z * 9.0 + abs(local_pos.x) * 3.0) - 0.5) * 2.0) * track;
	albedo = mix(albedo, texture(mud_albedo, uv * 0.6).rgb * 0.8 * tread, mud * 0.93);

	ALBEDO = albedo;
	METALLIC = metal * (1.0 - rust * 0.7) * (1.0 - mud);
	ROUGHNESS = mix(mix(orh.g, 0.85, rust * 0.7), 0.62, mud);
	AO = orh.r;
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 bump = (texture(normal_tex, uv).rg * 2.0 - 1.0) * mix(1.0, 0.35, mud);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(local_normal + right * bump.x + up * bump.y, 0.0)).xyz);
}
