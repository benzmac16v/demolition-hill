// SPDX-License-Identifier: GPL-3.0-or-later
// Clay oval: a dark, packed and slightly damp groove where the cars run, a
// loose dry cushion toward the walls, and tyre marks that build up through
// the round (wear_map, painted by TrackWear). Ruts and blade marks run along
// the lap, damp patches are left by the water truck, and the start line is
// chalked straight onto the clay.
//
// UV.x is the lateral position across the track (0 inner wall, 1 outer),
// UV.y the distance along the lap as a fraction (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/terrain.gdshaderinc"

uniform sampler2D groove_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D groove_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D groove_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: rubbered-in tyre tracks, G: freshly scuffed dirt.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

uniform float tile_size = 3.2;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform float wetness : hint_range(0.0, 1.0) = 0.45;
uniform vec3 clay_tint : source_color = vec3(0.8, 0.68, 0.58);
uniform float normal_strength = 1.3;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform float rut_strength : hint_range(0.0, 1.0) = 0.55;

// Height of the ruts across the track, 0..1: a few deep wheel ruts and many
// shallow scratches from the grader's blade, wandering along the lap.
// `across` and `along` are metres.
float rut_height(float across, float along) {
	float wander = (textureLod(macro_noise, vec2(along * 0.004, 0.37), 0.0).r - 0.5) * 3.0;
	float deep = textureLod(macro_noise, vec2((across + wander) * 0.21, along * 0.0025), 0.0).r;
	float fine = textureLod(macro_noise, vec2((across + wander * 0.4) * 1.1, along * 0.0125 + 0.5), 0.0).r;
	return smoothstep(0.3, 0.7, deep) * 0.7 + fine * 0.3;
}

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wuv = world_pos.xz / tile_size;
	float macro = texture(macro_noise, world_pos.xz * 0.011).r;
	float detail = texture(macro_noise, world_pos.xz * 0.07 + vec2(0.3, 0.7)).r;

	Layer packed = sample_layer(groove_albedo, groove_normal, groove_orh, wuv, detail);
	Layer loose = sample_layer(loose_albedo, loose_normal, loose_orh, wuv * 1.4 + vec2(0.17, 0.41), detail);

	vec2 wear = texture(wear_map, UV).rg;
	float off_groove = abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.7;
	float groove = clamp(1.0 - smoothstep(0.55, 1.05, off_groove) + wear.r * 0.9, 0.0, 1.0);
	// Loose dirt piles up against both walls (more on the outside).
	float cushion = smoothstep(0.82, 0.98, UV.x) + smoothstep(0.06, 0.0, UV.x) * 0.6;
	groove *= 1.0 - cushion;
	Layer l = blend_layers(loose, packed, groove, 0.18);

	// Ruts: only near enough to read, and flattened where it's piled loose.
	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	float near = smoothstep(70.0, 25.0, length(VERTEX)) * (1.0 - cushion) * rut_strength;
	float rut = 0.5;
	float slope = 0.0;
	if (near > 0.01) {
		rut = rut_height(across, along);
		slope = (rut_height(across + 0.06, along) - rut) / 0.06;
	}

	// Packed clay holds moisture: darker and with a soft sheen. The water
	// truck leaves some stretches wetter, and it collects in the ruts.
	float damp = groove * wetness * mix(0.55, 1.0, macro);
	float patchy = texture(macro_noise, vec2(across * 0.035, along * 0.012) + 0.21).r;
	float wet = smoothstep(0.56, 0.7, patchy + (0.5 - rut) * 0.22 * near) * (1.0 - cushion);
	damp = clamp(damp + wet * 0.55, 0.0, 1.0);
	vec3 albedo = l.albedo * clay_tint * mix(0.85, 1.12, macro);
	albedo *= mix(1.0, 0.5, damp);
	float roughness = mix(l.roughness, 0.55, damp * 0.7);
	// Loose crumbs catch the light on the ridges; the bottoms stay dark.
	albedo *= mix(1.0, mix(0.72, 1.18, rut), near);
	// Standing water only in the low spots of the wet stretches.
	float pooled = wet * smoothstep(0.55, 0.3, l.height) * smoothstep(0.62, 0.35, mix(0.5, rut, near));
	roughness = mix(roughness, 0.16, pooled * 0.8);
	// Rubber and compaction darken the racing lines; fresh scuffs are lighter.
	albedo *= 1.0 - wear.r * 0.32;
	albedo = mix(albedo, albedo * 1.25, wear.g * (1.0 - groove));
	roughness = mix(roughness, 0.5, wear.r * 0.4);

	// Start line: two rows of chalk squares, scuffed away where cars run.
	float from_line = along - lap_length * step(0.5, UV.y);
	if (abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		float white = mod(cell.x + cell.y, 2.0);
		float kept = smoothstep(0.42, 0.68, detail * 0.55 + l.height * 0.6 - wear.r * 0.25 - near * (0.5 - rut) * 0.3);
		float edge = smoothstep(1.0, 0.94, abs(from_line));
		vec3 chalk = mix(vec3(0.07, 0.06, 0.055), vec3(0.78, 0.76, 0.7), white);
		albedo = mix(albedo, chalk, kept * edge * 0.9);
		roughness = mix(roughness, 0.95, kept * edge);
	}

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.35;
	// Lean the normal away from the rut's slope (tangent x runs across).
	NORMAL_MAP = vec3(clamp(l.normal.x - slope * 0.09 * near, 0.0, 1.0), l.normal.yz);
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.6, damp);
	// Dry clay is all but matt: only the damp parts shine.
	SPECULAR = mix(0.16, 0.42, max(damp * 0.45, pooled));
}
