// SPDX-License-Identifier: GPL-3.0-or-later
// A monster truck's chassis, axles and engine: powder coat in the vertex
// colour, or bare metal where COLOR.a is 0. Mud gathers low down.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform float dirt_amount = 0.3;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec3 normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float mud_coat = mud_in(dirt_amount);
	float coarse = texture(macro_noise, at.zy * 0.9 + at.x * 0.37).r;
	float fine = texture(macro_noise, at.zx * 4.3 + at.y * 2.1).r;
	float bare = 1.0 - COLOR.a;
	float mud = smoothstep(0.55, 0.85, coarse * 0.55 + fine * 0.45 + mud_coat * 0.35 - 0.12 * bare) * mud_coat;
	ALBEDO = mix(COLOR.rgb, vec3(0.115, 0.074, 0.045), mud);
	METALLIC = bare * (1.0 - mud);
	ROUGHNESS = mix(mix(0.36 + 0.12 * fine, 0.20 + 0.16 * fine, bare), 0.95, mud);
	float snow = snow_in(dirt_amount);
	if (snow > 0.0) {
		float thick = caked_snow(snow, 0.5 + 0.35 * normal.y, coarse);
		float snowed = smoothstep(0.42, 0.5, thick);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		METALLIC *= 1.0 - snowed;
	}
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normal);
}
