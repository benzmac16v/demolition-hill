// SPDX-License-Identifier: GPL-3.0-or-later
// A billowing puff of dust that light falls into from any side. Its sheets
// (scripts/photoreal/build-dust.py) hold 16 stages of it and, for each, how
// much light gets to what's seen from right, left, above, below, front, back.
shader_type spatial;
render_mode depth_draw_never, cull_disabled, specular_disabled, shadows_disabled;

uniform sampler2D right_left_up_cover : filter_linear_mipmap, repeat_disable;
uniform sampler2D down_front_back : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

const float SHEET = 4.0;
const float LAST = 15.0;
// Dust throws most light onward: bright against the sun, plain with it.
const float ONWARD = 2.2;

varying flat vec3 to_right;
varying flat vec3 to_up;
varying flat float stage;
varying vec3 at;
varying vec3 right_left_up;
varying vec3 other_three;

void vertex() {
	float turn = INSTANCE_CUSTOM.x;
	float size = length(MODEL_MATRIX[0].xyz);
	to_right = vec3(cos(turn), sin(turn), 0.0);
	to_up = vec3(-sin(turn), cos(turn), 0.0);
	vec3 middle = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	mat4 facing = mat4(vec4(to_right * size, 0.0), vec4(to_up * size, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(middle, 1.0));
	MODELVIEW_MATRIX = facing;
	at = (facing * vec4(VERTEX, 1.0)).xyz;
	stage = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0) * LAST;
}

vec2 place(float number, vec2 uv) {
	return (vec2(mod(number, SHEET), floor(number / SHEET)) + clamp(uv, 0.01, 0.99)) / SHEET;
}

void fragment() {
	float number = floor(stage);
	vec2 now = place(number, UV);
	vec2 next = place(min(number + 1.0, LAST), UV);
	vec4 one = mix(texture(right_left_up_cover, now), texture(right_left_up_cover, next), fract(stage));
	vec3 two = mix(texture(down_front_back, now), texture(down_front_back, next), fract(stage)).rgb;
	right_left_up = one.rgb;
	other_three = two;
	// Thin out where it meets something solid, and at the lens.
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
	float room = at.z - behind.z / behind.w;
	ALBEDO = COLOR.rgb;
	// Thin right to the edge, so one puff alone has no outline.
	float round_off = 1.0 - smoothstep(0.25, 0.95, length(UV - 0.5) * 2.0);
	ALPHA = one.a * one.a * round_off * COLOR.a * smoothstep(0.0, 1.0, room) * smoothstep(0.6, 3.0, -at.z);
	NORMAL = normalize(mix((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, vec3(0.0, 0.0, 1.0), 0.4));
	AO = dot(one.rgb + two, vec3(1.0 / 6.0));
	ROUGHNESS = 1.0;
}

void light() {
	vec3 from = vec3(dot(LIGHT, to_right), dot(LIGHT, to_up), LIGHT.z);
	vec3 share = from * from;
	float reaches = share.x * (from.x > 0.0 ? right_left_up.r : right_left_up.g)
		+ share.y * (from.y > 0.0 ? right_left_up.b : other_three.r)
		+ share.z * (from.z > 0.0 ? other_three.g : other_three.b);
	float onward = pow(max(-dot(LIGHT, VIEW), 0.0), 6.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * reaches * mix(0.55, ONWARD, onward) / PI;
}
