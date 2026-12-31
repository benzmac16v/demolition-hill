// SPDX-License-Identifier: GPL-3.0-or-later
// Paint on the photoreal trial's parked cars: INSTANCE_CUSTOM is its colour.
// COLOR as in surface.gdshader (r = light that gets there, b = dirt).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

varying flat vec3 paint;
varying vec3 at;
varying float up;

void vertex() {
	paint = INSTANCE_CUSTOM.rgb;
	at = VERTEX + vec3(INSTANCE_CUSTOM.a * 9.0);
	up = NORMAL.y;
}

void fragment() {
	float noise = texture(macro_noise, at.zy * vec2(0.35, 0.5) + at.x * 0.3).r;
	// They came down a dirt road: thick along the sills, a film on top.
	float dust = smoothstep(0.35, 0.95, COLOR.b * 0.9 + noise * 0.5) * 0.7 + 0.07 * noise + 0.06 * max(up, 0.0) * noise;
	ALBEDO = mix(paint, vec3(0.3, 0.2, 0.13), dust) * mix(1.0, 0.75, dh_wet);
	METALLIC = 0.0;
	ROUGHNESS = mix(0.32, 0.9, dust) * mix(1.0, 0.6, dh_wet);
	CLEARCOAT = 1.0 - dust;
	CLEARCOAT_ROUGHNESS = 0.08 + dust * 0.4;
	AO = mix(0.25, 1.0, COLOR.r);
	AO_LIGHT_AFFECT = 0.2;
}
