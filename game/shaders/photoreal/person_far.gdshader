// SPDX-License-Identifier: GPL-3.0-or-later
// People in the stand from far off: a card each, with a picture of the same
// person in the same pose from about the same side. INSTANCE_CUSTOM as
// person.gdshader, with the person's number added to a.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled, alpha_to_coverage;

#include "res://shaders/photoreal/crowd_common.gdshaderinc"

// Colour, with shirts in the grey their dye goes on, and the shade that arms
// and laps throw.
uniform sampler2D views : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = lean of the surface, b = takes the dye, a = trousers 1, skin 0.66,
// hair 0.33.
uniform sampler2D leans : filter_linear_mipmap_anisotropic, repeat_disable;
// Pictures across and down.
uniform vec2 cells = vec2(60.0, 63.0);
uniform float excitement : hint_range(0.0, 1.0) = 0.0;

// As PhotorealCrowd.FAR_POSES and scripts/photoreal/bake-crowd-views.gd.
const float POSES = 27.0;
const float SIDES = 5.0;
const float APART = 0.6981317;
const vec3 PIVOT = vec3(0.0, 0.69, -0.2);

varying flat vec4 who;
varying flat float flipped;
// What they did before and what they do now, and how much of the second.
varying flat vec4 cell;
varying flat float now;
varying flat vec3 rightward;
varying flat vec3 toward;
varying flat float open_sky;

vec2 cell_of(float number, float pose, float view) {
	float index = (number * POSES + pose) * SIDES + view;
	return vec2(mod(index, cells.x), floor(index / cells.x));
}

// The other end of what goes up and down; 0 for what doesn't.
float other_half(float clip) {
	return clip == SIT_CLAP ? 22.0 : (clip == SIT_FIST ? 23.0 : (clip == CHEER_ARMS ? 24.0 : (clip == CHEER_FIST ? 25.0 : (clip == CHEER_CLAP ? 26.0 : 0.0))));
}

void vertex() {
	float number = floor(INSTANCE_CUSTOM.a);
	float seed = fract(INSTANCE_CUSTOM.a);
	who = vec4(INSTANCE_CUSTOM.rgb, seed);
	Habits h = habits_of(seed, false, excitement, person_rush(MODEL_MATRIX), TIME);
	float before = h.before;
	float after = h.idle;
	// Two pictures at once look like two people, so it's over quickly.
	now = smoothstep(0.35, 0.65, h.settled);
	float beat = TIME * mix(0.42, 0.6, pick(seed, 4.0)) + seed * 13.0;
	if (h.up > 0.5) {
		before = h.cheer;
		after = other_half(h.cheer);
		float quick = h.cheer == CHEER_ARMS ? 1.0 : 4.0;
		now = after > 0.0 ? smoothstep(0.3, 0.7, 0.5 + 0.5 * sin(beat * quick * TAU)) : 0.0;
	}
	vec3 middle = (MODEL_MATRIX * vec4(PIVOT, 1.0)).xyz;
	toward = CAMERA_POSITION_WORLD - middle;
	toward = normalize(vec3(toward.x, 0.0, toward.z));
	rightward = normalize(cross(vec3(0.0, 1.0, 0.0), toward));
	vec3 seen = normalize(transpose(mat3(MODEL_MATRIX)) * toward);
	flipped = h.mirrored ? 1.0 : 0.0;
	float side = atan(h.mirrored ? -seen.x : seen.x, -seen.z);
	float view = clamp(round(side / APART) + 2.0, 0.0, SIDES - 1.0);
	cell = vec4(cell_of(number, before, view), cell_of(number, after, view));
	float size = length(MODEL_MATRIX[1].xyz);
	float wide = length(MODEL_MATRIX[0].xyz);
	float up_them = PIVOT.y + VERTEX.y;
	open_sky = crowd_sky(MODEL_MATRIX[3].y, false);
	// Breathing and shifting about.
	float sway = sin(TIME * mix(0.5, 1.1, pick(seed, 1.0)) + seed * 40.0) * 0.012 * smoothstep(0.0, 0.8, up_them);
	vec3 at = middle + rightward * (VERTEX.x + sway) * wide + vec3(0.0, VERTEX.y * size, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
	NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * toward);
}

void fragment() {
	vec2 inside = clamp(vec2(flipped > 0.5 ? 1.0 - UV.x : UV.x, UV.y), 0.006, 0.994);
	// Every other card is the mirror of its neighbour: derivatives of the
	// plain UV keep the seams out.
	vec2 step_x = dFdx(UV) / cells;
	vec2 step_y = dFdy(UV) / cells;
	vec4 colour = vec4(0.0);
	vec4 lean = vec4(0.0);
	if (now < 0.99) {
		colour = textureGrad(views, (cell.xy + inside) / cells, step_x, step_y) * (1.0 - now);
		lean = textureGrad(leans, (cell.xy + inside) / cells, step_x, step_y) * (1.0 - now);
	}
	if (now > 0.01) {
		colour += textureGrad(views, (cell.zw + inside) / cells, step_x, step_y) * now;
		lean += textureGrad(leans, (cell.zw + inside) / cells, step_x, step_y) * now;
	}
	float trousers = smoothstep(0.75, 0.95, lean.a);
	float skin = 1.0 - smoothstep(0.1, 0.2, abs(lean.a - 0.66));
	float hair = 1.0 - smoothstep(0.08, 0.16, abs(lean.a - 0.33));
	vec3 albedo = mix(colour.rgb, colour.rgb * who.rgb * 2.0, lean.b);
	albedo = trousers_of(albedo, trousers, who.a);
	albedo = mix(albedo, skin_of(albedo, who.a), skin);
	albedo = mix(albedo, hair_of(albedo, who.a), hair * (1.0 - lean.b));
	// As in person.gdshader: cloth has faded.
	albedo *= mix(1.0, mix(0.72, 1.08, pick(who.a, 5.0)), max(trousers, lean.b));
	// What the folds, pores and weave of the near ones take away, as measured
	// with the whole stand near and then far: nobody lights up as they change.
	albedo *= vec3(0.94, 0.89, 0.885);
	ALBEDO = albedo;
	vec2 way = lean.rg * 2.0 - 1.0;
	way.x *= flipped > 0.5 ? -1.0 : 1.0;
	vec3 out_of = rightward * way.x + vec3(0.0, way.y, 0.0) + toward * sqrt(max(0.05, 1.0 - dot(way, way)));
	NORMAL = normalize((VIEW_MATRIX * vec4(out_of, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
	AO = open_sky;
	AO_LIGHT_AFFECT = 0.55;
	vec2 size = vec2(textureSize(views, 0));
	step_x *= size;
	step_y *= size;
	float mip = max(0.0, 0.5 * log2(max(dot(step_x, step_x), dot(step_y, step_y))));
	ALPHA = clamp(colour.a * (1.0 + mip * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV / cells * size;
}
