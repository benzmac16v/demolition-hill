// SPDX-License-Identifier: GPL-3.0-or-later
// A torn wisp of steam or engine smoke, drawn out along the way it drifts and
// lit from any side. Its sheets (scripts/photoreal/build-dust.py) hold two
// wisps, eight stages each, and how much light gets to them from six sides.
shader_type spatial;
render_mode depth_draw_never, cull_disabled, specular_disabled, shadows_disabled;

uniform sampler2D right_left_up_cover : filter_linear_mipmap, repeat_disable;
uniform sampler2D down_front_back : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
// Metres from the camera within which a driver must be able to see through it.
uniform float clear_from = 1.0;
uniform float clear_to = 8.0;
// How far it gets before it has all mixed with the air, metres.
uniform float gone_at = 3.5;
// How thick it is: the sheets are of thin vapour.
uniform float thickness = 2.4;
// Share of light that goes straight on: steam glows a little against the sun.
uniform float onward = 0.35;

// Where it comes out, world.
instance uniform vec3 leak = vec3(0.0);

const float SHEET = 4.0;
const float STAGES = 8.0;

varying flat vec3 to_right;
varying flat vec3 to_up;
varying flat float stage;
varying flat float first_stage;
varying flat float left_over;
varying vec3 at;
varying vec3 right_left_up;
varying vec3 other_three;

void vertex() {
	float luck = fract(INSTANCE_CUSTOM.x * 1.37 + 0.5);
	float size = length(MODEL_MATRIX[1].xyz);
	vec3 along = (VIEW_MATRIX * vec4(MODEL_MATRIX[1].xyz / max(size, 0.0001), 0.0)).xyz;
	// Coming straight at the camera it has no direction: let it stand up.
	along.xy += (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xy * 0.3;
	float lean = INSTANCE_CUSTOM.x * 0.16;
	vec2 up = normalize(along.xy + vec2(0.0001));
	up = vec2(up.x * cos(lean) - up.y * sin(lean), up.x * sin(lean) + up.y * cos(lean));
	to_up = vec3(up, 0.0);
	to_right = vec3(up.y, -up.x, 0.0) * (luck < 0.5 ? 1.0 : -1.0);
	vec3 middle = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	mat4 facing = mat4(vec4(to_right * size, 0.0), vec4(to_up * size, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(middle, 1.0));
	MODELVIEW_MATRIX = facing;
	at = (facing * vec4(VERTEX, 1.0)).xyz;
	stage = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0) * (STAGES - 1.0);
	first_stage = fract(luck * 2.0) < 0.5 ? 0.0 : STAGES;
	left_over = 1.0 - smoothstep(gone_at * 0.3, gone_at, distance(MODEL_MATRIX[3].xyz, leak));
	if (left_over <= 0.0) {
		// Nothing to see: don't have it filled in.
		MODELVIEW_MATRIX = mat4(0.0);
	}
}

vec2 place(float number, vec2 uv) {
	return (vec2(mod(number, SHEET), floor(number / SHEET)) + clamp(uv, 0.01, 0.99)) / SHEET;
}

void fragment() {
	float number = floor(stage);
	vec2 now = place(first_stage + number, UV);
	vec2 next = place(first_stage + min(number + 1.0, STAGES - 1.0), UV);
	vec4 one = mix(texture(right_left_up_cover, now), texture(right_left_up_cover, next), fract(stage));
	vec3 two = mix(texture(down_front_back, now), texture(down_front_back, next), fract(stage)).rgb;
	right_left_up = one.rgb;
	other_three = two;
	float cover = (1.0 - exp(-one.a * thickness)) * COLOR.a * left_over * smoothstep(clear_from, clear_to, -at.z);
	if (cover < 0.006) {
		// Most of a picture is clear air: don't work out every lamp's light on it.
		discard;
	}
	// Soft where it meets the car.
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
	float room = at.z - behind.z / behind.w;
	ALBEDO = COLOR.rgb;
	ALPHA = min(cover, 1.0) * smoothstep(0.0, 0.45, room);
	NORMAL = normalize(mix((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, vec3(0.0, 0.0, 1.0), 0.4));
	AO = dot(one.rgb + two, vec3(1.0 / 6.0));
	ROUGHNESS = 1.0;
}

void light() {
	vec3 from = vec3(dot(LIGHT, to_right) , dot(LIGHT, to_up), LIGHT.z);
	vec3 share = from * from;
	float reaches = share.x * (from.x > 0.0 ? right_left_up.r : right_left_up.g)
		+ share.y * (from.y > 0.0 ? right_left_up.b : other_three.r)
		+ share.z * (from.z > 0.0 ? other_three.g : other_three.b);
	// Light is spread over every direction, so it never gets as bright as a
	// white wall square to the sun, except a little when looking into the sun.
	float ahead = pow(max(-dot(LIGHT, VIEW), 0.0), 6.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * reaches * (0.5 + onward * ahead) / PI;
}
