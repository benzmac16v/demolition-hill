// SPDX-License-Identifier: GPL-3.0-or-later
// Who does what in the photoreal trial's crowd: the same seed gives the same
// person near (person.gdshader) and as a flat picture far off
// (person_far.gdshader), so nobody changes as you drive past.
#include "res://shaders/include/person.gdshaderinc"

// The clips, in scripts/photoreal/crowd_poses.py's order.
const float SIT_KNEES = 0.0;
const float SIT_LAP = 1.0;
const float SIT_DRINK = 2.0;
const float SIT_FOLDED = 3.0;
const float SIT_TALK = 4.0;
const float SIT_PHONE = 5.0;
const float SIT_CHIN = 6.0;
const float SIT_BACK = 7.0;
const float SIT_ANKLE = 8.0;
const float SIT_FILM = 9.0;
const float SIT_CLAP = 10.0;
const float SIT_FIST = 11.0;
const float STAND = 12.0;
const float STAND_FOLDED = 13.0;
const float STAND_DRINK = 14.0;
const float STAND_HIPS = 15.0;
const float STAND_FILM = 16.0;
const float CHEER_ARMS = 17.0;
const float CHEER_FIST = 18.0;
const float CHEER_CLAP = 19.0;
const float CHEER_YELL = 20.0;
const float CHEER_POINT = 21.0;
const float CLIPS = 22.0;

// Seconds somebody sits one way before they shift, on average.
const float FIDGET = 26.0;

struct Habits {
	bool stands;
	// The other way round: folds the other arm, turns the other way.
	bool mirrored;
	// What they did before, what they do now, and how far they've got from
	// one to the other, 0-1.
	float before;
	float idle;
	float settled;
	float cheer;
	// 0-1: how far they have gone to cheering.
	float up;
};

float pick(float seed, float n) {
	return fract(sin(seed * 91.7 + n * 17.3) * 4375.85);
}

// These two the game decides (PhotorealCrowd.somebody), so the number says it
// outright: pick() comes out differently there, with more decimals.
bool is_up(float seed) {
	return seed < 0.07;
}

bool is_mirrored(float seed) {
	return fract(seed * 50.0) < 0.5;
}

float sits_how(float at) {
	return at < 0.17 ? SIT_KNEES : (at < 0.32 ? SIT_LAP : (at < 0.48 ? SIT_DRINK : (at < 0.62 ? SIT_FOLDED : (at < 0.74 ? SIT_TALK
		: (at < 0.79 ? SIT_PHONE : (at < 0.86 ? SIT_CHIN : (at < 0.91 ? SIT_BACK : (at < 0.97 ? SIT_ANKLE : SIT_FILM))))))));
}

float stands_how(float at) {
	return at < 0.28 ? STAND : (at < 0.5 ? STAND_FOLDED : (at < 0.72 ? STAND_DRINK : (at < 0.93 ? STAND_HIPS : STAND_FILM)));
}

bool is_on_feet(float clip) {
	return clip >= STAND;
}

// `about`: on their feet away from the stand.
Habits habits_of(float seed, bool about, float excitement, float rush, float time) {
	Habits h;
	h.stands = about || is_up(seed);
	h.mirrored = is_mirrored(seed);
	// The keen ones are up first; at full pelt nearly everyone is, and it runs
	// along the stand as the cars go by. A few never are.
	float stirred = about ? 0.0 : max(excitement, excitement * 0.4 + 0.65 * rush);
	float keen = 0.14 + pick(seed, 2.0) * 0.92;
	h.up = smoothstep(keen, keen + 0.16, stirred);
	float way = pick(seed, 11.0);
	// Plenty clap or shake a fist where they sit.
	h.cheer = way < 0.24 && !h.stands ? SIT_CLAP : (way < 0.36 && !h.stands ? SIT_FIST : (way < 0.52 ? CHEER_CLAP : (way < 0.7 ? CHEER_ARMS
		: (way < 0.84 ? CHEER_FIST : (way < 0.92 ? CHEER_YELL : CHEER_POINT)))));
	// Everyone has a way they mostly sit, and shifts now and then.
	float span = FIDGET * mix(0.6, 1.5, pick(seed, 22.0));
	float turn = time / span + pick(seed, 23.0) * 40.0;
	float count = floor(turn);
	float now = pick(seed, 24.0 + mod(count, 61.0)) < 0.45 ? pick(seed, 21.0) : pick(seed, 100.0 + mod(count, 53.0));
	float then = pick(seed, 24.0 + mod(count - 1.0, 61.0)) < 0.45 ? pick(seed, 21.0) : pick(seed, 100.0 + mod(count - 1.0, 53.0));
	h.idle = h.stands ? stands_how(now) : sits_how(now);
	h.before = h.stands ? stands_how(then) : sits_how(then);
	h.settled = smoothstep(0.0, 1.0, fract(turn) * span / 1.3);
	return h;
}

// How far someone turns their head after the cars: less if they're busy.
float watches(float clip) {
	return clip == SIT_PHONE ? 0.05 : (clip == SIT_TALK || clip == SIT_CHIN ? 0.35 : 0.8);
}

// How much light gets in to a row: it comes from the open front, so it goes
// down toward the back, under the roof.
float crowd_sky(float seat_height, bool about) {
	float row = about ? 0.0 : clamp((seat_height - 1.2) / 3.2, 0.0, 1.0);
	return mix(1.0, 0.62, row);
}

// What colour trousers someone came in. `cloth`: 1 on them, 0 elsewhere.
vec3 trousers_of(vec3 albedo, float cloth, float who) {
	float other = pick(who, 9.0);
	float much = mix(0.45, 1.35, pick(who, 10.0));
	vec3 cut = other < 0.6 ? vec3(1.0) : (other < 0.75 ? vec3(0.5, 0.48, 0.46) : (other < 0.88 ? vec3(1.15, 1.0, 0.8) : vec3(0.9, 0.95, 0.85)));
	return mix(albedo, albedo * cut * much, cloth);
}

// Hair: lighter, darker, warmer, or gone grey, than it was painted.
vec3 hair_of(vec3 albedo, float who) {
	float tone = pick(who, 7.0);
	vec3 dull = vec3(dot(albedo, vec3(0.3, 0.55, 0.15)));
	return tone < 0.3 ? albedo * 0.5 : (tone < 0.62 ? albedo : (tone < 0.8 ? albedo * vec3(1.45, 1.3, 1.1) : (tone < 0.9 ? dull * 1.5 : albedo * vec3(1.3, 0.9, 0.7))));
}

// Some have seen more sun than others; some are pinker.
vec3 skin_of(vec3 albedo, float who) {
	return albedo * mix(vec3(0.74, 0.69, 0.66), vec3(1.1, 1.08, 1.06), pick(who, 6.0)) * mix(vec3(1.0), vec3(1.03, 0.93, 0.9), pick(who, 13.0));
}
