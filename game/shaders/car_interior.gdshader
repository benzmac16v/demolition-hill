// SPDX-License-Identifier: GPL-3.0-or-later
// A car's cab and its driver, one mesh and one draw call. Vertex colour is
// the colour, its alpha the gloss. UV.x says what moves: 1 the steering
// wheel, 2 the arms (UV.y runs shoulder 0 to hand 1), 3 the head, 4 the chest. UV2.x is
// how far a part sways when the car throws its driver about.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform vec3 head_pivot = vec3(0.0);
instance uniform float steer = 0.0;             // steering wheel angle, radians
instance uniform vec2 sway = vec2(0.0);         // sideways and fore-aft, metres

// The steering column leans back toward the driver.
const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);

varying vec3 local_pos;

vec3 turn(vec3 v, float angle) {
	return v * cos(angle) + cross(COLUMN, v) * sin(angle) + COLUMN * dot(COLUMN, v) * (1.0 - cos(angle));
}

void vertex() {
	local_pos = VERTEX;
	int part = int(UV.x + 0.5);
	if (part == 1) {
		VERTEX = wheel_pivot + turn(VERTEX - wheel_pivot, steer);
		NORMAL = turn(NORMAL, steer);
	} else if (part == 2) {
		// The hands ride the rim part of the way, then shuffle.
		vec3 hand = VERTEX - wheel_pivot;
		VERTEX += (turn(hand, clamp(steer * 0.45, -0.75, 0.75)) - hand) * UV.y * UV.y;
	}
	if (part == 3) {
		// Eyes on where the car is going, and never quite still.
		float yaw = clamp(steer * 0.16, -0.5, 0.5) + 0.05 * sin(TIME * 0.9 + head_pivot.z * 40.0);
		mat2 look = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
		VERTEX.xz = look * (VERTEX.xz - head_pivot.xz) + head_pivot.xz;
		NORMAL.xz = look * NORMAL.xz;
	}
	VERTEX += vec3(sway.x, -abs(sway.x) * 0.25, sway.y) * UV2.x;
}

void fragment() {
	vec3 n = abs(NORMAL);
	float grime = texture(macro_noise, local_pos.xz * 0.9 + local_pos.y * 0.7).r;
	float weave = texture(macro_noise, vec2(local_pos.x + local_pos.z, local_pos.y) * 5.0).r;
	ALBEDO = COLOR.rgb * mix(mix(0.65, 1.15, grime * 0.6 + weave * 0.4), 1.0, COLOR.a);
	ROUGHNESS = mix(0.9, 0.12, COLOR.a);
	SPECULAR = mix(0.25, 0.5, COLOR.a);
}
