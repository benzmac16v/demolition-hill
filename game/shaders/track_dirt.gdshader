// SPDX-License-Identifier: GPL-3.0-or-later
// Clay oval: a dark, packed and slightly damp groove where the cars run, a
// loose dry cushion toward the walls, and tyre marks that build up through
// the round (wear_map, painted by TrackWear).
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

	// Packed clay holds moisture: darker and with a soft sheen.
	float damp = groove * wetness * mix(0.55, 1.0, macro);
	vec3 albedo = l.albedo * clay_tint * mix(0.85, 1.12, macro);
	albedo *= mix(1.0, 0.62, damp);
	float roughness = mix(l.roughness, 0.42, damp * 0.8);
	// Rubber and compaction darken the racing lines; fresh scuffs are lighter.
	albedo *= 1.0 - wear.r * 0.32;
	albedo = mix(albedo, albedo * 1.25, wear.g * (1.0 - groove));
	roughness = mix(roughness, 0.5, wear.r * 0.4);

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL_MAP = l.normal;
	NORMAL_MAP_DEPTH = normal_strength * mix(1.0, 0.6, damp);
	SPECULAR = 0.45;
}
