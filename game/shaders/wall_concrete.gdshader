// SPDX-License-Identifier: GPL-3.0-or-later
// Concrete barrier, textured in world space (the wall is a scaled MultiMesh)
// and dirtied the way derby walls get: mud thrown up from the track along
// the bottom, black tyre and bumper rubs at bumper height.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orh_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float tile = 2.0;
uniform vec3 tint : source_color = vec3(0.78, 0.77, 0.74);

// Dried clay, for the photoreal ground: a ragged, dusty edge in its colour.
// Black: the usual mud.
uniform vec3 dust = vec3(0.0);

// Metres above the track surface (the box runs from 0.35 m below it).
varying float above;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	above = VERTEX.y + 0.375;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Planar projection picked by the face direction (walls are axis-free).
	vec3 n = abs(world_normal);
	// Metres along the face, whichever way the wall is turned.
	vec3 facing = normalize(world_normal);
	vec3 tangent = n.y > 0.7 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(facing.z, 0.0, -facing.x));
	vec3 upward = n.y > 0.7 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
	float along = dot(world_pos, tangent);
	vec2 uv = n.y > 0.7 ? world_pos.xz / tile : vec2(along, world_pos.y) / tile;
	vec3 albedo = texture(albedo_tex, uv).rgb * tint;
	vec4 orh = texture(orh_tex, uv);
	float noise = texture(macro_noise, vec2(along * 0.05, above * 0.3)).r;
	float streak = texture(macro_noise, vec2(along * 0.11, above * 2.5)).r;

	// Mud: thick at the bottom, splashed higher in places.
	float mud_line = 0.25 + noise * 0.55;
	float mud = smoothstep(mud_line + 0.12, mud_line - 0.1, above) * step(n.y, 0.7);
	vec3 mud_col = texture(mud_albedo, uv * 1.7).rgb * vec3(0.55, 0.42, 0.32);
	if (dust.r > 0.0) {
		float grain = texture(macro_noise, vec2(along, above) * 0.9).r;
		float clumps = texture(macro_noise, vec2(along, above) * 0.23 + 0.4).r;
		float ragged = above + (grain - 0.5) * 0.3 + (clumps - 0.5) * 0.45;
		mud = max(smoothstep(0.42, 0.3, ragged), smoothstep(0.95, 0.2, ragged) * 0.45) * step(n.y, 0.7);
		mud_col = dust * mix(0.6, 1.15, grain);
	}
	albedo = mix(albedo, mud_col, mud * 0.9);
	// Rubber rubs around bumper height (0.3-0.7 m), patchy along the wall.
	float rub = smoothstep(0.62, 0.8, streak) * smoothstep(0.2, 0.35, above) * smoothstep(0.85, 0.6, above);
	albedo *= 1.0 - rub * 0.75 * step(n.y, 0.7);
	// Rain streaks down from the top edge.
	float rain = texture(macro_noise, vec2(along * 0.9, above * 0.08)).r;
	albedo *= mix(1.0, 0.8, smoothstep(0.55, 0.75, rain) * smoothstep(0.3, 1.1, above));

	ALBEDO = albedo * mix(1.0, 0.62, dh_wet);
	ROUGHNESS = mix(orh.g, 0.95, mud) * mix(1.0, 0.55, dh_wet);
	AO = orh.r;
	// The bump follows the same projection, not the scaled box's own tangents.
	vec2 bump = (texture(normal_tex, uv).rg * 2.0 - 1.0) * 0.7;
	NORMAL = normalize((VIEW_MATRIX * vec4(facing + tangent * bump.x + upward * bump.y, 0.0)).xyz);
}
