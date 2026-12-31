// SPDX-License-Identifier: GPL-3.0-or-later
// Who does what in the photoreal trial's crowd: the same seed gives the same
// person near (person.gdshader) and as a flat picture far off
// (person_far.gdshader), so nobody changes as you drive past.
#include "res://shaders/include/person.gdshaderinc"

const float SIT = 0.0;
const float SIT_CLAP = 1.0;
const float STAND = 2.0;
const float STAND_CHEER = 3.0;
const float STAND_CLAP = 4.0;
const float SIT_BACK = 5.0;
const float SIT_TALK = 6.0;
const float STAND_HIPS = 7.0;

struct Habits {
	bool stands;
	// The other way round: folds the other arm, turns the other way.
	bool mirrored;
	float idle;
	float cheer;
	// 0-1: how far they have gone from one to the other.
	float up;
};

float pick(float seed, float n) {
	return fract(sin(seed * 91.7 + n * 17.3) * 4375.85);
}

// `about`: on their feet away from the stand.
Habits habits_of(float seed, bool about, float excitement, float rush) {
	Habits h;
	h.stands = about || pick(seed, 30.0) < 0.13;
	h.mirrored = pick(seed, 40.0) < 0.5;
	// The keen ones are up first; at full pelt nearly everyone is. It runs
	// along the stand as the cars go by.
	float stirred = about ? 0.0 : max(excitement, excitement * 0.4 + 0.65 * rush);
	float keen = 0.12 + pick(seed, 2.0) * 0.72;
	h.up = smoothstep(keen, keen + 0.22, stirred);
	float way = pick(seed, 11.0);
	h.cheer = way < 0.36 ? (h.stands ? STAND_CLAP : SIT_CLAP) : (way < 0.6 ? STAND_CLAP : STAND_CHEER);
	float habit = pick(seed, 21.0);
	float sits = habit < 0.45 ? SIT : (habit < 0.75 ? SIT_BACK : SIT_TALK);
	h.idle = h.stands ? (habit < 0.5 ? STAND : STAND_HIPS) : sits;
	return h;
}

// How much of the sky gets to someone, by how high on them it is and how far
// back under the roof they sit. The seat is the origin.
float crowd_sky(float up_them, float seat_height, bool about) {
	float row = about ? 0.0 : clamp((seat_height - 1.2) / 3.2, 0.0, 1.0);
	return mix(about ? 0.7 : 0.32, 1.0, smoothstep(-0.5, 0.65, up_them)) * mix(1.0, 0.68, row);
}

// What colour trousers someone came in. `denim`: how much of this is jeans.
vec3 trousers_of(vec3 albedo, float denim, float who) {
	float other = pick(who, 9.0);
	// Jeans fade in patches; other cloth hardly does.
	float grey = mix(dot(albedo, vec3(0.3, 0.55, 0.15)), 0.06, 0.6);
	vec3 cut = other < 0.62 ? vec3(0.42) : (other < 0.8 ? vec3(1.75, 1.35, 0.85) : vec3(0.95, 0.95, 0.7));
	return mix(albedo, grey * cut, denim * step(0.42, other));
}

// Sleeves, gloves and leggings on what's bare in summer.
vec3 wrapped_up(vec3 dye, float seed) {
	vec3 wool = pick(seed, 70.0) < 0.5 ? dye * 0.55 : vec3(0.035, 0.036, 0.042);
	return wool * mix(0.7, 1.2, pick(seed, 71.0));
}
