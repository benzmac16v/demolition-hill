// SPDX-License-Identifier: GPL-3.0-or-later
// People in the stand from far off: a card each, with a picture of the same
// person in the same pose from about the same side. INSTANCE_CUSTOM as
// person.gdshader, with the person's number added to a.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled, alpha_to_coverage;

#include "res://shaders/photoreal/crowd_common.gdshaderinc"

// Colour, with shirts in the grey their dye goes on.
uniform sampler2D views : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = lean of the surface, b = takes the dye, a = is jeans.
uniform sampler2D leans : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// 1 on the snow track.
uniform float winter = 0.0;
uniform float excitement : hint_range(0.0, 1.0) = 0.0;

// As scripts/photoreal/bake-crowd-views.gd lays them out.
const float POSES = 9.0;
const float SIDES = 5.0;
const float APART = 0.6981317;
const vec2 CELLS = vec2(32.0, 20.0);
const vec2 CARD = vec2(1.48, 2.4);
const vec3 PIVOT = vec3(0.0, 0.69, -0.2);

varying flat vec4 who;
varying flat float flipped;
varying flat vec2 cell;
varying flat vec3 rightward;
varying flat vec3 toward;
varying float open_sky;
// How far down the card the head ends.
varying flat float head_from;

void vertex() {
	float number = floor(INSTANCE_CUSTOM.a);
	float seed = fract(INSTANCE_CUSTOM.a);
	who = vec4(INSTANCE_CUSTOM.rgb, seed);
	Habits h = habits_of(seed, false, excitement, person_rush(MODEL_MATRIX));
	float pose = h.up > 0.5 ? h.cheer : h.idle;
	float beat = TIME * mix(1.0, 1.36, pick(seed, 4.0)) + seed * 13.0;
	if (pose == STAND_CHEER && fract(beat) > 0.5) {
		pose = 8.0;
	}
	vec3 middle = (MODEL_MATRIX * vec4(PIVOT, 1.0)).xyz;
	toward = CAMERA_POSITION_WORLD - middle;
	toward = normalize(vec3(toward.x, 0.0, toward.z));
	rightward = normalize(cross(vec3(0.0, 1.0, 0.0), toward));
	vec3 seen = normalize(transpose(mat3(MODEL_MATRIX)) * toward);
	flipped = h.mirrored ? 1.0 : 0.0;
	float side = atan(h.mirrored ? -seen.x : seen.x, -seen.z);
	float view = clamp(round(side / APART) + 2.0, 0.0, SIDES - 1.0);
	float index = (number * POSES + pose) * SIDES + view;
	cell = vec2(mod(index, CELLS.x), floor(index / CELLS.x));
	head_from = pose == SIT || pose == SIT_CLAP || pose == SIT_BACK || pose == SIT_TALK ? 0.55 : 0.37;
	float size = length(MODEL_MATRIX[1].xyz);
	float wide = length(MODEL_MATRIX[0].xyz);
	float up_them = PIVOT.y + VERTEX.y;
	open_sky = crowd_sky(up_them, MODEL_MATRIX[3].y, false);
	// Breathing, shifting about, and up and down when there's something to see.
	float sway = sin(TIME * mix(0.5, 1.1, pick(seed, 1.0)) + seed * 40.0) * 0.014 * smoothstep(0.0, 0.8, up_them);
	float hop = h.up > 0.5 ? abs(sin(beat * PI)) * 0.03 : 0.0;
	vec3 at = middle + rightward * (VERTEX.x + sway) * wide + vec3(0.0, (VERTEX.y + hop) * size, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
	NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * toward);
}

void fragment() {
	vec2 inside = vec2(flipped > 0.5 ? 1.0 - UV.x : UV.x, UV.y);
	vec2 at = (cell + clamp(inside, 0.004, 0.996)) / CELLS;
	vec4 colour = texture(views, at);
	vec4 lean = texture(leans, at);
	vec3 albedo = mix(colour.rgb, colour.rgb * who.rgb * 2.0, lean.b);
	albedo = trousers_of(albedo, lean.a, who.a);
	// As in person.gdshader: cloth has faded, skin has seen more or less sun.
	float cloth = clamp(lean.b + lean.a, 0.0, 1.0);
	vec3 skin = mix(vec3(0.7, 0.6, 0.55), vec3(1.05, 1.02, 1.0), pick(who.a, 6.0));
	// A flat card catches less light from the sides than a round person.
	ALBEDO = 1.2 * albedo * mix(skin * mix(vec3(1.12, 0.84, 0.76), vec3(1.0), open_sky), vec3(mix(0.62, 1.05, pick(who.a, 5.0))), cloth);
	// Skin is what's neither dyed nor denim, and redder than shoes; faces keep it.
	float bare = (1.0 - cloth) * smoothstep(0.02, 0.06, colour.r - colour.b) * step(head_from, UV.y);
	ALBEDO = mix(ALBEDO, wrapped_up(who.rgb, who.a), bare * winter);
	vec2 way = lean.rg * 2.0 - 1.0;
	way.x *= flipped > 0.5 ? -1.0 : 1.0;
	vec3 out_of = rightward * way.x + vec3(0.0, way.y, 0.0) + toward * sqrt(max(0.05, 1.0 - dot(way, way)));
	NORMAL = normalize((VIEW_MATRIX * vec4(out_of, 0.0)).xyz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
	AO = open_sky * mix(0.6, 1.0, smoothstep(-0.8, 0.5, way.y));
	AO_LIGHT_AFFECT = 0.25;
	vec2 size = vec2(textureSize(views, 0));
	vec2 step_x = dFdx(UV) / CELLS * size;
	vec2 step_y = dFdy(UV) / CELLS * size;
	float mip = max(0.0, 0.5 * log2(max(dot(step_x, step_x), dot(step_y, step_y))));
	ALPHA = clamp(colour.a * (1.0 + mip * 0.35), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV / CELLS * size;
}
