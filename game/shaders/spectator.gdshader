// SPDX-License-Identifier: GPL-3.0-or-later
// People in the stand, one small mesh per pose. COLOR.r says what a vertex
// belongs to (0 top, 0.25 trousers, 0.5 skin, 0.75 hair or cap, 1 shoes) and
// COLOR.g is 1 on the arms, which go up as the crowd gets excited.
// COLOR.a is half on forearms and shins, bare on some, and on long hair.
// INSTANCE_CUSTOM: rgb of the top, a = who this is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float excitement : hint_range(0.0, 1.0) = 0.0;
const float SHOULDER = 0.47;

varying vec3 local_pos;
varying flat vec4 who;
varying flat float shouting;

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
	shouting = up * step(0.3, pick(16.0));
	// Slight people and stout ones, with a belly on the stoutest.
	float build = pick(10.0);
	float torso = 1.0 - smoothstep(0.5, 0.56, VERTEX.y);
	VERTEX.x *= mix(1.0, mix(0.9, 1.16, build), torso);
	if (COLOR.r < 0.12 && COLOR.g < 0.5) {
		float off = (VERTEX.y - 0.13) / 0.11;
		VERTEX.z -= 0.09 * smoothstep(0.55, 1.0, build) * exp(-off * off) * step(VERTEX.z, 0.0);
	}
	if (COLOR.g > 0.5) {
		// Everyone has their own way to cheer: both arms up, one fist
		// pumping, clapping, or an arm held up to film it.
		float way = pick(11.0);
		float near_side = step(0.0, VERTEX.x * (pick(12.0) - 0.5));
		float raise = up * (2.4 + 0.35 * sin(beat));
		float along = smoothstep(0.05, 0.42, length(VERTEX.yz - vec2(SHOULDER, 0.0)));
		if (way > 0.85) {
			raise = near_side * up * 1.75;
		} else if (way > 0.6) {
			raise = up * 0.75;
			VERTEX.x *= 1.0 - up * along * (0.45 + 0.4 * sin(beat * 1.6));
		} else if (way > 0.35) {
			raise = near_side * up * (2.2 + 0.7 * sin(beat));
		} else if (up < 0.5) {
			// Now and then one of them points at something.
			raise = max(raise, near_side * 0.8 * smoothstep(0.9, 0.97, sin(TIME * 0.4 + who.a * 60.0)));
		}
		vec2 at = turn(VERTEX.yz - vec2(SHOULDER, 0.0), raise);
		VERTEX.yz = at + vec2(SHOULDER, 0.0);
		NORMAL.yz = turn(NORMAL.yz, raise);
	} else if (VERTEX.y > 0.56) {
		if (COLOR.a < 0.75 && COLOR.r > 0.6 && pick(13.0) > 0.35) {
			VERTEX = vec3(0.0, 0.7, 0.0);
		}
		// The whole stand follows the cars, each a little out of step.
		float yaw = 0.4 * sin(TIME * 0.45 + who.a * 1.5) + 0.35 * sin(TIME * mix(0.2, 0.6, pick(14.0)) + who.a * 70.0);
		VERTEX.xz = turn(VERTEX.xz, yaw);
		NORMAL.xz = turn(NORMAL.xz, yaw);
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
	// A cap leaves the hair colour for the beard.
	vec3 beard = mix(vec3(0.015, 0.01, 0.008), vec3(0.2, 0.11, 0.05), pick(7.0) * pick(7.0));
	if (part > 0.37 && part < 0.62 && local_pos.y > 0.56 && COLOR.g < 0.5) {
		// A face: eyes, brows and a mouth, open when shouting.
		vec2 at = vec2(abs(local_pos.x), local_pos.y);
		float front = step(local_pos.z, -0.05);
		float soft = max(fwidth(local_pos.y), 0.001);
		float bristle = step(pick(15.0), 0.3) * step(pick(13.0), 1.0) * smoothstep(0.637, 0.627, at.y + 0.35 * max(0.0, 0.03 - at.x)) * step(local_pos.z, 0.02);
		skin = mix(skin, beard, bristle * 0.85);
		skin *= 1.0 - 0.3 * front * exp(-dot((at - vec2(0.03, 0.692)) * vec2(45.0, 60.0), (at - vec2(0.03, 0.692)) * vec2(45.0, 60.0)));
		float eye = length((at - vec2(0.029, 0.688)) / vec2(0.013, 0.0075));
		skin = mix(skin, vec3(0.36), front * (1.0 - smoothstep(1.0, 1.0 + soft * 100.0, eye)));
		skin = mix(skin, vec3(0.02), front * (1.0 - smoothstep(0.0055, 0.0055 + soft, length(at - vec2(0.029, 0.688)))));
		skin = mix(skin, beard, 0.8 * front * step(abs(at.x - 0.031), 0.017) * (1.0 - smoothstep(0.003, 0.003 + soft, abs(at.y - 0.708))));
		float mouth = length((at - vec2(0.0, 0.618)) / vec2(0.021 - 0.004 * shouting, mix(0.0035, 0.014, shouting)));
		skin = mix(skin, vec3(0.09, 0.015, 0.012), front * (1.0 - smoothstep(1.0, 1.0 + soft * 90.0, mouth)));
		if (pick(17.0) < 0.14) {
			// Shades.
			skin = mix(skin, vec3(0.01), step(abs(at.y - 0.69), 0.015) * step(local_pos.z, -0.02));
		}
	}
	// Bare arms, bare shins, sleeves of another colour, a print on the chest.
	float bare = step(COLOR.a, 0.75);
	if (part < 0.12 && COLOR.g > 0.5) {
		top = mix(top, vec3(0.4, 0.39, 0.36), step(pick(18.0), 0.18));
		top = mix(top, skin, bare * step(pick(19.0), 0.45));
	} else if (part < 0.12 && cut > 0.62 && pick(20.0) < 0.5) {
		vec2 at = (local_pos.xy - vec2(0.0, 0.33)) / vec2(0.075, 0.035 + 0.03 * pick(21.0));
		vec3 ink = mix(vec3(0.55), vec3(0.45, 0.25, 0.02), step(0.5, pick(22.0)));
		top = mix(top, ink, 0.8 * step(max(abs(at.x), abs(at.y)), 1.0) * step(local_pos.z, -0.04) * step(0.3, fract(at.y * 1.4 + 0.2)));
	}
	trousers = mix(trousers, skin, bare * step(pick(23.0), 0.15));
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
