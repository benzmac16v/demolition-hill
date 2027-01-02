// SPDX-License-Identifier: GPL-3.0-or-later
// Who does what in the photoreal trial's crowd. CrowdMind decides it and keeps
// it in a texture, a row for everybody, so the same person does the same near
// (person.gdshader) and as a flat picture far off (person_far.gdshader).
#include "res://shaders/include/person.gdshaderinc"
#include "res://shaders/include/glance.gdshaderinc"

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

// Three dots for each person: the move they're at, the one after it, and when
// that begins. A move is (the row it goes from, the row it goes to, when it
// began, how much of it goes by in a second), and one that goes round and
// round has that last number below zero.
uniform sampler2D minds : filter_nearest, repeat_disable;
// TIME starts again after this long; the texture's times do with it.
const float ROLLOVER = 3600.0;

// Where the cars were a moment ago, for those who are slow to follow.
global uniform vec4 dh_watched_late;

struct Doing {
	// Rows of the motions for the move they're at and for the next.
	vec2 rows;
	// 0-1: how far they've got from the one to the other.
	float over;
	// Whose light, as the numbers of two clips each, and how much of the second.
	vec4 lit;
	vec2 far_on;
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

bool is_on_feet(float clip) {
	return clip >= STAND;
}

float since(float time, float then) {
	return mod(time - then + ROLLOVER * 0.5, ROLLOVER) - ROLLOVER * 0.5;
}

float through(vec4 move, float time) {
	float gone = since(time, move.z) * abs(move.w);
	return move.w < 0.0 ? fract(gone) : clamp(gone, 0.0, 1.0);
}

// `number`: which row of the texture is theirs.
Doing doing_of(float number, float time) {
	int row = int(number + 0.5);
	vec4 now = texelFetch(minds, ivec2(0, row), 0);
	vec4 next = texelFetch(minds, ivec2(1, row), 0);
	vec4 change = texelFetch(minds, ivec2(2, row), 0);
	Doing d;
	d.far_on = vec2(through(now, time), through(next, time));
	d.rows = vec2(mix(now.x, now.y, d.far_on.x), mix(next.x, next.y, d.far_on.y));
	d.over = smoothstep(0.0, max(change.y, 0.0001), since(time, change.x));
	d.lit = vec4(mod(change.z, 32.0), floor(change.z / 32.0), mod(change.w, 32.0), floor(change.w / 32.0));
	return d;
}

// The number of somebody's row is in the whole part of their red.
float number_of(vec4 custom) {
	return floor(custom.r);
}

vec4 who_of(vec4 custom) {
	return vec4(fract(custom.r), custom.gba);
}

// How far someone turns their head after the cars: less if they're busy.
float watches(float clip) {
	return clip == SIT_PHONE ? 0.05 : (clip == SIT_TALK || clip == SIT_CHIN ? 0.35 : 0.8);
}

float watching(Doing d) {
	vec2 each = vec2(mix(watches(d.lit.x), watches(d.lit.y), d.far_on.x), mix(watches(d.lit.z), watches(d.lit.w), d.far_on.y));
	return mix(each.x, each.y, d.over);
}

// Which way someone looks, radians off straight ahead: after the cars, some
// quick and some late, some all the way round and some hardly.
float crowd_gaze(float time, float seed, mat4 model) {
	vec3 at = mix(dh_watched.xyz, dh_watched_late.xyz, pick(seed, 15.0));
	vec3 toward = transpose(mat3(model)) * (at - model[3].xyz);
	float cars = clamp(atan(toward.x, -toward.z), -1.3, 1.3) * mix(0.45, 0.95, pick(seed, 16.0));
	// Of their own accord they look about, now here and now there.
	float idle = glance(time, seed, 0.0, 0.55);
	// One in five is busy with something else.
	return mix(idle, cars + idle * 0.3, min(dh_watched.w, 1.0) * step(0.2, pick(seed, 14.0)));
}

// And up or down, radians: less.
float crowd_nod(float time, float seed) {
	return glance(time, seed, 3.0, 0.1);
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
