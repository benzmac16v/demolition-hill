// SPDX-License-Identifier: GPL-3.0-or-later
// The wisp off a cigarette: a tall quad on its foot that turns to the camera
// and wanders as it climbs. In the stand INSTANCE_CUSTOM says where the tip is
// from the smoker's hips, and who they are, so it goes round with their head.
shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, diffuse_lambert_wrap, specular_disabled;

#include "include/person.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float strength = 0.34;
uniform vec3 tint : source_color = vec3(0.62, 0.64, 0.68);
instance uniform vec3 wind = vec3(0.0);  // how far the top is blown, metres, world

varying flat float seed;

void vertex() {
	vec3 tip = INSTANCE_CUSTOM.xyz;
	if (INSTANCE_CUSTOM.a > 0.0) {
		float yaw = person_gaze(TIME, INSTANCE_CUSTOM.a, MODEL_MATRIX);
		tip.xz = vec2(tip.x * cos(yaw) - tip.z * sin(yaw), tip.x * sin(yaw) + tip.z * cos(yaw));
	}
	vec3 foot = (MODEL_MATRIX * vec4(tip, 1.0)).xyz;
	seed = fract(dot(foot, vec3(0.37, 0.11, 0.23)));
	vec3 aside = normalize(cross(vec3(0.0, 1.0, 0.0), CAMERA_POSITION_WORLD - foot) + vec3(1e-4, 0.0, 0.0));
	float up = UV.y;
	float drift = up * up * (0.05 * sin(TIME * 0.7 + seed * 40.0 + up * 3.0) + 0.02 * sin(TIME * 1.9 + seed * 90.0));
	vec3 at = foot + aside * (VERTEX.x * mix(0.35, 1.6, up) + drift) + vec3(0.0, VERTEX.y * (1.0 - 0.7 * min(length(wind), 1.0)), 0.0) + wind * up;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	float up = UV.y;
	float across = UV.x * 2.0 - 1.0;
	float bend = 0.55 * (texture(macro_noise, vec2(seed, up * 0.35 - TIME * 0.09)).r - 0.5) * 2.0 * up;
	float strand = exp(-pow((across - bend) * mix(5.0, 2.2, up), 2.0));
	float other = exp(-pow((across + bend * 0.8) * mix(6.0, 2.6, up), 2.0)) * 0.6;
	float ragged = 0.45 + 1.1 * texture(macro_noise, vec2(across * 0.12 + seed, up * 0.5 - TIME * 0.16)).r;
	ALBEDO = tint;
	ROUGHNESS = 1.0;
	ALPHA = clamp((strand + other) * ragged * (1.0 - up) * smoothstep(0.0, 0.05, up) * smoothstep(1.0, 0.75, abs(across)) * strength, 0.0, 1.0);
}
