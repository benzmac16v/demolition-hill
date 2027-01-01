// SPDX-License-Identifier: GPL-3.0-or-later
// Old bumper chrome for CarParts: clouded, pitted with rust and dirty along
// the bottom. Vertex colour is the metal's; near-black parts are rubber.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform float seed = 0.0;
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
	vec3 n = abs(local_normal);
	vec2 at = n.x > n.y && n.x > n.z ? local_pos.zy : (n.y > n.z ? local_pos.xz : local_pos.xy);
	float cloud = texture(macro_noise, at * 0.8 + seed).r;
	float fine = texture(macro_noise, at * 11.0 - seed).r;
	float metal = smoothstep(0.06, 0.2, COLOR.g);
	// Pits come in patches, thickest where the plating has clouded.
	float pits = smoothstep(0.645, 0.76, fine * 0.62 + cloud * 0.45) * metal;
	float bloom = smoothstep(0.52, 0.72, fine * 0.62 + cloud * 0.45) * metal;
	vec3 rust = mix(vec3(0.15, 0.06, 0.025), vec3(0.3, 0.13, 0.05), fine);
	ALBEDO = mix(COLOR.rgb * mix(1.0, 0.72, bloom), rust, pits);
	ROUGHNESS = mix(mix(0.8, 0.25 + 0.2 * cloud + 0.16 * bloom, metal), 0.9, pits);
	METALLIC = metal * (1.0 - pits);
	if (snow > 0.0) {
		float thick = caked_snow(snow, 0.45 + 0.3 * max(local_normal.y, 0.0) + 0.4 * max(-local_normal.y, 0.0), cloud * 0.5 + fine * 0.5);
		float snowed = smoothstep(0.42, 0.5, thick);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowed);
		METALLIC *= 1.0 - snowed;
	}
}
