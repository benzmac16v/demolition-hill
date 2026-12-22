// SPDX-License-Identifier: GPL-3.0-or-later
// Concrete barrier, textured in world space (the wall is a scaled MultiMesh)
// and dirtied the way derby walls get: mud thrown up from the track along
// the bottom, black tyre and bumper rubs at bumper height.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orh_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float tile = 2.0;
uniform vec3 tint : source_color = vec3(0.78, 0.77, 0.74);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Planar projection picked by the face direction (walls are axis-free).
	vec3 n = abs(world_normal);
	float along = world_pos.x * (1.0 - n.x) + world_pos.z * n.x * (1.0 - n.y);
	vec2 uv = n.y > 0.7 ? world_pos.xz / tile : vec2(along, world_pos.y) / tile;
	vec3 albedo = texture(albedo_tex, uv).rgb * tint;
	vec4 orh = texture(orh_tex, uv);
	float noise = texture(macro_noise, vec2(along * 0.05, world_pos.y * 0.3)).r;
	float streak = texture(macro_noise, vec2(along * 0.11, world_pos.y * 2.5)).r;

	// Mud: thick at the bottom, splashed higher in places.
	float mud_line = 0.25 + noise * 0.55;
	float mud = smoothstep(mud_line + 0.12, mud_line - 0.1, world_pos.y) * step(n.y, 0.7);
	vec3 mud_col = texture(mud_albedo, uv * 1.7).rgb * vec3(0.55, 0.42, 0.32);
	albedo = mix(albedo, mud_col, mud * 0.9);
	// Rubber rubs around bumper height (0.3-0.7 m), patchy along the wall.
	float rub = smoothstep(0.62, 0.8, streak) * smoothstep(0.2, 0.35, world_pos.y) * smoothstep(0.85, 0.6, world_pos.y);
	albedo *= 1.0 - rub * 0.75 * step(n.y, 0.7);
	// Rain streaks down from the top edge.
	float rain = texture(macro_noise, vec2(along * 0.9, world_pos.y * 0.08)).r;
	albedo *= mix(1.0, 0.8, smoothstep(0.55, 0.75, rain) * smoothstep(0.3, 1.1, world_pos.y));

	ALBEDO = albedo;
	ROUGHNESS = mix(orh.g, 0.95, mud);
	AO = orh.r;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = 1.0;
}
