// SPDX-License-Identifier: GPL-3.0-or-later
// Clumps of real grass blades over the infield texture. UV.y runs from the
// root (0) to the tip (1); the instance colour's alpha is how dry it is.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;

varying float dry;
varying float shade;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float gust = texture(macro_noise, root.xz * 0.02 + TIME * vec2(0.025, 0.015)).r - 0.5;
	VERTEX.xz += vec2(gust, gust * 0.6) * UV.y * UV.y * 0.12;
	// Lit like the ground it stands on, so the field reads as one surface.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.75));
	dry = COLOR.a;
	shade = COLOR.r;
}

void fragment() {
	vec3 green = mix(vec3(0.02, 0.032, 0.008), vec3(0.085, 0.115, 0.03), UV.y);
	vec3 straw = mix(vec3(0.05, 0.04, 0.02), vec3(0.24, 0.19, 0.095), UV.y);
	ALBEDO = mix(green, straw, dry) * shade;
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	BACKLIGHT = ALBEDO * 0.35;
	AO = mix(0.45, 1.0, UV.y);
	AO_LIGHT_AFFECT = 0.5;
}
