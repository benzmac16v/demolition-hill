// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal trial's crowd: whole people in one MultiMesh, moved by bones
// kept in a texture (scripts/photoreal/build-crowd.py). UV2 packs four bone
// numbers and COLOR their weights. INSTANCE_CUSTOM: rgb = the dye of a shirt
// or cap, a = who this is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled, alpha_to_coverage;

#include "res://shaders/include/person.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = lean of the cloth, b = takes the dye, a = roughness.
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_disable;
// Three texels a bone; a row a frame, the first repeated after the last.
uniform sampler2D motions : filter_linear, repeat_disable;
uniform float person = 0.0;
uniform vec3 neck;
// Metres to pull the skin in, for a shadow that mustn't fall on its owner.
uniform float slimmer = 0.0;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float excitement : hint_range(0.0, 1.0) = 0.0;

const float FRAMES = 32.0;
const float CLIPS = 8.0;
const float SIT = 0.0;
const float SIT_CLAP = 1.0;
const float STAND = 2.0;
const float STAND_CHEER = 3.0;
const float STAND_CLAP = 4.0;
const float SIT_BACK = 5.0;
const float SIT_TALK = 6.0;
const float STAND_HIPS = 7.0;
const int NECK = 4;
const int HEAD = 5;

varying flat vec4 who;
// How much sky gets to them, by where they sit and how low on them it is.
varying float open_sky;

float pick(float seed, float n) {
	return fract(sin(seed * 91.7 + n * 17.3) * 4375.85);
}

// How far through a clip: a row of the texture.
float row_of(float clip, float phase) {
	return (person * CLIPS + clip) * (FRAMES + 1.0) + fract(phase) * FRAMES + 0.5;
}

mat4 bone_at(int bone, float row, vec2 texel) {
	float x = float(bone) * 3.0 + 0.5;
	vec4 a = textureLod(motions, vec2(x, row) * texel, 0.0);
	vec4 b = textureLod(motions, vec2(x + 1.0, row) * texel, 0.0);
	vec4 c = textureLod(motions, vec2(x + 2.0, row) * texel, 0.0);
	return transpose(mat4(a, b, c, vec4(0.0, 0.0, 0.0, 1.0)));
}

mat4 pose_of(int bone, float idle, float cheer, float up, vec2 texel) {
	if (up < 0.004) {
		return bone_at(bone, idle, texel);
	}
	if (up > 0.996) {
		return bone_at(bone, cheer, texel);
	}
	return bone_at(bone, idle, texel) * (1.0 - up) + bone_at(bone, cheer, texel) * up;
}

void vertex() {
	who = INSTANCE_CUSTOM;
	// Over 1: someone on their feet away from the stand, with no rows or roof
	// to shade them.
	bool about = who.a > 1.0;
	float seed = fract(who.a);
	vec2 texel = 1.0 / vec2(textureSize(motions, 0));
	bool stands = about || pick(seed, 30.0) < 0.17;
	// The keen ones are up first; at full pelt nearly everyone is. It runs
	// along the stand as the cars go by.
	float stirred = about ? 0.0 : max(excitement, excitement * 0.4 + 0.65 * person_rush(MODEL_MATRIX));
	float keen = 0.12 + pick(seed, 2.0) * 0.72;
	float up = smoothstep(keen, keen + 0.22, stirred);
	float way = pick(seed, 11.0);
	float cheer_clip = way < 0.36 ? (stands ? STAND_CLAP : SIT_CLAP) : (way < 0.6 ? STAND_CLAP : STAND_CHEER);
	float habit = pick(seed, 21.0);
	float sits = habit < 0.45 ? SIT : (habit < 0.75 ? SIT_BACK : SIT_TALK);
	float idle = row_of(stands ? (habit < 0.5 ? STAND : STAND_HIPS) : sits, TIME * mix(0.1, 0.17, pick(seed, 1.0)) + seed * 7.0);
	float cheer = row_of(cheer_clip, TIME * mix(0.5, 0.68, pick(seed, 4.0)) + seed * 13.0);

	vec2 packed = floor(UV2 * 1024.0);
	ivec4 bones = ivec4(int(mod(packed.x, 32.0)), int(packed.x / 32.0), int(mod(packed.y, 32.0)), int(packed.y / 32.0));
	vec4 weights = COLOR / max(dot(COLOR, vec4(1.0)), 0.001);
	mat4 skin = pose_of(bones.x, idle, cheer, up, texel) * weights.x;
	float head = bones.x == HEAD ? weights.x : (bones.x == NECK ? weights.x * 0.4 : 0.0);
	if (weights.y > 0.01) {
		skin += pose_of(bones.y, idle, cheer, up, texel) * weights.y;
		head += bones.y == HEAD ? weights.y : (bones.y == NECK ? weights.y * 0.4 : 0.0);
	}
	if (weights.z > 0.01) {
		skin += pose_of(bones.z, idle, cheer, up, texel) * weights.z;
	}
	if (weights.w > 0.01) {
		skin += pose_of(bones.w, idle, cheer, up, texel) * weights.w;
	}
	VERTEX = (skin * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(mat3(skin) * NORMAL);
	TANGENT = normalize(mat3(skin) * TANGENT);
	if (head > 0.01) {
		// Everyone's head follows the cars.
		float yaw = person_gaze(TIME, seed, MODEL_MATRIX) * head * (about ? 0.4 : 1.0);
		vec3 pivot = (pose_of(NECK, idle, cheer, up, texel) * vec4(neck, 1.0)).xyz;
		mat3 turned = mat3(vec3(cos(yaw), 0.0, sin(yaw)), vec3(0.0, 1.0, 0.0), vec3(-sin(yaw), 0.0, cos(yaw)));
		VERTEX = turned * (VERTEX - pivot) + pivot;
		NORMAL = turned * NORMAL;
		TANGENT = turned * TANGENT;
	}
	VERTEX -= NORMAL * slimmer;
	// Knees and laps are down between the rows; the back rows are deep under
	// the roof. The seat is the origin.
	float low = smoothstep(-0.5, 0.65, VERTEX.y);
	float row = about ? 0.0 : clamp((MODEL_MATRIX[3].y - 1.2) / 3.2, 0.0, 1.0);
	open_sky = mix(about ? 0.7 : 0.32, 1.0, low) * mix(1.0, 0.68, row) * mix(0.55, 1.0, smoothstep(-0.8, 0.5, NORMAL.y));
}

void fragment() {
	vec4 colour = texture(albedo_tex, UV);
	vec4 detail = texture(detail_tex, UV);
	bool hair = UV.x > 0.5 && UV.y > 0.5;
	bool cloth = UV.x < 0.5 && UV.y < 0.75;
	bool face = UV.x > 0.5 && !hair && (UV.x < 0.75 || UV.y < 0.25);
	vec3 albedo = colour.rgb;
	// The cloth in the texture is half grey, to be dyed.
	albedo = mix(albedo, albedo * who.rgb * 2.0, detail.b);
	bool cap = UV.x > 0.875 && UV.y > 0.375 && UV.y < 0.5;
	if (cap && pick(who.a, 12.0) < 0.6) {
		// Not everyone's has a white front.
		albedo = mix(albedo * who.rgb * 1.7, albedo, detail.b);
	}
	if (cloth && detail.b < 0.5) {
		// Half of them came in something other than blue jeans.
		float denim = smoothstep(0.004, 0.03, albedo.b - albedo.r);
		float other = pick(who.a, 9.0);
		// Jeans fade in patches; other cloth hardly does.
		float grey = mix(dot(albedo, vec3(0.3, 0.55, 0.15)), 0.06, 0.6);
		vec3 cut = other < 0.62 ? vec3(0.42) : (other < 0.8 ? vec3(1.75, 1.35, 0.85) : vec3(0.95, 0.95, 0.7));
		albedo = mix(albedo, grey * cut, denim * step(0.42, other));
	}
	if (face) {
		// Some catch the sun more than others.
		albedo *= mix(vec3(0.82, 0.76, 0.72), vec3(1.0), pick(who.a, 6.0));
		// Light that has been under the skin comes out red.
		BACKLIGHT = albedo * vec3(0.22, 0.07, 0.04);
	} else if (hair) {
		albedo *= mix(vec3(0.6), vec3(1.25, 1.12, 1.0), pick(who.a, 7.0));
	} else if (cloth) {
		albedo *= mix(0.62, 1.05, pick(who.a, 5.0));
	}
	ALBEDO = albedo;
	float patchy = texture(macro_noise, UV * 3.0 + who.a * 5.0).r;
	float broad = texture(macro_noise, UV * 0.7 + who.a * 9.0).r;
	float rough = detail.a;
	if (face) {
		// Oily here, dry there, and never one even tone.
		rough = clamp(0.44 + patchy * 0.34 + (pick(who.a, 8.0) - 0.5) * 0.16, 0.35, 0.8);
		ALBEDO *= mix(vec3(0.8, 0.7, 0.66), vec3(1.06, 1.04, 1.02), smoothstep(0.3, 0.7, patchy * 0.5 + broad * 0.5));
	} else if (cloth) {
		rough = 1.0;
		ALBEDO *= 0.72 + 0.5 * broad;
	}
	ROUGHNESS = rough;
	SPECULAR = cloth ? 0.12 : 0.35;
	AO = open_sky;
	AO_LIGHT_AFFECT = 0.25;
	NORMAL_MAP = vec3(detail.rg, 1.0);
	NORMAL_MAP_DEPTH = cloth ? 1.5 : 1.0;
	// Strands thin out in the mipmaps; keep the head covered far off.
	vec2 size = vec2(textureSize(albedo_tex, 0));
	vec2 step_x = dFdx(UV) * size;
	vec2 step_y = dFdy(UV) * size;
	float mip = max(0.0, 0.5 * log2(max(dot(step_x, step_x), dot(step_y, step_y))));
	ALPHA = clamp(colour.a * (1.0 + mip * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * size;
}
