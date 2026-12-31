// SPDX-License-Identifier: GPL-3.0-or-later
// Scanned tufts of grass and weeds (PhotoCover). Cards with
// clumps on them, and close by the scan's own blades between those; both
// shrink into the ground where they end, so nothing pops. The instance colour is
// a tint, its alpha how dry the tuft is.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

uniform sampler2D blades : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// Metres from the camera: grows in from x to y, shrinks away from z to w.
uniform vec4 shown = vec4(-2.0, -1.0, 60.0, 75.0);
// Every other plant shrinks away sooner, from x to y; 0: they're all alike.
uniform vec2 half_ends = vec2(0.0);
uniform float tall = 0.2;
// The scan's single blades are darker than its clumps.
uniform float bright = 1.0;

#include "res://shaders/include/spill.gdshaderinc"

global uniform float dh_wet;

varying float up;
varying float dry;
varying vec3 tint;
varying flat vec3 place;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float away = distance(root, CAMERA_POSITION_WORLD);
	float size = smoothstep(shown.x, shown.y, away) * (1.0 - smoothstep(shown.z, shown.w, away));
	if (half_ends.y > 0.0 && fract(dot(root.xz, vec2(7.13, 3.77))) < 0.5) {
		size *= 1.0 - smoothstep(half_ends.x, half_ends.y, away);
	}
	up = clamp(VERTEX.y / tall, 0.0, 1.0);
	float gust = textureLod(macro_noise, root.xz * 0.02 + TIME * vec2(0.03, 0.018), 0.0).r - 0.5;
	// Squashed nearly flat, a card's texture has no slopes to go by: white specks.
	size *= step(0.06, size);
	VERTEX *= vec3(mix(0.6, 1.0, size) * sign(size), size, mix(0.6, 1.0, size) * sign(size));
	VERTEX.xz += vec2(gust, gust * 0.6) * up * up * 0.09;
	// Mostly lit like the ground it stands on, so the field reads as one.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.8));
	place = root;
	dry = COLOR.a;
	tint = COLOR.rgb;
}

void fragment() {
	vec4 blade = texture(blades, UV);
	vec2 texels = UV * vec2(textureSize(blades, 0));
	float level = clamp(0.5 * log2(max(dot(dFdx(texels), dFdx(texels)), dot(dFdy(texels), dFdy(texels)))), 0.0, 7.0);
	ALPHA = clamp(blade.a * (1.0 + level * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = texels;
	float grey = dot(blade.rgb, vec3(0.3, 0.6, 0.1));
	vec3 straw = vec3(1.65, 1.32, 0.72) * (grey * 1.25 + 0.01);
	ALBEDO = mix(blade.rgb * vec3(1.6, 1.55, 1.3), straw * 1.3, dry) * tint * bright * mix(0.85, 1.12, up) * mix(1.0, 0.7, dh_wet);
	ROUGHNESS = mix(0.85, 0.5, dh_wet);
	SPECULAR = 0.1;
	BACKLIGHT = ALBEDO * 0.6;
	EMISSION = spilled(ALBEDO, vec3(0.0, 1.0, 0.0), place, 1.0);
	AO = mix(0.7, 1.0, up);
	AO_LIGHT_AFFECT = 0.5;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	// The same light from both sides, as it's the ground's.
	NORMAL = dot(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz) < 0.0 ? -NORMAL : NORMAL;
}
