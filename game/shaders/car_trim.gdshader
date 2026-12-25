// SPDX-License-Identifier: GPL-3.0-or-later
// Rubber, plastic and black metal for CarParts, in the vertex colour.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);

void vertex() {
	twist_body(VERTEX, NORMAL, body_twist);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.8;
	SPECULAR = 0.25;
}
