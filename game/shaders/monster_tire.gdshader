// SPDX-License-Identifier: GPL-3.0-or-later
// A monster truck's wheel (MonsterLooks.wheel_mesh). COLOR.r: how far up the
// tread, 0 carcass to 1 worn top; COLOR.g: polished (1) or painted (0) metal;
// COLOR.a: 1 on the wheel, 0 on rubber.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 rim_color : source_color = vec3(0.3, 0.02, 0.02);
instance uniform float dirt_amount = 0.4;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float mud_coat = mud_in(dirt_amount);
	float around = atan(at.y, at.z) * 3.0;
	vec2 spot = vec2(around * length(at.yz), at.x);
	float coarse = texture(macro_noise, spot * 0.45).r;
	float fine = texture(macro_noise, spot * 3.1).r;
	vec3 mud = texture(mud_albedo, spot * 0.8).rgb * vec3(0.62, 0.55, 0.48);

	// Rubber: grey where the ground scrubs it, darker down in the grooves.
	vec3 rubber = mix(vec3(0.016), vec3(0.042, 0.040, 0.038), COLOR.r * (0.6 + 0.6 * fine));
	float rough = mix(0.72, 0.92, COLOR.r);
	// Clay packs in between the lugs and dusts the walls.
	float packed = smoothstep(0.35, 0.75, coarse * 0.7 + fine * 0.3 + mud_coat * 0.55 - COLOR.r * 0.42);
	float muddy = packed * clamp(mud_coat * 1.3, 0.0, 0.92);

	vec3 metal_color = mix(rim_color, vec3(0.78, 0.79, 0.80), COLOR.g);
	float wheel = step(0.5, COLOR.a);
	float splashed = smoothstep(0.5, 0.85, coarse * 0.5 + fine * 0.5 + mud_coat * 0.3) * mud_coat * 0.8;
	float over = mix(muddy, splashed, wheel);
	ALBEDO = mix(mix(rubber, metal_color, wheel), mud, over);
	METALLIC = wheel * COLOR.g * (1.0 - over);
	ROUGHNESS = mix(mix(rough, mix(0.32, 0.2 + 0.18 * fine, COLOR.g), wheel), 0.95, over);
	SPECULAR = mix(0.35, 0.5, wheel);
	float snow = snow_in(dirt_amount);
	if (snow > 0.0) {
		float thick = caked_snow(snow, 0.5 - COLOR.r * 0.3, coarse);
		float snowed = smoothstep(0.42, 0.5, thick);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		METALLIC *= 1.0 - snowed;
	}
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
