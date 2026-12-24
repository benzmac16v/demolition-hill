// SPDX-License-Identifier: GPL-3.0-or-later
// Two photoscanned layers blended by large-scale noise (fairground gravel
// and trampled grass) or, with use_edge_mask, by UV.x so the infield wears
// to dirt near the track (UV.x = 1 at the inner wall).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/terrain.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D a_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float a_tile = 3.0;
uniform float b_tile = 3.0;
uniform float b_amount : hint_range(0.0, 1.0) = 0.35;
uniform bool use_edge_mask = false;
// Photoscans measure roughness up close; at game distances grass reads as
// matte, so each layer's range can be remapped.
uniform vec2 a_roughness = vec2(0.0, 1.0);
uniform vec2 b_roughness = vec2(0.0, 1.0);
uniform vec3 tint : source_color = vec3(1.0);
// Beyond this distance from the origin the ground turns to layer B (fields
// meeting the sky's horizon). 0 disables.
uniform float field_radius = 0.0;

// Far ground hands over to the sky panorama's own photographed fields so the
// horizon has no seam; fog there matches the sky's fog amount.
uniform sampler2D horizon_panorama : source_color, filter_linear, hint_default_black;
uniform float horizon_energy = 0.0;
uniform float horizon_start = 350.0;
uniform float horizon_end = 900.0;
uniform vec3 fog_color : source_color = vec3(0.035, 0.04, 0.05);
uniform float fog_density = 0.0035;
uniform float fog_sky_affect = 0.15;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float macro = texture(macro_noise, world_pos.xz * 0.009).r;
	float detail = texture(macro_noise, world_pos.xz * 0.05 + vec2(0.5, 0.2)).r;
	float t = smoothstep(1.0 - b_amount - 0.15, 1.0 - b_amount + 0.15, macro);
	if (use_edge_mask) {
		t = clamp(smoothstep(0.86, 0.99, UV.x) + (macro - 0.5) * 0.5 + t * 0.35, 0.0, 1.0);
	}
	if (field_radius > 0.0) {
		t = max(t, smoothstep(field_radius, field_radius * 1.5, length(world_pos.xz) + (macro - 0.5) * 40.0));
	}
	// Read only the ground that shows.
	Layer a;
	Layer b;
	vec2 a_uv = world_pos.xz / a_tile;
	vec2 b_uv = world_pos.xz / b_tile + vec2(0.3, 0.1);
	LayerGrads a_at = layer_grads(a_uv);
	LayerGrads b_at = layer_grads(b_uv);
	if (t < ONLY_B) {
		a = sample_layer_at(a_albedo, a_normal, a_orh, a_uv, detail, a_at);
		a.roughness = mix(a_roughness.x, a_roughness.y, a.roughness);
	}
	if (t > ONLY_A) {
		b = sample_layer_at(b_albedo, b_normal, b_orh, b_uv, detail, b_at);
		b.roughness = mix(b_roughness.x, b_roughness.y, b.roughness);
	}
	Layer l;
	if (t <= ONLY_A) {
		l = a;
	} else if (t >= ONLY_B) {
		l = b;
	} else {
		l = blend_layers(a, b, t, 0.2);
	}
	ALBEDO = l.albedo * tint * mix(0.82, 1.1, macro);
	ROUGHNESS = l.roughness;
	vec3 normal = l.normal;
	if (dh_wet > 0.0) {
		// Soaked, with puddles in the hollows of the gravel.
		float pooled = smoothstep(0.52, 0.4, macro + (l.height - 0.5) * 0.25) * (1.0 - t) * dh_wet * (use_edge_mask ? 0.0 : 1.0);
		ALBEDO *= mix(1.0, mix(0.62, 0.45, pooled), dh_wet);
		ROUGHNESS = mix(mix(ROUGHNESS, ROUGHNESS * (use_edge_mask ? 0.92 : 0.72), dh_wet), 0.06, pooled);
		normal.xy = mix(normal.xy, vec2(0.5), pooled * 0.95);
	}
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL_MAP = normal;
	NORMAL_MAP_DEPTH = 1.2;
	SPECULAR = 0.4;
#ifndef THICK_FOG  // see SurfaceMaterials.fog_over
	// FOG is written on every path: once a shader uses it, Godot's own fog is
	// replaced and an unwritten FOG is undefined.
	float far = 0.0;
	if (horizon_energy > 0.0) {
		far = smoothstep(horizon_start, horizon_end, length(world_pos.xz) + (macro - 0.5) * 120.0);
		vec3 dir = normalize(world_pos - CAMERA_POSITION_WORLD);
		vec2 pano_uv = vec2(fract(atan(dir.x, -dir.z) / TAU), acos(clamp(dir.y, -1.0, 1.0)) / PI);
		vec3 sky = textureLod(horizon_panorama, pano_uv, 0.0).rgb * horizon_energy;
		ALBEDO *= 1.0 - far;
		SPECULAR *= 1.0 - far;
		NORMAL_MAP_DEPTH *= 1.0 - far;
		EMISSION = sky * far;
	}
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	FOG = vec4(fog_color, mix(1.0 - exp(-fog_density * dist), fog_sky_affect, far));
#endif
}
