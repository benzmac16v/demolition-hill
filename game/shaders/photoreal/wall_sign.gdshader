// SPDX-License-Identifier: GPL-3.0-or-later
// A sponsor's sign on sheets of tin, screwed to the concrete barrier and under
// the same dirt, for the photoreal trial (most are painted on the wall itself,
// see wall.gdshader). The gantry's banner is printed vinyl instead.
// INSTANCE_CUSTOM as in the other wall_sign.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/photoreal/wall_common.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float rows = 8.0;
uniform float top = 1.1;
uniform float middle = 0.594;
uniform vec2 size = vec2(6.4, 0.86);

varying vec3 world_pos;
varying vec3 world_normal;
varying float above;
varying flat vec3 sign_data;

void vertex() {
	sign_data = INSTANCE_CUSTOM.xyz;
	above = VERTEX.y + middle;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 facing = normalize(world_normal);
	vec3 tangent = normalize(vec3(facing.z, 0.0, -facing.x));
	vec2 at = vec2(dot(world_pos, tangent), above);
	vec2 uv = vec2(UV.x, (sign_data.x + mix(0.005, 0.995, UV.y)) / rows);
	vec3 paint = texture(signs, uv).rgb;
	if (sign_data.y < 0.01) {
		// Vinyl, laced up tight: a slow ripple, sun-faded.
		float ripple = wall_noise(UV * vec2(0.9, 0.25));
		float beyond = wall_noise((UV + vec2(0.006, 0.0)) * vec2(0.9, 0.25));
		ALBEDO = mix(paint, vec3(dot(paint, vec3(0.33))), 0.12) * mix(0.82, 1.0, ripple);
		ROUGHNESS = mix(0.42, 0.2, dh_wet);
		NORMAL = normalize((VIEW_MATRIX * vec4(facing + tangent * (ripple - beyond) * 4.0, 0.0)).xyz);
	} else {
		// Sheets of tin, lettered by hand, screwed to the concrete.
		float old = sign_data.y;
		Wall w = bare_wall(at, 0.5);
		float fine = wall_noise(at * 3.4 + sign_data.z);
		float sheet = fract(UV.x * 3.0);
		float seam = min(sheet, 1.0 - sheet) * size.x / 3.0;
		float rim = min(seam, min(UV.y, 1.0 - UV.y) * size.y);
		vec2 screw = vec2((abs(seam - 0.04)), abs(abs(UV.y - 0.5) - 0.44) * size.y);
		float bolt = length(screw);
		float eaten = wall_noise(at * vec2(0.5, 0.6) + sign_data.z) * 0.6 + fine * 0.35 + smoothstep(0.09, 0.0, rim) * 0.2 + smoothstep(0.07, 0.0, bolt) * 0.25 + old * 0.12;
		float gone = smoothstep(0.79, 0.83, eaten);
		float run = smoothstep(0.5, 0.75, wall_noise(vec2(at.x * 3.3 + sign_data.z, at.y * 0.12))) * smoothstep(0.0, 0.6, UV.y);
		float faded = wall_noise(at * vec2(0.3, 0.9) + sign_data.z);
		paint = mix(paint, vec3(dot(paint, vec3(0.33))) + 0.03, 0.1 + old * 0.3) * mix(0.7, 1.05, faded);
		vec3 rust = mix(vec3(0.06, 0.026, 0.016), vec3(0.26, 0.11, 0.05), wall_noise(at * 5.1));
		w.albedo = mix(paint, paint * vec3(0.55, 0.38, 0.27), run * 0.6);
		w.albedo = mix(w.albedo, rust, gone);
		w.albedo *= mix(0.3, 1.0, smoothstep(0.001, 0.006, seam));
		w.albedo = mix(w.albedo, vec3(0.2, 0.19, 0.18), smoothstep(0.011, 0.008, bolt));
		w.roughness = mix(0.5, 0.88, gone);
		w.specular = 0.4;
		w.height = 0.6;
		w.ao = 1.0;
		// Buckled between its screws.
		float buckle = wall_noise(at * vec2(0.35, 0.3) + sign_data.z);
		w.bump = vec2(wall_noise((at + vec2(0.06, 0.0)) * vec2(0.35, 0.3) + sign_data.z) - buckle, wall_noise((at + vec2(0.0, 0.06)) * vec2(0.35, 0.3) + sign_data.z) - buckle) * 1.1;
		dirty_wall(w, at, 0.5, top, 1.0);
		ALBEDO = w.albedo;
		ROUGHNESS = w.roughness;
		SPECULAR = w.specular;
		AO = w.ao;
		AO_LIGHT_AFFECT = 0.3;
		NORMAL = normalize((VIEW_MATRIX * vec4(facing + tangent * w.bump.x + vec3(0.0, w.bump.y, 0.0), 0.0)).xyz);
	}
	IRRADIANCE = ground_light(world_pos, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
