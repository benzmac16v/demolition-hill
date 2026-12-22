// SPDX-License-Identifier: GPL-3.0-or-later
// People in the stand, one small mesh per pose. COLOR.r says what a vertex
// belongs to (0 top, 0.25 trousers, 0.5 skin, 0.75 hair or cap, 1 shoes) and
// COLOR.g is 1 on the arms, which go up as the crowd gets excited.
// INSTANCE_CUSTOM: rgb of the top, a = who this is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float excitement : hint_range(0.0, 1.0) = 0.0;
const float SHOULDER = 0.47;

varying vec3 local_pos;
varying flat vec4 who;

float pick(float n) {
	return fract(sin(who.a * 91.7 + n * 17.3) * 4375.85);
}

vec2 turn(vec2 yz, float a) {
	return vec2(yz.x * cos(a) - yz.y * sin(a), yz.x * sin(a) + yz.y * cos(a));
}

void vertex() {
	local_pos = VERTEX;
	who = INSTANCE_CUSTOM;
	float beat = TIME * mix(6.0, 10.0, pick(1.0)) + who.a * 40.0;
	// The keen ones are up first; at full pelt nearly everyone is.
	float up = smoothstep(pick(2.0) * 0.8, pick(2.0) * 0.8 + 0.25, excitement);
	if (COLOR.g > 0.5) {
		float raise = up * (2.4 + 0.35 * sin(beat));
		vec2 at = turn(VERTEX.yz - vec2(SHOULDER, 0.0), raise);
		VERTEX.yz = at + vec2(SHOULDER, 0.0);
		NORMAL.yz = turn(NORMAL.yz, raise);
	}
	// Nobody sits quite still.
	float height = max(VERTEX.y, 0.0);
	VERTEX.x += height * 0.05 * sin(TIME * 0.7 + who.a * 50.0);
	VERTEX.z += height * 0.04 * sin(TIME * 0.5 + who.a * 80.0);
	VERTEX.y += up * 0.06 * abs(sin(beat * 0.5)) * step(0.0, VERTEX.y);
}

void fragment() {
	float part = COLOR.r;
	vec3 top = who.rgb;
	// Plaid shirts, striped ones, and jackets left open over a pale shirt.
	float cut = pick(3.0);
	if (cut < 0.3) {
		vec2 check = step(0.5, fract(vec2(local_pos.x, local_pos.y) * 11.0));
		top *= 1.0 - 0.32 * (check.x + check.y);
	} else if (cut < 0.37) {
		top = mix(top, vec3(0.7), step(0.7, fract(local_pos.y * 13.0)) * 0.4);
	} else if (cut < 0.62) {
		top = mix(vec3(0.6, 0.58, 0.54), top, max(step(0.035 + 0.05 * local_pos.y, abs(local_pos.x)), step(-0.02, local_pos.z)));
	}
	vec3 trousers = mix(vec3(0.05, 0.08, 0.16), pick(4.0) < 0.5 ? vec3(0.03) : vec3(0.22, 0.17, 0.11), step(0.55, pick(5.0)));
	float tone = pick(6.0);
	vec3 skin = mix(vec3(0.09, 0.045, 0.025), vec3(0.6, 0.36, 0.25), sqrt(tone));
	vec3 hair = mix(vec3(0.015, 0.01, 0.008), vec3(0.2, 0.11, 0.05), pick(7.0) * pick(7.0));
	hair = mix(hair, vec3(0.4), step(0.85, pick(8.0)));
	// Caps carry an arbitrary bright colour instead.
	hair = mix(hair, mix(vec3(0.3, 0.03, 0.02), vec3(0.04, 0.09, 0.2), step(0.5, pick(9.0))), COLOR.b);
	vec3 albedo = top;
	albedo = mix(albedo, trousers, step(0.12, part));
	albedo = mix(albedo, skin, step(0.37, part));
	albedo = mix(albedo, hair, step(0.62, part));
	albedo = mix(albedo, vec3(0.03), step(0.87, part));
	ALBEDO = albedo;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	// Folds of cloth shade themselves a little toward the lap.
	AO = mix(0.6, 1.0, smoothstep(-0.1, 0.35, local_pos.y));
	AO_LIGHT_AFFECT = 0.4;
}
