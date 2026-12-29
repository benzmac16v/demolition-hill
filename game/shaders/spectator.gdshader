// SPDX-License-Identifier: GPL-3.0-or-later
// People in the stand, a mesh for each of the cast (see track/spectators.gd).
// UV.x is the limb: 0 legs, 2 an arm (UV.y runs shoulder 0 to wrist 1), 3 the
// head, 4 the trunk, 5 the arm that holds a drink, 6 one that waves a flag. UV2.y is what a surface is
// (PersonShape.Stuff). INSTANCE_CUSTOM: rgb of the top, a = who this is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "include/person.gdshaderinc"

uniform float excitement : hint_range(0.0, 1.0) = 0.0;
// As in spectators.gd.
const vec2 SHOULDER = vec2(0.462, 0.012);
const vec2 ELBOW = vec2(0.195, 0.035);
const float HEAD_HEIGHT = 0.668;
const float POLE = 0.17;

varying vec3 local_pos;
varying flat vec2 kind;
varying flat vec4 who;
varying flat float shouting;

float pick(float n) {
	return fract(sin(who.a * 91.7 + n * 17.3) * 4375.85);
}

vec2 turn(vec2 yz, float a) {
	return vec2(yz.x * cos(a) - yz.y * sin(a), yz.x * sin(a) + yz.y * cos(a));
}

int cut_of() {
	float roll = pick(3.0);
	return roll < 0.2 ? 0 : (roll < 0.42 ? 1 : (roll < 0.53 ? 2 : (roll < 0.7 ? 3 : (roll < 0.8 ? 4 : (roll < 0.87 ? 5 : (roll < 0.93 ? 6 : 7))))));
}

float sleeve_of(int cut) {
	if (cut == 4 || cut == 5) {
		return 0.0;
	}
	return cut == 1 || cut == 2 ? (pick(19.0) < 0.5 ? 0.62 : 0.95) : 0.36;
}

void vertex() {
	local_pos = VERTEX;
	kind = vec2(UV.x, UV2.y);
	who = INSTANCE_CUSTOM;
	int part = int(UV.x + 0.5);
	float beat = TIME * mix(6.0, 10.0, pick(1.0)) + who.a * 40.0;
	// The keen ones are up first; at full pelt nearly everyone is.
	// It runs along the stand as the cars go by.
	float stirred = max(excitement, excitement * 0.4 + 0.65 * person_rush(MODEL_MATRIX));
	float up = smoothstep(pick(2.0) * 0.8, pick(2.0) * 0.8 + 0.25, stirred);
	shouting = up * step(0.3, pick(16.0));
	if (UV2.y > 16.5) {
		// The flag's cloth, rippling out from the pole.
		float out_from_pole = max(VERTEX.x - POLE, 0.0);
		float ripple = sin(out_from_pole * 16.0 - TIME * 9.0 + who.a * 60.0);
		VERTEX.z += ripple * out_from_pole * 0.16;
		NORMAL = normalize(NORMAL + vec3(-cos(out_from_pole * 16.0 - TIME * 9.0 + who.a * 60.0) * 0.8 * sign(NORMAL.z), 0.0, 0.0));
	}
	if (part == 2 || part == 5 || part == 6) {
		if (UV2.y < 7.5 && UV.y < sleeve_of(cut_of())) {
			VERTEX += NORMAL * 0.008 * smoothstep(0.06, 0.2, UV.y);
		}
		float upper = 0.0;
		float lower = 0.0;
		if (part == 6) {
			// Swung to and fro, higher the more there is to cheer.
			float swing = sin(TIME * mix(1.6, 2.6, pick(24.0)) + who.a * 90.0);
			upper = mix(0.35, 1.9, up) + swing * mix(0.12, 0.3, up);
			lower = -mix(0.35, 1.7, up);
		} else if (part == 5) {
			// A sip now and then, or held up high.
			float sip = smoothstep(0.8, 0.92, sin(TIME * mix(0.25, 0.5, pick(24.0)) + who.a * 90.0)) * (1.0 - up);
			upper = 0.9 * sip + up * (2.0 + 0.2 * sin(beat));
			lower = 0.85 * sip - 1.35 * up;
			VERTEX.x -= sip * 0.13 * smoothstep(0.5, 1.0, UV.y);
		} else {
			// Everyone has their own way to cheer: both arms up, one fist
			// pumping, clapping, or an arm held up to film it.
			float way = pick(11.0);
			float near_side = step(0.0, VERTEX.x * (pick(12.0) - 0.5));
			upper = up * (2.4 + 0.35 * sin(beat));
			lower = -0.6 * up;
			if (way > 0.85) {
				upper = near_side * up * 1.75;
			} else if (way > 0.6) {
				upper = up * 0.75;
				lower = up * 0.3;
				VERTEX.x *= 1.0 - up * smoothstep(0.4, 1.0, UV.y) * (0.45 + 0.4 * sin(beat * 1.6));
			} else if (way > 0.35) {
				upper = near_side * up * (2.2 + 0.7 * sin(beat));
				lower *= near_side;
			} else if (up < 0.5) {
				// Now and then one of them points at something.
				upper = max(upper, near_side * 0.8 * smoothstep(0.9, 0.97, sin(TIME * 0.4 + who.a * 60.0)));
			}
		}
		float fore = lower * smoothstep(0.42, 0.58, UV.y);
		VERTEX.yz = turn(VERTEX.yz - ELBOW, fore) + ELBOW;
		VERTEX.yz = turn(VERTEX.yz - SHOULDER, upper) + SHOULDER;
		NORMAL.yz = turn(NORMAL.yz, fore + upper);
	} else if (part == 3) {
		float yaw = person_gaze(TIME, who.a, MODEL_MATRIX);
		VERTEX.xz = turn(VERTEX.xz, yaw);
		NORMAL.xz = turn(NORMAL.xz, yaw);
	}
	// Slight people and broad ones.
	VERTEX.x *= mix(1.0, mix(0.94, 1.08, pick(10.0)), 1.0 - smoothstep(0.5, 0.56, local_pos.y));
	// Nobody sits quite still.
	float height = max(VERTEX.y, 0.0);
	VERTEX.x += height * 0.05 * sin(TIME * 0.7 + who.a * 50.0);
	VERTEX.z += height * 0.04 * sin(TIME * 0.5 + who.a * 80.0);
	VERTEX.y += up * 0.06 * abs(sin(beat * 0.5)) * step(0.0, VERTEX.y);
}

void fragment() {
	float soft = length(fwidth(local_pos));
	int stuff = int(kind.y + 0.5);
	int part = int(kind.x + 0.5);
	int cut = cut_of();
	// Pale and sunburnt to dark, with hair to match.
	float tone = pick(6.0);
	vec3 skin = mix(vec3(0.11, 0.055, 0.035), vec3(0.62, 0.38, 0.28), sqrt(tone));
	vec3 hair = mix(vec3(0.014, 0.011, 0.01), pick(7.0) < 0.35 ? vec3(0.36, 0.23, 0.09) : (pick(7.0) < 0.5 ? vec3(0.23, 0.075, 0.022) : vec3(0.1, 0.055, 0.025)), step(0.3, tone));
	hair = mix(hair, vec3(0.32, 0.3, 0.28), step(0.84, pick(8.0)));
	vec3 second = pick(22.0) < 0.5 ? vec3(0.5, 0.48, 0.43) : (pick(22.0) < 0.75 ? vec3(0.5, 0.3, 0.03) : vec3(0.02));
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	vec3 color = COLOR.rgb;
	if (stuff == 7) {
		if (part == 3) {
			float blink = smoothstep(0.985, 0.995, sin(TIME * 1.3 + who.a * 50.0));
			color = person_face(local_pos - vec3(0.0, HEAD_HEIGHT, 0.0), skin, hair, 0.5 * pick(15.0), pick(8.0), shouting, blink, soft);
			ROUGHNESS = 0.6;
		} else {
			float sleeve = sleeve_of(cut);
			color = person_arm(cut, local_pos, UV.y, sleeve, who.rgb, second, skin, step(0.82, pick(20.0)), soft);
			ROUGHNESS = UV.y < sleeve ? 0.92 : 0.65;
		}
	} else if (stuff == 8) {
		color = person_hair(local_pos - vec3(0.0, HEAD_HEIGHT, 0.0), hair, soft);
		ROUGHNESS = 0.65;
	} else if (stuff == 9) {
		color = person_shirt(cut, local_pos, who.rgb, second, skin, soft);
	} else if (stuff == 10) {
		vec3 trousers = pick(5.0) < 0.6 ? vec3(0.05, 0.085, 0.17) : (pick(4.0) < 0.5 ? vec3(0.022) : vec3(0.19, 0.145, 0.09));
		// Cut-offs on some, with a frayed edge.
		float leg = pick(23.0) < 0.2 ? step(0.44 + 0.01 * sin(local_pos.x * 400.0), UV.y) : 0.0;
		color = mix(person_trousers(trousers, local_pos, UV.y, soft), skin, leg);
	} else if (stuff == 11) {
		color = mix(vec3(0.05, 0.032, 0.02), vec3(0.4, 0.39, 0.37), step(0.72, pick(25.0)));
	} else if (stuff == 15) {
		vec3 main = pick(9.0) < 0.3 ? vec3(0.3, 0.025, 0.02) : (pick(9.0) < 0.55 ? vec3(0.02, 0.05, 0.16) : (pick(9.0) < 0.75 ? vec3(0.03, 0.1, 0.05) : vec3(0.025)));
		color = mix(main, vec3(0.5, 0.48, 0.43), COLOR.g * step(0.35, pick(26.0)));
		// Felt, not foam.
		vec3 felt = pick(9.0) < 0.5 ? vec3(0.24, 0.16, 0.085) : (pick(9.0) < 0.8 ? vec3(0.025, 0.022, 0.02) : vec3(0.42, 0.37, 0.28));
		color = mix(color, mix(felt, vec3(0.05, 0.03, 0.02), COLOR.g), COLOR.b);
	} else if (stuff == 17) {
		// Plain, chequered or striped.
		vec2 on = local_pos.xy - vec2(POLE, 0.72);
		vec3 dye = pick(27.0) < 0.4 ? vec3(0.45, 0.02, 0.02) : (pick(27.0) < 0.7 ? vec3(0.02, 0.07, 0.3) : vec3(0.55, 0.33, 0.02));
		float pale = pick(28.0) < 0.45 ? mod(floor(on.x / 0.095) + floor(on.y / 0.095), 2.0) : step(0.5, fract(on.y / 0.22)) * step(pick(28.0), 0.8);
		color = mix(pick(28.0) < 0.45 ? vec3(0.02) : dye, vec3(0.6, 0.58, 0.54), pale);
		BACKLIGHT = color * 0.5;
	} else if (stuff == 14) {
		EMISSION = vec3(2.6, 0.5, 0.07);
	} else {
		ROUGHNESS = mix(0.92, 0.2, COLOR.a);
		METALLIC = stuff == 13 ? 0.75 * step(0.85, COLOR.a) : 0.0;
	}
	ALBEDO = color;
	// Laps, and the backs of the row in front, keep the light off.
	AO = mix(0.6, 1.0, smoothstep(-0.1, 0.35, local_pos.y));
	AO_LIGHT_AFFECT = 0.4;
}
