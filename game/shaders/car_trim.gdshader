// SPDX-License-Identifier: GPL-3.0-or-later
// Rubber, plastic and black metal for CarParts, in the vertex colour.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// 0-1, see Car.coat().
instance uniform float snow = 0.0;

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	twist_body(VERTEX, NORMAL, body_twist);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (snow > 0.0) {
		vec3 n = abs(local_normal);
		vec2 at = n.x > n.y && n.x > n.z ? local_pos.zy : (n.y > n.z ? local_pos.xz : local_pos.xy);
		float lumps = texture(macro_noise, at * 1.7).r * 0.5 + texture(macro_noise, at * 7.0).r * 0.5;
		float thick = caked_snow(snow, 0.55 + 0.3 * local_normal.y, lumps);
		float snowed = smoothstep(0.42, 0.5, thick);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowed);
	}
}
