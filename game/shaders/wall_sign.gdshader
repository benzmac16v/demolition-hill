// SPDX-License-Identifier: GPL-3.0-or-later
// A sponsor sign painted on concrete, or printed on the gantry banner: one
// row of the sign sheet, picked per instance, chipped and mud-spattered.
// INSTANCE_CUSTOM: x = row, y = wear (0 new, 1 nearly gone), z = seed.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rows = 8.0;

varying flat vec3 sign_data;

void vertex() {
	sign_data = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	// Inset a hair so mipmaps don't bleed in the neighbouring row.
	vec2 uv = vec2(UV.x, (sign_data.x + mix(0.01, 0.99, UV.y)) / rows);
	vec3 paint = texture(signs, uv).rgb;
	vec2 at = vec2(UV.x * 6.4, UV.y) + sign_data.z * 7.3;
	float coarse = texture(macro_noise, at * 0.13).r;
	float fine = texture(macro_noise, at * 0.9).r;
	// Paint flakes off in patches, more toward the bumper-height rub.
	float chips = coarse * 0.55 + fine * 0.45 + sign_data.y * (0.12 + 0.16 * UV.y);
	float gone = smoothstep(0.62, 0.68, chips) * step(0.01, sign_data.y);
	vec3 bare = texture(concrete, at * 0.5).rgb * vec3(0.78, 0.77, 0.74);
	vec3 albedo = mix(paint * mix(0.75, 1.0, fine), bare, gone);
	// Mud thrown up from the track.
	float mud = smoothstep(1.25, 0.75, (1.0 - UV.y) + (1.0 - sign_data.y) * 0.8 + coarse * 0.9);
	albedo = mix(albedo, vec3(0.13, 0.075, 0.045), mud * 0.85);
	ALBEDO = albedo;
	ROUGHNESS = mix(0.62, 0.95, max(gone, mud));
}
