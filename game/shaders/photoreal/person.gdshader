// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal trial's crowd: whole people in one MultiMesh, moved by bones
// kept in a texture (scripts/photoreal/build-crowd.py). UV2 packs four bone
// numbers and COLOR their weights. The bones are mixed as dual quaternions:
// mixed as matrices, a shoulder, an elbow or a hip that turns far caves in. INSTANCE_CUSTOM: rgb = the dye of a shirt
// or cap, with their row of the crowd's minds as red's whole part, a = who this
// is (0-1).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled, alpha_to_coverage;

#include "res://shaders/photoreal/crowd_common.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = lean of the cloth, b = takes the dye, a = roughness.
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_disable;
// Two texels a bone, its turn as a quaternion and then where that puts the
// origin, with the size of its skin; a row a frame, move after move
// (crowd_moves.py).
uniform sampler2D motions : filter_linear, repeat_disable;
// How much light gets to each corner in each clip: rows of 1024, clip by clip.
uniform sampler2D shade_tex : filter_nearest, repeat_disable;
uniform sampler2D weave : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float person = 0.0;
uniform vec3 neck;
// What their hair reflects, and a = 1 if the top of their head has any: the
// scalp shows between the locks, and on a head of hair it isn't bare skin.
uniform vec4 thatch = vec4(0.0);
// Metres to pull the skin in, for a shadow that mustn't fall on its owner.
uniform float slimmer = 0.0;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// How many rows one person's moves take.
uniform float moves = 1.0;

const float BONES = 28.0;
// How many people lie side by side in the motions.
const float ABREAST = 6.0;
const int NECK = 4;
const int HEAD = 5;

varying flat vec4 who;
// How much light gets to them, by where they sit and what's in its way.
varying float open_sky;
varying flat float flipped;
// 1 where hair is a beard or a moustache.
varying float whiskers;
// 1 on skin that hair grows out of.
varying float scalp;

mat3 turned_by(vec3 angles) {
	vec3 s = sin(angles);
	vec3 c = cos(angles);
	return mat3(vec3(c.y, 0.0, s.y), vec3(0.0, 1.0, 0.0), vec3(-s.y, 0.0, c.y))
		* mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c.x, s.x), vec3(0.0, -s.x, c.x))
		* mat3(vec3(c.z, s.z, 0.0), vec3(-s.z, c.z, 0.0), vec3(0.0, 0.0, 1.0));
}

// Where a row of somebody's moves is in the texture.
float row_of(float row) {
	return floor(person / ABREAST) * moves + row + 0.5;
}

struct Bone {
	vec4 turn;
	// xyz, and w = how big its skin is: a cup nobody holds is nothing.
	vec4 place;
};

vec3 spun(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

vec4 times(vec4 a, vec4 b) {
	return vec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}

Bone bone_at(int bone, float row, vec2 texel) {
	float x = (mod(person, ABREAST) * BONES + float(bone)) * 2.0 + 0.5;
	Bone made;
	made.turn = textureLod(motions, vec2(x, row) * texel, 0.0);
	made.place = textureLod(motions, vec2(x + 1.0, row) * texel, 0.0);
	return made;
}

// `over`: how far from the first row's move to the second's. Quaternions mix
// without a limb getting shorter on the way, as matrices did.
Bone pose_of(int bone, vec2 rows, float over, vec2 texel) {
	Bone made;
	if (over <= 0.0) {
		made = bone_at(bone, rows.x, texel);
	} else {
		made = bone_at(bone, rows.y, texel);
		if (over < 1.0) {
			Bone was = bone_at(bone, rows.x, texel);
			// The same turn, written the other way round.
			made.turn *= dot(was.turn, made.turn) < 0.0 ? -1.0 : 1.0;
			made.turn = mix(was.turn, made.turn, over);
			made.place = mix(was.place, made.place, over);
		}
	}
	made.turn = normalize(made.turn);
	return made;
}

// Where a bone takes a point of the body as it was modelled.
vec3 put(Bone bone, vec3 point) {
	return spun(bone.turn, point) + bone.place.xyz;
}

// One bone's share of a corner, as a dual quaternion: `real` the turn, `dual`
// half the place times it. `real` starts at nothing and the first share
// decides which way round the rest are written.
void take(Bone bone, float share, inout vec4 real, inout vec4 dual, inout float size) {
	vec4 turn = dot(bone.turn, real) < 0.0 ? -bone.turn : bone.turn;
	real += turn * share;
	dual += times(vec4(bone.place.xyz, 0.0), turn) * (0.5 * share);
	size += bone.place.w * share;
}

float shade_of(int corner, float clip) {
	ivec2 size = textureSize(shade_tex, 0);
	return texelFetch(shade_tex, ivec2(corner % 1024, int(clip) * (size.y / int(CLIPS)) + corner / 1024), 0).r;
}

void vertex() {
	who = who_of(INSTANCE_CUSTOM);
	// Over 1: someone on their feet away from the stand, with no rows or roof
	// to shade them.
	bool about = who.a > 1.0;
	float seed = fract(who.a);
	bool mirrored = is_mirrored(seed);
	vec2 texel = 1.0 / vec2(textureSize(motions, 0));
	Doing d = doing_of(number_of(INSTANCE_CUSTOM), TIME);
	vec2 rows = vec2(row_of(d.rows.x), row_of(d.rows.y));
	float over = d.over;
	//POSED

	vec4 upright = vec4(float(is_on_feet(d.lit.x)), float(is_on_feet(d.lit.y)), float(is_on_feet(d.lit.z)), float(is_on_feet(d.lit.w)));
	float on_feet = mix(mix(upright.x, upright.y, d.far_on.x), mix(upright.z, upright.w, d.far_on.y), over);
	// Cloth hangs differently on someone who's up.
	VERTEX += CUSTOM0.yzw * on_feet;
	vec3 on_face = VERTEX - neck;
	whiskers = smoothstep(-0.07, -0.095, on_face.z) * smoothstep(0.125, 0.105, on_face.y);
	// Above a line from the forehead back over the ears to the nape.
	float hairline = 0.086 - 0.8 * on_face.z;
	scalp = thatch.a * smoothstep(hairline, hairline + 0.028, on_face.y);
	vec2 packed = floor(UV2 * 1024.0);
	ivec4 bones = ivec4(int(mod(packed.x, 32.0)), int(packed.x / 32.0), int(mod(packed.y, 32.0)), int(packed.y / 32.0));
	vec4 weights = COLOR / max(dot(COLOR, vec4(1.0)), 0.001);
	float on_head = (bones.x == HEAD ? weights.x : 0.0) + (bones.y == HEAD ? weights.y : 0.0);
	if (on_head > 0.01) {
		// Fourteen faces for five hundred people: long and round ones, heavy
		// and narrow jaws.
		vec3 face_at = VERTEX - neck;
		// No more than faces differ: much more and they're swollen or pinched.
		float jaw = (pick(seed, 52.0) - 0.5) * 0.1 * smoothstep(0.17, 0.05, face_at.y);
		face_at *= vec3(1.0 + (pick(seed, 51.0) - 0.5) * 0.07 + jaw, 1.0 + (pick(seed, 53.0) - 0.5) * 0.06, 1.0 + (pick(seed, 54.0) - 0.5) * 0.07);
		VERTEX = mix(VERTEX, neck + face_at, on_head);
	}
	vec4 real = vec4(0.0);
	vec4 dual = vec4(0.0);
	float size = 0.0;
	take(pose_of(bones.x, rows, over, texel), weights.x, real, dual, size);
	float head = bones.x == HEAD ? weights.x : (bones.x == NECK ? weights.x * 0.4 : 0.0);
	if (weights.y > 0.01) {
		take(pose_of(bones.y, rows, over, texel), weights.y, real, dual, size);
		head += bones.y == HEAD ? weights.y : (bones.y == NECK ? weights.y * 0.4 : 0.0);
	}
	if (weights.z > 0.01) {
		take(pose_of(bones.z, rows, over, texel), weights.z, real, dual, size);
	}
	if (weights.w > 0.01) {
		take(pose_of(bones.w, rows, over, texel), weights.w, real, dual, size);
	}
	float whole = max(length(real), 0.0001);
	real /= whole;
	dual /= whole;
	VERTEX = spun(real, VERTEX) * size + 2.0 * times(dual, vec4(-real.xyz, real.w)).xyz;
	NORMAL = spun(real, NORMAL);
	TANGENT = spun(real, TANGENT);
	BINORMAL = spun(real, BINORMAL);
	float yaw = crowd_gaze(TIME, seed, MODEL_MATRIX) * watching(d) * (about ? 0.4 : 1.0);
	yaw = mirrored ? -yaw : yaw;
	float nod = crowd_nod(TIME, seed) * watching(d);
	if (head > 0.01) {
		// Most heads follow the cars, and nobody holds theirs quite straight.
		// A head that turns tips a little the same way.
		vec3 angles = vec3((pick(seed, 61.0) - 0.5) * 0.16 + nod, yaw * 0.72, (pick(seed, 62.0) - 0.5) * 0.2 + yaw * 0.1) * head;
		vec3 pivot = put(pose_of(NECK, rows, over, texel), neck);
		mat3 turned = turned_by(angles);
		VERTEX = turned * (VERTEX - pivot) + pivot;
		NORMAL = turned * NORMAL;
		TANGENT = turned * TANGENT;
		BINORMAL = turned * BINORMAL;
	}
	// Shoulders go some of the way with a head that turns far, hands and hips stay.
	vec3 hips = put(pose_of(0, rows, over, texel), neck - vec3(0.0, 0.55, 0.0));
	mat3 twisted = turned_by(vec3(0.0, yaw * 0.28 * smoothstep(0.15, 0.7, abs(yaw)) * smoothstep(0.05, 0.45, VERTEX.y - hips.y), 0.0));
	VERTEX = twisted * (VERTEX - hips) + hips;
	NORMAL = twisted * NORMAL;
	TANGENT = twisted * TANGENT;
	BINORMAL = twisted * BINORMAL;
	flipped = mirrored ? 1.0 : 0.0;
	if (mirrored) {
		VERTEX.x = -VERTEX.x;
		NORMAL.x = -NORMAL.x;
		TANGENT.x = -TANGENT.x;
		BINORMAL.x = -BINORMAL.x;
	}
	VERTEX -= NORMAL * slimmer;
	int corner = int(CUSTOM0.x + 0.5);
	float shade = over < 1.0 ? mix(shade_of(corner, d.lit.x), shade_of(corner, d.lit.y), d.far_on.x) * (1.0 - over) : 0.0;
	shade += over > 0.0 ? mix(shade_of(corner, d.lit.z), shade_of(corner, d.lit.w), d.far_on.y) * over : 0.0;
	open_sky = shade * 1.35 * crowd_sky(MODEL_MATRIX[3].y, about);
	//PLACED
}

void fragment() {
	if (flipped > 0.5) {
		// Turned inside out by the mirror, so the engine lights the wrong side.
		NORMAL = -NORMAL;
	}
	vec4 colour = texture(albedo_tex, UV);
	vec4 detail = texture(detail_tex, UV);
	bool hair = UV.x > 0.5 && UV.y > 0.5;
	bool shirt = UV.x < 0.5 && UV.y < 0.5;
	bool trousers = UV.x < 0.25 && UV.y > 0.5 && UV.y < 0.75;
	bool cloth = shirt || trousers;
	bool hat = UV.x > 0.875 && UV.y > 0.375 && UV.y < 0.5;
	// Hands have the corner under the clothes to themselves.
	bool face = UV.x < 0.5 ? UV.y > 0.75 : (!hair && (UV.x < 0.75 || UV.y < 0.25));
	vec3 albedo = colour.rgb;
	// Cloth that takes a dye is painted half grey.
	vec3 dye = hat ? mix(who.rgb, vec3(0.05, 0.06, 0.09) + who.gbr * 0.6, step(0.5, pick(who.a, 12.0))) : who.rgb;
	albedo = mix(albedo, albedo * dye * 2.0, detail.b);
	float patchy = texture(macro_noise, UV * 3.0 + who.a * 5.0).r;
	float broad = texture(macro_noise, UV * 0.7 + who.a * 9.0).r;
	float rough = detail.a;
	float shine = 0.3;
	BACKLIGHT = vec3(0.0);
	if (face) {
		// Brows, lips, stubble and creases, a little stronger than they were
		// painted: in the shade of the roof there's little else to tell a face
		// by. Much stronger and it's a skull by lamplight.
		vec3 about = textureLod(albedo_tex, UV, 5.0).rgb;
		albedo *= clamp(pow(albedo / max(about, vec3(0.004)), vec3(0.35)), 0.74, 1.16);
		albedo = skin_of(albedo, who.a);
		// Under hair the skin is in its shade and thick with roots.
		albedo = mix(albedo, mix(albedo * 0.35, hair_of(thatch.rgb, who.a), 0.7), scalp);
		// The darkest skins would have no shape left in the shade.
		albedo *= mix(1.5, 1.0, smoothstep(0.01, 0.1, dot(albedo, vec3(0.3, 0.6, 0.1))));
		// Never one even tone; oily here, dry there.
		albedo *= mix(vec3(0.88, 0.82, 0.79), vec3(1.05, 1.04, 1.03), smoothstep(0.3, 0.7, patchy * 0.5 + broad * 0.5));
		// Light bounces about in folds of skin and comes out redder
		// than it went in, and some of it comes through.
		// A little: under the roof it's all shade, and faces went orange.
		albedo *= mix(vec3(1.04, 0.94, 0.9), vec3(1.0), smoothstep(0.05, 0.45, open_sky));
		BACKLIGHT = albedo * vec3(0.1, 0.05, 0.035);
		rough = clamp(0.46 + patchy * 0.3 + (pick(who.a, 8.0) - 0.5) * 0.14, 0.38, 0.8);
		shine = 0.35;
	} else if (hair) {
		albedo = hair_of(albedo, who.a);
		// A grey moustache on a shaded face shone like teeth: it's never
		// brighter than this, and lets the lip through.
		float pale = dot(albedo, vec3(0.3, 0.55, 0.15));
		albedo *= mix(1.0, min(0.8, 0.13 / max(pale, 0.001)), whiskers);
		BACKLIGHT = albedo * 0.25;
		rough = 0.5 + patchy * 0.25;
	} else if (cloth) {
		if (trousers) {
			albedo = trousers_of(albedo, 1.0, who.a);
		}
		float woven = texture(weave, UV * 44.0).g;
		albedo *= mix(0.72, 1.08, pick(who.a, 5.0)) * (0.84 + 0.32 * broad) * mix(1.0, 0.7 + woven * 0.6, 0.6);
		shine = mix(0.35, 0.12, smoothstep(0.6, 0.9, detail.a));
		// Under the lamps in the roof the far side of every fold was black,
		// like spilt oil: cloth is thin, and the cloth across from it is lit.
		BACKLIGHT = albedo * 0.16;
	} else if (UV.x > 0.75 && UV.x < 0.875 && UV.y < 0.375) {
		// In the shade of lids and brows; on their own they'd shine out.
		// Nor as blue or green as they're painted: at this size a bright eye
		// is a doll's.
		albedo = mix(vec3(dot(albedo, vec3(0.3, 0.6, 0.1))), albedo, 0.6) * vec3(0.42, 0.39, 0.37);
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = shine * smoothstep(0.1, 0.6, open_sky);
	AO = open_sky;
	AO_LIGHT_AFFECT = 0.55;
	NORMAL_MAP = vec3(detail.rg, 1.0);
	NORMAL_MAP_DEPTH = cloth ? 0.95 : (hair ? 0.0 : 0.8);
	// Strands thin out in the mipmaps; keep the head covered far off.
	vec2 size = vec2(textureSize(albedo_tex, 0));
	vec2 step_x = dFdx(UV) * size;
	vec2 step_y = dFdy(UV) * size;
	float mip = max(0.0, 0.5 * log2(max(dot(step_x, step_x), dot(step_y, step_y))));
	ALPHA = clamp(colour.a * (1.0 + mip * 0.3), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * size;
	// Those about the fair stand in what light the track throws out there.
	EMISSION = who.a > 1.0 ? spilled(ALBEDO, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, 0.3) * open_sky : vec3(0.0);
	//BAKED
}
