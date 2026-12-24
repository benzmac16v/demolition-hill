// SPDX-License-Identifier: GPL-3.0-or-later
// Old speedway asphalt: sun-bleached and patchy, darker where the cars run,
// with tar-sealed cracks, painted edge lines and start line, and black
// marks that build up through the round (wear_map, painted by TrackWear).
//
// UV.x is the lateral position across the track (0 inner wall, 1 outer),
// UV.y the distance along the lap as a fraction (0-1). COLOR.r and .g say
// whether there's a wall on the right and on the left.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/terrain.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D a_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: rubber laid down, G: fresh scuffs.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

uniform float tile_size = 2.6;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform bool start_line = true;
// Where in the noise the puddles fade in (see SurfaceMaterials.soak).
uniform vec2 patches = vec2(0.44, 0.6);
uniform float raining = 0.0;
uniform vec3 tint : source_color = vec3(0.62, 0.61, 0.6);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// 1 on a line `width` metres wide at `at`, softened to a pixel.
float stripe(float x, float at, float width) {
	float aa = max(fwidth(x), 0.004);
	return 1.0 - smoothstep(width * 0.5 - aa, width * 0.5 + aa, abs(x - at));
}

void fragment() {
	float macro = texture(macro_noise, world_pos.xz * 0.011).r;
	float detail = texture(macro_noise, world_pos.xz * 0.07 + vec2(0.3, 0.7)).r;
	Layer l = sample_layer(a_albedo, a_normal, a_orh, world_pos.xz / tile_size, detail);

	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	vec2 wear = texture(wear_map, UV).rg;

	vec3 albedo = l.albedo * tint * mix(0.72, 1.12, macro);
	float roughness = clamp(l.roughness * 1.05, 0.0, 1.0);

	// The racing groove: rubbered-in and polished before the round starts.
	float groove = 1.0 - smoothstep(0.35, 1.1, abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.5);
	albedo *= 1.0 - groove * 0.28;
	roughness -= groove * 0.1;

	// Paving lanes meet in a seam, and cracks wander off it, sealed with tar.
	float wander = (texture(macro_noise, vec2(along * 0.02, 0.61)).r - 0.5) * 0.5;
	float seam = stripe(across + wander, track_width * 0.52, 0.05);
	float crack_field = abs(texture(macro_noise, world_pos.xz * 0.031 + vec2(0.13, 0.47)).r - 0.5);
	float crack = (1.0 - smoothstep(0.0015, 0.004 + fwidth(crack_field), crack_field)) * smoothstep(0.45, 0.62, detail);
	float tar = max(seam * 0.7, crack);
	albedo = mix(albedo, vec3(0.018), tar * 0.8);
	roughness = mix(roughness, 0.45, tar * 0.7);

	// Paint: yellow along the inside, white along the outside, worn through
	// where the stones stand proud.
	float kept = smoothstep(0.2, 0.55, detail * 0.5 + (1.0 - l.height) * 0.35 + 0.15 - wear.r * 0.4);
	float yellow = stripe(across, 0.75, 0.16) * step(0.5, COLOR.g);
	float white = stripe(across, track_width - 0.6, 0.16) * step(0.5, COLOR.r);
	albedo = mix(albedo, vec3(0.55, 0.34, 0.03), yellow * kept * 0.85);
	albedo = mix(albedo, vec3(0.6, 0.6, 0.57), white * kept * 0.85);
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		vec3 paint = mix(vec3(0.03), vec3(0.62, 0.62, 0.59), mod(cell.x + cell.y, 2.0));
		albedo = mix(albedo, paint, kept * 0.9 * smoothstep(1.0, 0.98, abs(from_line)));
	}

	// Grit gathers along the walls where nobody drives.
	float grit = (smoothstep(0.9, 1.0, UV.x) * COLOR.r + smoothstep(0.06, 0.0, UV.x) * COLOR.g) * smoothstep(0.35, 0.65, detail);
	albedo = mix(albedo, vec3(0.2, 0.165, 0.13), grit * 0.55);

	// Tyre marks: black, and smooth where they're fresh.
	float mark = clamp(wear.r * 0.45 + wear.g * 1.1, 0.0, 0.88);
	albedo = mix(albedo, vec3(0.014, 0.014, 0.015), mark);
	roughness = mix(roughness, 0.55, mark * 0.6);

	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.05, 1.0);
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.3;
	vec3 normal = l.normal;
	float pooled = 0.0;
	if (raining > 0.0) {
		// A film of water all over, and puddles where the old paving has sunk.
		float patchy = texture(macro_noise, vec2(across * 0.035, along * 0.012) + 0.21).r;
		float wet = smoothstep(patches.x, patches.y, patchy);
		pooled = smoothstep(0.35, 0.75, wet - (l.height - 0.5) * 0.5 + (detail - 0.5) * 0.8) * raining;
		ALBEDO *= mix(1.0, mix(0.55, 0.38, pooled), raining);
		ROUGHNESS = mix(mix(ROUGHNESS, ROUGHNESS * 0.42, raining), 0.05, pooled);
		normal.xy = mix(normal.xy, vec2(0.5), max(raining * 0.45, pooled * 0.96));
		float near = smoothstep(26.0, 9.0, length(VERTEX));
		if (near > 0.05) {
			normal.xy += rain_rings(world_pos.xz) * near * mix(0.35, 1.0, pooled);
		}
	}
	NORMAL_MAP = clamp(normal, 0.0, 1.0);
	NORMAL_MAP_DEPTH = 0.8 * (1.0 - tar * 0.7);
	SPECULAR = mix(0.45, 0.6, pooled);
}
