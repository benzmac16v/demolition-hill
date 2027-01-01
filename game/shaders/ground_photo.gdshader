// SPDX-License-Identifier: GPL-3.0-or-later
// The infield, the fairground and the banks in the photoreal trial: turf,
// worn turf and bare earth or gravel, mixed by noise and, with use_edge_mask,
// by UV.x, so the infield wears to dirt near the track (1 at the inner wall).
// Beyond field_radius it's all meadow, to meet the hills.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/scanned_ground.gdshaderinc"
#include "res://shaders/include/sunken_ground.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D turf_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bare_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bare_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 tiles = vec3(2.0, 2.5, 3.0);
uniform vec3 turf_tint = vec3(1.0);
uniform vec3 worn_tint = vec3(1.0);
uniform vec3 bare_tint = vec3(1.0);
// How worn it is on the whole: 0 lawn, 1 bare.
uniform float worn = 0.3;
uniform bool use_edge_mask = false;
uniform float field_radius = 0.0;
// It does its own haze, like terrain_ground.gdshader: the engine would lay the
// lamplit air of the fair over it as far as the hills.
uniform vec3 fog_color : source_color = vec3(0.035, 0.04, 0.05);
uniform float fog_density = 0.0035;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec2 at = world_pos.xz;
	vec2 dx = dFdx(at);
	vec2 dy = dFdy(at);
	// Down into the ruts first: all the rest is looked up where the eye lands.
	float shaded = 0.0;
	bool on_it = planned(at);
	if (on_it) {
		float near = smoothstep(34.0, 18.0, length(VERTEX)) * step(0.5, dh_terrain_detail);
		vec2 about = textureLod(plan, on_plan(at), 3.0).rg;
		if (near > 0.01 && about.r + about.g > 0.02) {
			float whereabouts = texture(macro_noise, at * 0.037 + vec2(0.5, 0.2)).r;
			shaded = look_down(at, FRAGCOORD.xy, normalize(CAMERA_POSITION_WORLD - world_pos), near, bare_surface, tiles.z, patch_of(whereabouts, length(VERTEX)), soil_lod(max(length(dx), length(dy)), tiles.z, 4096.0));
		}
	}
	float macro = texture(macro_noise, at * 0.009).r;
	float middling = texture(macro_noise, at * 0.037 + vec2(0.5, 0.2)).r;
	float small = texture(macro_noise, at * 0.15 + vec2(0.2, 0.9)).r;
	float wear = worn + (macro - 0.5) * 1.1 + (middling - 0.5) * 0.7 + (small - 0.5) * 0.35;
	// Where people and trucks go across it: winding, trampled strips.
	float path = texture(macro_noise, at * 0.0045 + vec2(0.7, 0.1)).r;
	wear += smoothstep(0.035, 0.008, abs(path - 0.5)) * 0.42;
	if (use_edge_mask) {
		wear += smoothstep(4.5, 0.3, (1.0 - UV.x) * 40.0 + (small - 0.5) * 5.0) * 0.5;
	}
	// The plan, and how the ground slopes in its ruts.
	vec3 used = vec3(0.0);
	vec2 sunk = vec2(0.0);
	if (on_it) {
		used = textureGrad(plan, on_plan(at), dx * plan_box.zw, dy * plan_box.zw).rgb;
		if (used.g + used.r > 0.01 && length(VERTEX) < 60.0) {
			sunk = pressed_slope(at) * smoothstep(60.0, 45.0, length(VERTEX));
		}
		// Crumbling, not cut with a knife.
		wear += used.r * mix(0.55, 1.15, smoothstep(0.3, 0.7, small * 0.5 + texture(macro_noise, at * 0.9).r * 0.5)) + used.g * 0.5;
	}
	if (field_radius > 0.0) {
		float out_there = smoothstep(field_radius * 0.8, field_radius * 1.3, length(at) + (macro - 0.5) * 60.0);
		wear = mix(wear, 0.12 + (middling - 0.5) * 0.3, out_there);
	}
	float bare = smoothstep(0.5, 1.0, wear);
	float thin = smoothstep(0.1, 0.5, wear);
	Patch place = patch_of(middling, length(VERTEX));
	Patch other = patch_of(fract(middling + 0.37), length(VERTEX));
	Soil soil;
	if (thin < 0.96) {
		soil = soil_at(turf_surface, turf_detail, at, tiles.x, place, dx, dy);
		soil.albedo *= turf_tint;
	}
	if (thin > 0.04 && bare < 0.96) {
		Soil trodden = soil_at(worn_surface, worn_detail, at, tiles.y, other, dx, dy);
		trodden.albedo *= worn_tint;
		if (thin < 0.96) {
			lay_over(soil, trodden, thin, 0.4);
		} else {
			soil = trodden;
		}
	}
	if (bare > 0.04) {
		Soil earth = soil_at(bare_surface, bare_detail, at, tiles.z, place, dx, dy);
		earth.albedo *= bare_tint;
		if (bare < 0.96) {
			lay_over(soil, earth, bare, 0.3);
		} else {
			soil = earth;
		}
	}
	vec3 albedo = soil.albedo * mix(0.72, 1.25, macro) * mix(0.85, 1.15, small);
	// Some of the grass has gone to straw, some is lusher.
	albedo *= mix(vec3(1.0), mix(vec3(0.9, 0.98, 0.85), vec3(1.4, 1.12, 0.85), smoothstep(0.3, 0.7, middling * 0.6 + small * 0.4)), 1.0 - bare);
	// As PhotoCover has the tufts on it: lush and yellow patches, and on the
	// infield the stripes of a mower.
	float lush = smoothstep(0.36, 0.64, texture(macro_noise, at * 0.021 + vec2(0.6, 0.3)).r);
	vec3 growth = mix(vec3(1.16, 1.06, 0.9), vec3(0.72, 0.84, 0.8), lush);
	if (use_edge_mask) {
		float way = at.y + (texture(macro_noise, at * 0.006).r - 0.5) * 9.0;
		growth *= mix(0.9, 1.08, smoothstep(-0.25, 0.25, sin(way * TAU / 5.2)));
	}
	albedo *= mix(growth, vec3(1.0), bare);
	float roughness = mix(0.75, 1.0, soil.roughness);
	// Tussocks: beyond the tufts themselves they're only light and shade.
	float step_by = max(0.25, (length(dx) + length(dy)) * 0.7);
	float tussock = texture(macro_noise, at * 0.24).r;
	vec2 rise = vec2(texture(macro_noise, (at + vec2(step_by, 0.0)) * 0.24).r, texture(macro_noise, (at + vec2(0.0, step_by)) * 0.24).r) - tussock;
	albedo *= mix(mix(0.68, 1.2, smoothstep(0.3, 0.7, tussock)), 1.0, bare);
	vec2 slope = soil.slope + rise / step_by * 0.5 * (1.0 - bare);
	// Turf bends over an edge that bare soil breaks off at.
	slope += sunk * mix(0.45, 1.0, bare);
	// Ruts are damp at the bottom, and the deepest hold water after a dry week.
	float damp = smoothstep(0.35, 0.9, used.g) * 0.5 + smoothstep(0.02, 0.3, used.b) * 0.5;
	albedo *= mix(vec3(1.0), vec3(0.52, 0.47, 0.43), clamp(damp, 0.0, 1.0));
	float water = smoothstep(mix(0.62, 0.3, dh_wet), mix(0.72, 0.42, dh_wet), used.b + (0.5 - soil.height) * 0.25);
	roughness = mix(roughness, mix(0.55, 0.06, water), max(water, damp * 0.5));
	albedo = mix(albedo, vec3(0.05, 0.035, 0.023), water * 0.75);
	slope *= 1.0 - water * 0.97;
	if (dh_wet > 0.0) {
		// Soaked, with puddles in the hollows of what's bare.
		float lie = soil.height * 0.35 + small * 0.55 + middling * 0.4;
		float pooled = smoothstep(0.6, 0.5, lie) * bare * dh_wet;
		albedo *= mix(1.0, mix(0.6, 0.35, pooled), dh_wet);
		roughness = mix(mix(roughness, roughness * mix(0.9, 0.6, bare), dh_wet), 0.05, pooled);
		slope *= 1.0 - pooled * 0.97;
		if (pooled > 0.1 && length(VERTEX) < 40.0) {
			slope -= rain_rings(at) * pooled * 2.0;
		}
	}
	// Out of the sun, and out of some of the sky.
	albedo *= (1.0 - 0.34 * shaded * (1.0 - water) * mix(0.3, 1.0, bare)) * (1.0 - 0.12 * used.g);
	vec3 normal = normalize(normalize(world_normal) - vec3(slope.x, 0.0, slope.y));
	ALBEDO = albedo;
	EMISSION = spilled(albedo, normal, world_pos, 0.3);
	ROUGHNESS = roughness;
	SPECULAR = mix(0.2, 0.5, max(dh_wet * bare, water));
	AO = mix(0.5, 1.0, smoothstep(0.05, 0.6, soil.height));
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	IRRADIANCE = ground_light(world_pos, normal);
#ifndef THICK_FOG  // see SurfaceMaterials.fog_over
	FOG = vec4(fog_color, 1.0 - exp(-fog_density * length(VERTEX)));
#endif
}
