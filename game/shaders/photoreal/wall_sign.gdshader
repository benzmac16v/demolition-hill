// SPDX-License-Identifier: GPL-3.0-or-later
// A sponsor's sign painted by hand on the concrete barrier, worn off where the
// wall is broken and under the same dirt, for the photoreal trial. The gantry's banner is
// printed vinyl instead. INSTANCE_CUSTOM as in wall_sign.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/photoreal/wall_common.gdshaderinc"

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
		Wall w = bare_wall(at, 0.5);
		// Brushed on thin: gone where the concrete has, worn on high spots.
		float old = sign_data.y;
		float loss = w.broken * 0.55 + (w.height - 0.45) * 0.5 + wall_noise(at * vec2(0.42, 0.5) + sign_data.z) * 0.55 + wall_noise(at * 3.4) * 0.3;
		float gone = smoothstep(0.98, 1.06, loss + old * 0.3);
		float faded = wall_noise(at * vec2(0.3, 0.9) + sign_data.z);
		vec3 weathered = mix(paint, vec3(dot(paint, vec3(0.33))) + 0.03, 0.12 + old * 0.3) * mix(0.7, 1.05, faded);
		float edge = min(min(UV.x, 1.0 - UV.x) * size.x, min(UV.y, 1.0 - UV.y) * size.y);
		gone = max(gone, smoothstep(0.012, 0.0, edge + (faded - 0.5) * 0.02));
		w.albedo = mix(weathered * mix(0.85, 1.0, w.ao), w.albedo, gone);
		w.roughness = mix(0.58, w.roughness, gone);
		w.bump *= mix(0.75, 1.0, gone);
		dirty_wall(w, at, 0.5, top);
		ALBEDO = w.albedo;
		ROUGHNESS = w.roughness;
		SPECULAR = w.specular;
		AO = w.ao;
		NORMAL = normalize((VIEW_MATRIX * vec4(facing + tangent * w.bump.x + vec3(0.0, w.bump.y, 0.0), 0.0)).xyz);
	}
}
