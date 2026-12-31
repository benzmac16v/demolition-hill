// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal trial's crowd: whole people in one MultiMesh, moved by bones
// kept in a texture (scripts/photoreal/build-crowd.py). UV2 packs four bone
// numbers and COLOR their weights. INSTANCE_CUSTOM: rgb = the dye of a shirt
// or cap, a = who this is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled, alpha_to_coverage;

#include "res://shaders/photoreal/crowd_common.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = lean of the cloth, b = takes the dye, a = roughness.
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_disable;
// Three texels a bone; a row a frame, the first repeated after the last.
uniform sampler2D motions : filter_linear, repeat_disable;
uniform float person = 0.0;
uniform float grey_hair = 0.0;
// 1 on the snow track.
uniform float winter = 0.0;
uniform float overalls = 0.0;
uniform vec3 neck;
// Metres to pull the skin in, for a shadow that mustn't fall on its owner.
uniform float slimmer = 0.0;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float excitement : hint_range(0.0, 1.0) = 0.0;

const float FRAMES = 32.0;
const float CLIPS = 8.0;
const int NECK = 4;
const int HEAD = 5;

varying flat vec4 who;
// How much sky gets to them, by where they sit and how low on them it is.
varying float open_sky;
// Before the bones moved it: patterns stay on the cloth.
varying vec3 at_rest;
varying flat float flipped;

mat3 turned_by(vec3 angles) {
	vec3 s = sin(angles);
	vec3 c = cos(angles);
	return mat3(vec3(c.y, 0.0, s.y), vec3(0.0, 1.0, 0.0), vec3(-s.y, 0.0, c.y))
		* mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c.x, s.x), vec3(0.0, -s.x, c.x))
		* mat3(vec3(c.z, s.z, 0.0), vec3(-s.z, c.z, 0.0), vec3(0.0, 0.0, 1.0));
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
	Habits h = habits_of(seed, about, excitement, person_rush(MODEL_MATRIX));
	float up = h.up;
	float idle = row_of(h.idle, TIME * mix(0.1, 0.17, pick(seed, 1.0)) + seed * 7.0);
	float cheer = row_of(h.cheer, TIME * mix(0.5, 0.68, pick(seed, 4.0)) + seed * 13.0);
	//POSED

	vec2 packed = floor(UV2 * 1024.0);
	ivec4 bones = ivec4(int(mod(packed.x, 32.0)), int(packed.x / 32.0), int(mod(packed.y, 32.0)), int(packed.y / 32.0));
	vec4 weights = COLOR / max(dot(COLOR, vec4(1.0)), 0.001);
	at_rest = VERTEX;
	float on_head = (bones.x == HEAD ? weights.x : 0.0) + (bones.y == HEAD ? weights.y : 0.0);
	if (on_head > 0.01) {
		// Fourteen faces for five hundred people: long and round ones, heavy
		// and narrow jaws.
		vec3 face_at = VERTEX - neck;
		float jaw = (pick(seed, 52.0) - 0.5) * 0.2 * smoothstep(0.17, 0.05, face_at.y);
		face_at *= vec3(1.0 + (pick(seed, 51.0) - 0.5) * 0.11 + jaw, 1.0 + (pick(seed, 53.0) - 0.5) * 0.09, 1.0 + (pick(seed, 54.0) - 0.5) * 0.1);
		VERTEX = mix(VERTEX, neck + face_at, on_head);
	}
	float above_hips = 0.0;
	for (int i = 0; i < 4; i++) {
		above_hips += bones[i] >= 1 && bones[i] <= 13 ? weights[i] : 0.0;
	}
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
	BINORMAL = normalize(mat3(skin) * BINORMAL);
	if (head > 0.01) {
		// Everyone's head follows the cars, but one in nine is on the phone,
		// and nobody holds it quite straight.
		bool phone = pick(seed, 60.0) < 0.11;
		float yaw = person_gaze(TIME, seed, MODEL_MATRIX) * (about || phone ? 0.35 : 1.0);
		vec3 angles = vec3(phone ? -0.42 : (pick(seed, 61.0) - 0.5) * 0.3, h.mirrored ? -yaw : yaw, (pick(seed, 62.0) - 0.5) * 0.3) * head;
		vec3 pivot = (pose_of(NECK, idle, cheer, up, texel) * vec4(neck, 1.0)).xyz;
		mat3 turned = turned_by(angles);
		VERTEX = turned * (VERTEX - pivot) + pivot;
		NORMAL = turned * NORMAL;
		TANGENT = turned * TANGENT;
		BINORMAL = turned * BINORMAL;
	}
	if (above_hips > 0.01) {
		vec3 hips = vec3(0.0, mix(h.stands ? 0.42 : 0.12, 0.42, up), h.stands ? -0.36 : 0.0);
		mat3 leaning = turned_by(vec3((pick(seed, 63.0) - 0.6) * 0.22, (pick(seed, 64.0) - 0.5) * 0.36, (pick(seed, 65.0) - 0.5) * 0.12) * above_hips);
		VERTEX = leaning * (VERTEX - hips) + hips;
		NORMAL = leaning * NORMAL;
		TANGENT = leaning * TANGENT;
		BINORMAL = leaning * BINORMAL;
	}
	flipped = h.mirrored ? 1.0 : 0.0;
	if (h.mirrored) {
		VERTEX.x = -VERTEX.x;
		NORMAL.x = -NORMAL.x;
		TANGENT.x = -TANGENT.x;
		BINORMAL.x = -BINORMAL.x;
	}
	VERTEX -= NORMAL * slimmer;
	// Knees and laps are down between the rows.
	open_sky = crowd_sky(VERTEX.y, MODEL_MATRIX[3].y, about) * mix(0.55, 1.0, smoothstep(-0.8, 0.5, NORMAL.y));
	//PLACED
}

// Stripes, a printed chest or a plain shirt. `at` is metres, before the bones.
vec3 shirt_of(vec3 dye, vec3 at, float seed) {
	float kind = pick(seed, 45.0);
	float soft = max(fwidth(at.y), 0.0005);
	vec3 second = mix(vec3(0.6, 0.58, 0.53), vec3(0.02, 0.022, 0.03), step(0.12, dot(dye, vec3(0.33))));
	if (kind < 0.08) {
		float wide = mix(14.0, 30.0, pick(seed, 46.0));
		float band = smoothstep(0.2, 0.2 + soft * wide * 2.0, abs(fract(at.y * wide) - 0.5));
		return mix(dye, second, mix(band, 0.5, smoothstep(0.25, 0.6, soft * wide)) * 0.6);
	}
	if (kind < 0.34 && at.z < 0.0) {
		// Nothing anybody could read, or has the rights to.
		vec2 chest = (at.xy - neck.xy + vec2(0.0, 0.17)) / mix(0.06, 0.095, pick(seed, 47.0));
		float disc = 1.0 - smoothstep(0.92, 1.0, length(chest));
		float ring = disc * smoothstep(0.7, 0.76, length(chest));
		float bars = step(abs(chest.x), 1.3) * step(abs(chest.y), 0.5) * step(0.25, fract(chest.x * 2.3 + floor(chest.y * 3.0) * 0.37)) * step(0.2, fract(chest.y * 3.0));
		return mix(dye, mix(second, vec3(0.5, 0.2, 0.03), step(0.7, pick(seed, 48.0))), 0.75 * (kind < 0.21 ? bars : max(ring, disc * step(abs(chest.y), 0.25))));
	}
	return dye;
}

void fragment() {
	if (flipped > 0.5) {
		// Turned inside out by the mirror, so the engine lights the wrong side.
		NORMAL = -NORMAL;
	}
	vec4 colour = texture(albedo_tex, UV);
	vec4 detail = texture(detail_tex, UV);
	bool hair = UV.x > 0.5 && UV.y > 0.5;
	bool cloth = UV.x < 0.5 && UV.y < 0.75;
	// Hands have the corner under the clothes to themselves.
	bool hand = UV.x < 0.5 && !cloth;
	bool face = hand || (UV.x > 0.5 && !hair && (UV.x < 0.75 || UV.y < 0.25));
	vec3 albedo = colour.rgb;
	// The cloth in the texture is half grey, to be dyed.
	vec3 dye = cloth && detail.b > 0.4 ? shirt_of(who.rgb, at_rest, who.a) : who.rgb;
	albedo = mix(albedo, albedo * dye * 2.0, detail.b);
	bool cap = UV.x > 0.875 && UV.y > 0.375 && UV.y < 0.5;
	if (cap && pick(who.a, 12.0) < 0.85) {
		// Not everyone's has a white front.
		albedo = mix(albedo * who.rgb * 1.7, albedo, detail.b);
	}
	float denim = 0.0;
	if (cloth && detail.b < 0.5) {
		// Half of them came in something other than blue jeans.
		// Below the belt only, or a blue plaid shirt would count.
		denim = smoothstep(0.004, 0.03, albedo.b - albedo.r) * max(overalls, smoothstep(0.46, 0.5, neck.y - at_rest.y));
		albedo = trousers_of(albedo, denim, who.a);
	}
	if (face) {
		// Some catch the sun more than others.
		albedo *= mix(vec3(0.72, 0.65, 0.61), vec3(1.05, 1.03, 1.02), pick(who.a, 6.0))
			* mix(vec3(1.0), vec3(1.02, 0.91, 0.88), pick(who.a, 13.0));
		// The darkest skins would have no shape left in the shade.
		albedo *= mix(1.7, 1.0, smoothstep(0.02, 0.16, dot(albedo, vec3(0.3, 0.6, 0.1))));
		// Light bounces about in folds of skin and comes out redder
		// than it went in.
		albedo *= mix(vec3(1.04, 0.93, 0.89), vec3(1.0), open_sky);
		// Light that has been under the skin comes out red.
		BACKLIGHT = albedo * vec3(0.1, 0.035, 0.02);
	} else if (hair) {
		float tone = pick(who.a, 7.0);
		albedo *= grey_hair > 0.5
			? (tone < 0.35 ? vec3(0.95) : (tone < 0.6 ? vec3(0.42) : (tone < 0.85 ? vec3(0.3, 0.22, 0.15) : vec3(0.75, 0.6, 0.4))))
			: (tone < 0.3 ? vec3(0.45) : (tone < 0.6 ? vec3(1.0) : (tone < 0.8 ? vec3(2.1, 1.75, 1.2) : vec3(1.5, 0.9, 0.65))));
		// Locks lie over each other: dark between, catching light on top.
		float locks = texture(macro_noise, UV * vec2(9.0, 1.3) + who.a * 3.0).r * 0.6 + texture(macro_noise, UV * vec2(34.0, 3.0)).r * 0.4;
		albedo *= mix(0.35, 1.5, smoothstep(0.3, 0.7, locks));
	} else if (cloth) {
		albedo *= mix(0.62, 1.05, pick(who.a, 5.0));
	} else if (UV.x > 0.75 && UV.x < 0.875 && UV.y < 0.375) {
		// In the shade of lids and brows; on their own they'd shine out.
		albedo *= vec3(0.5, 0.47, 0.45);
	}
	ALBEDO = albedo;
	float patchy = texture(macro_noise, UV * 3.0 + who.a * 5.0).r;
	float broad = texture(macro_noise, UV * 0.7 + who.a * 9.0).r;
	float rough = detail.a;
	if (face) {
		// Oily here, dry there, and never one even tone.
		rough = clamp(0.44 + patchy * 0.34 + (pick(who.a, 8.0) - 0.5) * 0.16, 0.35, 0.8);
		ALBEDO *= mix(vec3(0.84, 0.76, 0.73), vec3(1.06, 1.04, 1.02), smoothstep(0.3, 0.7, patchy * 0.5 + broad * 0.5));
	} else if (hair) {
		rough = 0.5 + patchy * 0.25;
	} else if (cloth) {
		rough = 1.0;
		ALBEDO *= 0.72 + 0.5 * broad;
	}
	ROUGHNESS = rough;
	SPECULAR = cloth ? 0.12 : 0.35;
	if (winter > 0.5 && face && at_rest.y < neck.y - 0.03) {
		ALBEDO = wrapped_up(who.rgb, who.a) * (0.72 + 0.5 * broad);
		ROUGHNESS = 1.0;
		SPECULAR = 0.12;
		BACKLIGHT = vec3(0.0);
	}
	AO = open_sky;
	AO_LIGHT_AFFECT = 0.25;
	NORMAL_MAP = vec3(detail.rg, 1.0);
	NORMAL_MAP_DEPTH = cloth ? 1.5 : 1.0;
	// Strands thin out in the mipmaps; keep the head covered far off.
	vec2 size = vec2(textureSize(albedo_tex, 0));
	vec2 step_x = dFdx(UV) * size;
	vec2 step_y = dFdy(UV) * size;
	float mip = max(0.0, 0.5 * log2(max(dot(step_x, step_x), dot(step_y, step_y))));
	float covered = colour.a;
	if (hair) {
		// Ends in strands, not in the clean edge of a cap.
		float inside = textureLod(albedo_tex, UV, max(4.5, mip)).a;
		float strand = texture(macro_noise, UV * vec2(46.0, 5.0) + who.a).r;
		covered *= mix(smoothstep(strand - 0.12, strand + 0.12, inside * 1.15), 1.0, clamp(mip * 0.4, 0.0, 1.0));
	}
	ALPHA = clamp(covered * (1.0 + mip * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * size;
	// Those about the fair stand in what light the track throws out there.
	EMISSION = who.a > 1.0 ? spilled(ALBEDO, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, 0.3) * open_sky : vec3(0.0);
	//BAKED
}
