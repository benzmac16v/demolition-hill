// SPDX-License-Identifier: GPL-3.0-or-later
// Ground nobody has cleared, in the photoreal trial's December: the infield,
// the fairground and the banks. Wind has laid the snow in low drifts, people
// have trodden paths through it, and where it lies thin the straw shows. The
// colours are those of track_snow_photo.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/scanned_ground.gdshaderinc"
#include "res://shaders/include/sunken_ground.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"

uniform sampler2D loose_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trampled_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trampled_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D straw_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D straw_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 loose_tint = vec3(1.0);
uniform vec3 trampled_tint = vec3(1.0);
uniform vec3 straw_tint = vec3(1.0);
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 tiles = vec3(3.4, 2.4, 2.8);
// How much of it is trodden: 0 untouched.
uniform float trodden = 0.2;
// Beyond this nobody has been, to meet the hills. 0: no such edge.
uniform float field_radius = 0.0;
// As in ground_photo.gdshader.
uniform vec3 fog_color : source_color = vec3(0.035, 0.04, 0.05);
uniform float fog_density = 0.0035;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

// How high the wind has laid it, in metres: long backs across the wind, and
// ripples on them.
float drift(vec2 at, bool ripples) {
	vec2 blown = vec2(at.x * 0.8 + at.y * 0.6, at.y * 0.8 - at.x * 0.6);
	return texture(macro_noise, blown * vec2(0.016, 0.006)).r * 1.5 + texture(macro_noise, blown * vec2(0.07, 0.022) + 0.4).r * 0.3
			+ (ripples ? texture(macro_noise, blown * vec2(0.36, 0.1) + 0.7).r : 0.5) * 0.035;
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
			shaded = look_down(at, FRAGCOORD.xy, normalize(CAMERA_POSITION_WORLD - world_pos), near, trampled_surface, tiles.y, patch_of(whereabouts, length(VERTEX)), soil_lod(max(length(dx), length(dy)), tiles.y, 4096.0));
		}
	}
	float macro = texture(macro_noise, at * 0.009).r;
	float middling = texture(macro_noise, at * 0.037 + vec2(0.5, 0.2)).r;
	float small = texture(macro_noise, at * 0.19 + vec2(0.2, 0.9)).r;
	// Wide enough apart that ripples finer than a pixel don't shimmer.
	float step_by = max(0.12, (length(dx) + length(dy)) * 0.7);
	bool close = length(VERTEX) < 55.0;
	float lie = drift(at, close);
	vec2 slope = vec2(drift(at + vec2(step_by, 0.0), close) - lie, drift(at + vec2(0.0, step_by), close) - lie) / step_by;

	float path = abs(texture(macro_noise, at * 0.0045 + vec2(0.7, 0.1)).r - 0.5);
	float feet = trodden * 0.6 + (middling - 0.5) * 0.9 + smoothstep(0.03, 0.004, path + (small - 0.5) * 0.012) * 0.7;
	float thin = 0.0;
	if (field_radius > 0.0) {
		feet *= 1.0 - smoothstep(field_radius * 0.8, field_radius * 1.3, length(at) + (macro - 0.5) * 60.0);
	}
	vec3 used = vec3(0.0);
	if (on_it) {
		used = textureGrad(plan, on_plan(at), dx * plan_box.zw, dy * plan_box.zw).rgb;
		feet += used.r * 0.9 + used.g * 0.5;
		if (used.g > 0.01 && length(VERTEX) < 60.0) {
			slope += pressed_slope(at) * smoothstep(60.0, 45.0, length(VERTEX));
		}
	}
	feet = smoothstep(0.25, 0.75, feet);
	Patch place = patch_of(middling, length(VERTEX));
	Soil soil = soil_at(loose_surface, loose_detail, at, tiles.x, place, dx, dy);
	soil.albedo = mix(vec3(dot(soil.albedo, vec3(0.3, 0.6, 0.1))), soil.albedo, 0.5) * loose_tint;
	soil.height = soil.height * 0.5 + 0.35;
	soil.slope *= 0.7;
	if (feet > 0.03) {
		Soil trampled = soil_at(trampled_surface, trampled_detail, at, tiles.y, place, dx, dy);
		vec3 pale = vec3(dot(trampled.albedo, vec3(0.3, 0.6, 0.1))) * vec3(0.95, 0.99, 1.06) * 0.75 + 0.1;
		trampled.albedo = mix(pale, trampled.albedo, 0.25) * trampled_tint * 1.25;
		lay_over(soil, trampled, feet * 0.85, 0.35);
	}
	// Blown thin on the backs of the drifts.
	thin = smoothstep(0.60, 0.82, macro * 0.5 + small * 0.25 + middling * 0.35) * 0.7;
	if (thin > 0.03) {
		Soil straw = soil_at(straw_surface, straw_detail, at, tiles.z, place, dx, dy);
		straw.albedo *= straw_tint;
		lay_over(soil, straw, thin * 0.62, 0.22);
	}
	vec3 albedo = soil.albedo * mix(0.9, 1.05, macro) * mix(0.95, 1.04, small);
	// Wheels have gone through to the mud, which has come up with the slush.
	albedo = mix(albedo, albedo * vec3(0.5, 0.43, 0.37), smoothstep(0.35, 0.95, used.g + (small - 0.5) * 0.5) * 0.85);
	// Blue in the hollows, where only the sky gets to.
	albedo *= mix(vec3(0.88, 0.93, 1.0), vec3(1.0), smoothstep(0.55, 0.95, lie));
	// Snow in the shade is blue, and never as dark as earth there.
	albedo *= mix(vec3(1.0), vec3(0.72, 0.79, 0.88), shaded) * (1.0 - 0.15 * used.g);
	vec3 normal = normalize(normalize(world_normal) - vec3(slope.x, 0.0, slope.y) * 0.9 - vec3(soil.slope.x, 0.0, soil.slope.y));
	ALBEDO = albedo;
	EMISSION = spilled(albedo, normal, world_pos, 0.3);
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
	AO = mix(0.7, 1.0, smoothstep(0.05, 0.55, soil.height));
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
#ifndef THICK_FOG  // see SurfaceMaterials.fog_over
	FOG = vec4(fog_color, 1.0 - exp(-fog_density * length(VERTEX)));
#endif
}
