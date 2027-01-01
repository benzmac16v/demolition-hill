// SPDX-License-Identifier: GPL-3.0-or-later
// The paved oval of the photoreal trial (see track_asphalt.gdshader, whose
// groove and puddles these are: the tyres feel them there, so the numbers must
// stay the same). Three scans: old bleached paving, cracked paving, and the
// smoother dark kind for the patches it was mended with.
//
// UV.x is the lateral position across the track (0 inner wall, 1 outer),
// UV.y the distance along the lap as a fraction (0-1). COLOR.r and .g say
// whether there's a wall on the right and on the left.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/scanned_ground.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D old_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D old_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cracked_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cracked_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mended_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mended_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 old_tint = vec3(1.0);
uniform vec3 cracked_tint = vec3(1.0);
uniform vec3 mended_tint = vec3(1.0);
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: rubber laid down, G: fresh scuffs.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

// Metres a scan covers: old, cracked, mended.
uniform vec3 tiles = vec3(3.4, 3.0, 2.0);
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform bool start_line = true;
// Where in the noise the puddles fade in (see SurfaceMaterials.soak).
uniform vec2 patches = vec2(0.44, 0.6);
uniform float raining = 0.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 world_right;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
	world_right = mat3(MODEL_MATRIX) * TANGENT;
}

float noise_at(vec2 at) {
	return texture(macro_noise, at).r;
}

float chance(vec2 cell) {
	return fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
}

// 1 on a line `width` metres wide at `at`, softened to a pixel.
float stripe(float x, float at, float width) {
	float aa = max(fwidth(x), 0.004);
	return (1.0 - smoothstep(width * 0.5 - aa, width * 0.5 + aa, abs(x - at))) * min(1.0, width / (aa * 2.0));
}

// Mended places, one here and there along each lane: how far inside the edge of
// one, in metres (negative outside), and a number of its own.
vec2 mending(vec2 at) {
	const vec2 ROOM = vec2(4.5, 17.0);
	vec2 cell = floor(at / ROOM);
	float luck = chance(cell);
	if (luck > 0.42) {
		return vec2(-1.0, 0.0);
	}
	vec2 half_size = vec2(mix(0.5, 1.6, chance(cell + 7.1)), mix(0.7, 5.5, chance(cell + 3.7) * chance(cell + 9.3)));
	vec2 middle = (cell + 0.5) * ROOM + (vec2(chance(cell + 1.3), chance(cell + 5.9)) - 0.5) * (ROOM - half_size * 2.0 - 0.3);
	vec2 inside = half_size - abs(at - middle);
	return vec2(min(inside.x, inside.y), luck / 0.42);
}

void fragment() {
	float dist = length(VERTEX);
	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	float macro = noise_at(world_pos.xz * 0.011);
	float detail = noise_at(world_pos.xz * 0.07 + vec2(0.3, 0.7));
	float small = noise_at(world_pos.xz * 0.21 + vec2(0.1, 0.4));
	vec2 wear = texture(wear_map, UV).rg;
	vec3 up = normalize(world_normal);
	vec2 right = normalize(world_right.xz);
	vec2 onward = vec2(right.y, -right.x);
	vec2 at = world_pos.xz;
	vec2 dx = dFdx(at);
	vec2 dy = dFdy(at);
	Patch place = patch_of(detail, length(VERTEX));

	// The paving: bleached, and cracked where the ground under it has moved.
	Soil soil = soil_at(old_surface, old_detail, at, tiles.x, place, dx, dy);
	soil.albedo *= old_tint;
	float broken = smoothstep(0.42, 0.62, noise_at(at * 0.019 + vec2(0.4, 0.1)) + (small - 0.5) * 0.2);
	if (broken > 0.02) {
		Soil cracked = soil_at(cracked_surface, cracked_detail, at, tiles.y, place, dx, dy);
		cracked.albedo *= cracked_tint;
		lay_over(soil, cracked, broken, 0.3);
	}
	// Mended places: darker, sealed with a line of tar, a little sunk.
	vec2 mend = mending(vec2(across, along) + (vec2(small, detail) - 0.5) * 0.12);
	float edge = max(fwidth(mend.x), 0.006);
	float mended = smoothstep(-edge, edge, mend.x) * step(-0.9, mend.x);
	if (mended > 0.01) {
		Soil fresh = soil_at(mended_surface, mended_detail, at, tiles.z, place, dx, dy);
		fresh.albedo *= mended_tint * mix(0.75, 1.35, mend.y);
		soil.albedo = mix(soil.albedo, fresh.albedo, mended);
		soil.slope = mix(soil.slope, fresh.slope, mended);
		soil.height = mix(soil.height, fresh.height, mended);
		soil.roughness = mix(soil.roughness, fresh.roughness, mended);
	}
	vec3 albedo = soil.albedo * mix(0.72, 1.2, macro) * mix(0.86, 1.12, detail) * mix(0.93, 1.07, small);
	float roughness = clamp(mix(0.72, 1.0, soil.roughness), 0.0, 1.0);

	// The racing groove: rubbered-in and polished before the round starts, in
	// streaks where one car after another took the same line.
	float groove = 1.0 - smoothstep(0.35, 1.1, abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.5);
	float wander = (textureLod(macro_noise, vec2(along * 0.004, 0.37), 0.0).r - 0.5) * 2.2;
	float line = noise_at(vec2((across + wander) * 0.16, along * 0.0025 + 0.5)) * 0.6 + noise_at(vec2((across + wander * 0.7) * 0.55, along * 0.006 + 0.1)) * 0.5;
	float rubber = groove * smoothstep(0.32, 0.72, line) * 0.75 + groove * 0.12;
	// It sits on top of the stones, not between them.
	rubber *= mix(0.65, 1.1, soil.height);
	albedo = mix(albedo, vec3(0.02, 0.0195, 0.019), clamp(rubber, 0.0, 0.8));
	roughness = mix(roughness, 0.6, rubber * 0.7);

	// Lanes meet in seams, and cracks wander off them, sealed with tar that runs
	// a little wide of them.
	float shift = (noise_at(vec2(along * 0.02, 0.61)) - 0.5) * 0.5;
	float width = mix(0.03, 0.09, noise_at(vec2(along * 0.11, 0.3)));
	float seam = stripe(across + shift, track_width * 0.52, width) + stripe(across + shift * 0.3, track_width * 0.79, width * 0.7) * smoothstep(0.4, 0.5, detail);
	// Expansion joints right across, here and there.
	float joint = stripe(fract(along / 23.0 + (noise_at(vec2(across * 0.03, 0.8)) - 0.5) * 0.03) * 23.0, 11.5, width * 0.8);
	float crack_field = abs(noise_at(at * 0.031 + vec2(0.13, 0.47)) - 0.5);
	float per_dot = fwidth(crack_field);
	float crack = (1.0 - smoothstep(0.0011, 0.0024 + per_dot, crack_field)) * smoothstep(0.45, 0.6, detail) * min(1.0, 0.002 / max(per_dot, 1e-5));
	float tar = clamp(max(max(seam, joint) * 0.85, crack) + mended * (1.0 - smoothstep(0.03, 0.07, mend.x)) * 0.8, 0.0, 1.0);
	albedo = mix(albedo, vec3(0.017, 0.016, 0.016), tar * 0.85);
	roughness = mix(roughness, 0.8, tar);

	// Oil and coolant from what broke down here.
	float spilt = smoothstep(0.7, 0.78, noise_at(vec2(across * 0.09, along * 0.05) + 0.63) + (small - 0.5) * 0.16);
	float drips = smoothstep(0.76, 0.8, noise_at(at * 0.42 + vec2(0.7, 0.2))) * smoothstep(0.45, 0.6, detail);
	float oil = clamp(spilt * 0.75 + drips * 0.5, 0.0, 0.85);
	albedo *= mix(vec3(1.0), vec3(0.34, 0.32, 0.31), oil);
	roughness = mix(roughness, 0.4, oil * 0.75);

	// Paint: yellow along the inside, white along the outside, worn through
	// where the stones stand proud and gone where the paving was mended.
	float kept = smoothstep(0.28, 0.6, detail * 0.45 + small * 0.25 + (1.0 - soil.height) * 0.3 + 0.08 - wear.r * 0.4) * (1.0 - mended * 0.9);
	float yellow = stripe(across, 0.75, 0.16) * step(0.5, COLOR.g);
	float white = stripe(across, track_width - 0.6, 0.16) * step(0.5, COLOR.r);
	albedo = mix(albedo, vec3(0.42, 0.25, 0.035), yellow * kept * 0.8);
	albedo = mix(albedo, vec3(0.44, 0.43, 0.4), white * kept * 0.8);
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		vec3 paint = mix(vec3(0.03), vec3(0.47, 0.46, 0.43), mod(cell.x + cell.y, 2.0));
		albedo = mix(albedo, paint * (1.0 - rubber * 0.6), max(kept, 0.35) * 0.85 * smoothstep(1.0, 0.98, abs(from_line)));
	}

	// Dust and grit gather along the walls and in the cracks, where nobody drives.
	float by_wall = max(smoothstep(0.84, 1.0, UV.x) * COLOR.r, smoothstep(0.1, 0.0, UV.x) * COLOR.g);
	float dust = clamp(by_wall * 1.35 - soil.height * 0.35 + (small - 0.5) * 0.7 + (detail - 0.5) * 0.4, 0.0, 1.0) * smoothstep(0.0, 0.3, by_wall);
	dust = max(dust, (1.0 - groove) * smoothstep(0.5, 0.75, macro) * (1.0 - soil.height) * 0.4);
	dust *= (1.0 - wear.r * 0.7) * (1.0 - tar * 0.8);
	albedo = mix(albedo, vec3(0.2, 0.155, 0.11) * mix(0.75, 1.15, small), dust * 0.78);
	roughness = mix(roughness, 1.0, dust);

	// Tyre marks: black, and smooth where they're fresh.
	float mark = clamp(wear.r * 0.45 + wear.g * 1.1, 0.0, 0.88) * mix(0.8, 1.1, soil.height);
	albedo = mix(albedo, vec3(0.014, 0.014, 0.015), clamp(mark, 0.0, 0.9));
	roughness = mix(roughness, 0.55, mark * 0.6);

	vec2 slope = soil.slope * mix(1.0, 0.35, max(tar, dust * 0.6));
	float pooled = 0.0;
	if (raining > 0.0) {
		// A film of water all over, and puddles where the old paving has sunk.
		float patchy = noise_at(vec2(across * 0.035, along * 0.012) + 0.21);
		float wet = smoothstep(patches.x, patches.y, patchy);
		pooled = smoothstep(0.35, 0.75, wet - (soil.height - 0.5) * 0.5 + (detail - 0.5) * 0.8) * raining;
		albedo *= mix(1.0, mix(0.55, 0.38, pooled), raining);
		roughness = mix(mix(roughness, roughness * 0.42, raining), 0.05, pooled);
		slope *= 1.0 - max(raining * 0.45, pooled * 0.96);
		float near = smoothstep(26.0, 9.0, dist);
		if (near > 0.05) {
			slope -= rain_rings(world_pos.xz) * near * mix(0.35, 1.0, pooled) * 2.0;
		}
	}
	vec3 normal = normalize(up - vec3(slope.x, 0.0, slope.y) * 0.8);

	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.05, 1.0);
	// Dusty tar at a slant to the sun is paler than the paving, like chalk.
	SPECULAR = mix(mix(0.4, 0.15, tar), 0.6, pooled);
	AO = mix(mix(0.7, 1.0, smoothstep(0.05, 0.5, soil.height)), 1.0, pooled);
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	IRRADIANCE = ground_light(world_pos, normal);
}
