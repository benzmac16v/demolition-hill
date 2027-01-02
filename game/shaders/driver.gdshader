// SPDX-License-Identifier: GPL-3.0-or-later
// A driver (see people/driver.gd). Vertex colour is the colour, its alpha the
// gloss. UV.x says what moves: 2 the arms on the wheel (UV.y runs shoulder 0
// to wrist 1), 3 the head, 4 the chest. UV2.x is how far a part sways when the
// car throws its driver about, UV2.y what it is made of (PersonShape.Stuff).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "include/person.gdshaderinc"
#include "include/glance.gdshaderinc"

instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform vec3 head_pivot = vec3(0.0);
instance uniform float steer = 0.0;
instance uniform vec2 sway = vec2(0.0);
instance uniform vec3 skin = vec3(0.5, 0.33, 0.24);
instance uniform vec3 hair = vec3(0.1, 0.06, 0.03);
instance uniform vec3 cloth = vec3(0.3);
instance uniform vec3 second = vec3(0.5);
instance uniform vec4 look = vec4(0.4, 0.5, 0.0, 0.36);  // stubble, age, cut, sleeve
instance uniform float ink = 0.0;
instance uniform vec4 arm_away = vec4(0.0);  // the left arm is out of the window: where its stump goes

const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);  // as in car_interior.gdshader
const float HEAD_HEIGHT = 0.706;              // as in driver.gd

varying vec3 local_pos;
varying flat vec2 kind;

vec3 turn(vec3 v, float angle) {
	return v * cos(angle) + cross(COLUMN, v) * sin(angle) + COLUMN * dot(COLUMN, v) * (1.0 - cos(angle));
}

void vertex() {
	local_pos = VERTEX - head_pivot;
	kind = vec2(UV.x, UV2.y);
	int part = int(UV.x + 0.5);
	if (UV2.y < 7.5 && part != 3 && UV.y < look.w) {
		VERTEX += NORMAL * 0.009 * smoothstep(0.06, 0.2, UV.y);  // sleeves hang off the arm
	}
	if (part == 2) {
		// The hands ride the rim part of the way, then shuffle.
		vec3 hand = VERTEX - wheel_pivot;
		VERTEX += (turn(hand, clamp(steer * 0.45, -0.75, 0.75)) - hand) * UV.y * UV.y;
	} else if (part == 3) {
		// Eyes on where the car is going, and a look about now and then, each
		// in their own time: at a mirror, at whoever is alongside.
		float yaw = clamp(steer * 0.16, -0.5, 0.5) + glance(TIME, dot(cloth, vec3(37.0, 11.0, 23.0)), 0.0, 0.3);
		mat2 turned = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
		VERTEX.xz = turned * (VERTEX.xz - head_pivot.xz) + head_pivot.xz;
		NORMAL.xz = turned * NORMAL.xz;
	}
	VERTEX += vec3(sway.x, -abs(sway.x) * 0.25, sway.y) * UV2.x;
	if (arm_away.w > 0.5 && part == 2 && UV.y > 0.1 && local_pos.x < 0.0) {
		VERTEX = arm_away.xyz;
	}
}

void fragment() {
	float soft = length(fwidth(local_pos));
	int stuff = int(kind.y + 0.5);
	int cut = int(look.z + 0.5);
	vec3 body = local_pos + vec3(0.0, HEAD_HEIGHT, 0.0);
	vec3 color = COLOR.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	if (stuff == 7) {
		if (int(kind.x + 0.5) == 3) {
			float blink = smoothstep(0.985, 0.995, sin(TIME * 1.3 + head_pivot.z * 50.0));
			color = person_face(local_pos, skin, hair, look.x, look.y, 0.0, blink, soft);
			ROUGHNESS = 0.55;
			SPECULAR = 0.4;
		} else {
			color = person_arm(cut, body, UV.y, look.w, cloth, second, skin, ink, soft);
			ROUGHNESS = UV.y < look.w ? 0.92 : 0.6;
		}
	} else if (stuff == 8) {
		color = person_hair(local_pos, hair, soft);
		ROUGHNESS = 0.6;
	} else if (stuff == 9) {
		color = person_shirt(cut, body, cloth, second, skin, soft);
	} else if (stuff == 10) {
		color = person_trousers(color, body, UV.y, soft);
	} else if (stuff == 14) {
		// Drawn on now and then.
		EMISSION = vec3(2.6, 0.5, 0.07) * (0.6 + 1.6 * smoothstep(0.75, 1.0, sin(TIME * 0.8 + head_pivot.z * 30.0)));
	} else {
		ROUGHNESS = mix(0.92, 0.18, COLOR.a);
		SPECULAR = mix(0.25, 0.5, COLOR.a);
		METALLIC = stuff == 13 ? 0.75 * step(0.85, COLOR.a) : 0.0;
	}
	ALBEDO = color;
}
