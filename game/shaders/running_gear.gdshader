// SPDX-License-Identifier: GPL-3.0-or-later
// Frame, engine, suspension and steering behind the panels: one mesh, one
// draw call. UV.x is the axle a part belongs to (0 none, 1 front, 2 rear)
// and UV2 how far it follows that axle's left and right wheel up and down,
// so arms swing and springs squash. UV.y = 1 turns with the front wheels.
// Vertex colour alpha is how bare and shiny the metal is.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec4 travel = vec4(0.0);  // each wheel above rest, metres
instance uniform float steer = 0.0;        // front wheels, radians
instance uniform vec2 hub = vec2(0.8, -1.5); // front wheels' |x| and z

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
	if (UV.x > 0.5) {
		VERTEX.y += dot(UV2, UV.x < 1.5 ? travel.xy : travel.zw);
	}
	if (UV.y > 0.5) {
		vec2 pivot = vec2(sign(VERTEX.x) * hub.x, hub.y);
		mat2 turn = mat2(vec2(cos(steer), -sin(steer)), vec2(sin(steer), cos(steer)));
		VERTEX.xz = pivot + turn * (VERTEX.xz - pivot);
		NORMAL.xz = turn * NORMAL.xz;
	}
}

void fragment() {
	float grime = texture(macro_noise, local_pos.xz * 1.3 + local_pos.y).r * 0.6 + texture(macro_noise, local_pos.zy * 5.0 + local_pos.x).r * 0.4;
	float oily = smoothstep(0.45, 0.7, grime);
	ALBEDO = COLOR.rgb * mix(1.15, 0.4, oily);
	METALLIC = COLOR.a * 0.7 * (1.0 - oily);
	ROUGHNESS = mix(0.8, 0.35, COLOR.a) + oily * 0.1;
	SPECULAR = 0.4;
}
