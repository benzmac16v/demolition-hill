// SPDX-License-Identifier: GPL-3.0-or-later
// Rubber tyre caked in clay: block tread around the circumference (UV.x
// around, UV.y across), dusty sidewalls, and a steel rim (COLOR.a = 1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec3 rim_color : source_color = vec3(0.2);
instance uniform float dirt_amount = 0.4;

void fragment() {
	float rim = step(0.5, COLOR.a);
	float tread_face = step(0.5, COLOR.r);  // 1 on the running surface
	// Blocks: 40 around, staggered in two rows.
	float row = step(0.5, UV.y);
	float blocks = step(0.35, fract(UV.x * 40.0 + row * 0.5)) * step(0.12, abs(UV.y - 0.5));
	vec3 rubber = vec3(0.028);
	vec3 mud = texture(mud_albedo, UV * vec2(6.0, 1.0)).rgb * vec3(0.55, 0.45, 0.36);
	float caked = clamp(dirt_amount * (tread_face * (1.0 - blocks * 0.6) + (1.0 - tread_face) * 0.45), 0.0, 1.0);
	vec3 albedo = mix(rubber, mud, caked);
	float roughness = mix(0.82, 0.95, caked);
	// Steel wheel: painted, with slots so you can see it turn.
	vec2 c = UV * 2.0 - 1.0;
	float angle = atan(c.y, c.x);
	float slots = step(0.75, fract(angle / TAU * 6.0)) * step(0.45, length(c)) * step(length(c), 0.7);
	vec3 steel = mix(rim_color, vec3(0.01), slots);
	steel = mix(steel, mud, dirt_amount * 0.4);
	ALBEDO = mix(albedo, steel, rim);
	ROUGHNESS = mix(roughness, 0.55, rim);
	METALLIC = rim * 0.6;
	NORMAL_MAP = vec3(0.5, 0.5 + (blocks - 0.5) * 0.25 * tread_face, 1.0);
}
