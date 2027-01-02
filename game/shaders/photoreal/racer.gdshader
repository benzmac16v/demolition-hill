// SPDX-License-Identifier: GPL-3.0-or-later
// The Ultra preset's derby drivers (PhotorealRacer): whole people in the seat,
// moved by bones kept in a texture (scripts/photoreal/build-drivers.py). UV2
// packs four bone numbers and COLOR their weights; CUSTOM0 is how much light
// gets to a spot and what it is. The mesh is as they sit with the wheel
// straight, so whatever doesn't run this shader has them right as well.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

// Where a second colour goes is where it isn't solid; for hair it's hair.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// rg = which way it leans, b = where the first colour goes, a = roughness.
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_disable;
// Three texels a bone. Rows: STEERS for each of five ways to lean, then FLOORS
// for the legs, then GSTEERS for each of the left arm's ways out of the window:
// on its way, and out there with the hand turned five ways (driver_poses.py).
uniform sampler2D motions : filter_linear, repeat_disable;
uniform sampler2D weave : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 pivot;  // the bottom of the neck

#include "res://shaders/include/glance.gdshaderinc"

instance uniform float steer = 0.0;  // of the wheel, radians
instance uniform vec2 sway = vec2(0.0);  // metres the head's thrown, aside and back
// The left arm out of the window: x = how far, 0-1; y = who for, 0 right and
// ahead, 1 ahead, 2 aside, 3 behind, 4 right and behind.
instance uniform vec2 gesture = vec2(0.0);
instance uniform float floor_at = -0.24;  // metres from the hips
instance uniform vec3 suit = vec3(0.1);
instance uniform vec3 suit_trim = vec3(0.5);
instance uniform vec3 helmet = vec3(0.5);
instance uniform vec3 helmet_trim = vec3(0.1);
instance uniform vec3 belts = vec3(0.1);

// As scripts/photoreal/driver_poses.py.
const float STEERS = 33.0;
const float LOCK = 2.0;
const float FLOORS = 9.0;
const float FLOOR_LOW = -0.60;
const float FLOOR_HIGH = -0.12;
// How far the head goes in the poses that lean: aside, forward, back.
const vec3 THROWN = vec3(0.1, 0.12, 0.05);
const int HEAD = 5;
const int FIRST_LEG = 14;
const int CLAVICLE_L = 6;
const int HAND_L = 9;
const int FINGER = 20;  // the left hand's middle one, its own bone
const int STAYS = 21;
const float GSTEERS = 9.0;
const float GESTURES = 5.0 * STEERS + FLOORS;  // the first row of them

const float CLOTH = 1.0;
const float SHOES = 2.0;
const float HAIR = 3.0;
const float EYES = 4.0;
const float SHELL = 5.0;
const float RUBBER = 6.0;
const float LENS = 7.0;
const float WEBBING = 8.0;
const float METAL = 9.0;
const float GLASSES = 10.0;

varying float light_in;
varying float kind;

mat4 bone_at(int bone, float row, vec2 texel) {
	float x = float(bone) * 3.0 + 0.5;
	vec4 a = textureLod(motions, vec2(x, row) * texel, 0.0);
	vec4 b = textureLod(motions, vec2(x + 1.0, row) * texel, 0.0);
	vec4 c = textureLod(motions, vec2(x + 2.0, row) * texel, 0.0);
	return transpose(mat4(a, b, c, vec4(0.0, 0.0, 0.0, 1.0)));
}

// `much`: of sitting up, being thrown aside, and forward or back; `blocks`:
// which rows the last two are.
mat4 pose_of(int bone, float at_wheel, vec3 much, vec2 blocks, float at_floor, vec2 texel) {
	if (bone >= FIRST_LEG && bone < STAYS) {
		return bone_at(bone, at_floor, texel);
	}
	mat4 all = bone_at(bone, at_wheel, texel) * much.x;
	if (much.y > 0.003) {
		all += bone_at(bone, at_wheel + blocks.x * STEERS, texel) * much.y;
	}
	if (much.z > 0.003) {
		all += bone_at(bone, at_wheel + blocks.y * STEERS, texel) * much.z;
	}
	return all;
}

// The left arm's bones as `held` has them, `wave` (0-1) of the way to where
// the gesture has them: out by way of the first of its blocks, past the sill.
mat4 waved(int bone, mat4 held, float wave, float at_gesture, vec2 texel) {
	if (wave <= 0.003 || !(bone == FINGER || (bone >= CLAVICLE_L && bone <= HAND_L))) {
		return held;
	}
	float first = GESTURES + at_gesture + 0.5;
	mat4 passing = bone_at(bone, first, texel);
	if (wave < 0.5) {
		return held * (1.0 - wave * 2.0) + passing * (wave * 2.0);
	}
	float aim = clamp(gesture.y, 0.0, 4.0);
	float from = min(floor(aim), 3.0);
	mat4 out_there = bone_at(bone, first + (from + 1.0) * GSTEERS, texel) * (1.0 - aim + from)
			+ bone_at(bone, first + (from + 2.0) * GSTEERS, texel) * (aim - from);
	return passing * (2.0 - wave * 2.0) + out_there * (wave * 2.0 - 1.0);
}

void vertex() {
	light_in = CUSTOM0.x;
	kind = CUSTOM0.y;
	vec2 texel = 1.0 / vec2(textureSize(motions, 0));
	float at_wheel = (clamp(steer / LOCK, -1.0, 1.0) * 0.5 + 0.5) * (STEERS - 1.0) + 0.5;
	float at_floor = 5.0 * STEERS + clamp((floor_at - FLOOR_LOW) / (FLOOR_HIGH - FLOOR_LOW), 0.0, 1.0) * (FLOORS - 1.0) + 0.5;
	float aside = abs(sway.x) / THROWN.x;
	float along = sway.y < 0.0 ? -sway.y / THROWN.y : sway.y / THROWN.z;
	float most = max(aside + along, 1.0);
	// A crash comes first: thrown, the arm is back in. Short of that they hold
	// themselves upright while it's out, or the arm would leave its shoulder.
	float waving = gesture.x * (1.0 - smoothstep(0.6, 0.95, aside + along));
	vec3 much = vec3(max(1.0 - aside - along, 0.0), aside / most, along / most);
	much = mix(much, vec3(1.0, 0.0, 0.0), waving);
	// The harness stays on the body.
	float wave = kind == WEBBING || kind == METAL ? 0.0 : waving;
	vec2 blocks = vec2(sway.x < 0.0 ? 1.0 : 2.0, sway.y < 0.0 ? 3.0 : 4.0);

	vec2 packed = floor(UV2 * 1024.0);
	ivec4 bones = ivec4(int(mod(packed.x, 32.0)), int(packed.x / 32.0), int(mod(packed.y, 32.0)), int(packed.y / 32.0));
	vec4 weights = COLOR / max(dot(COLOR, vec4(1.0)), 0.001);
	float at_gesture = (clamp(steer / LOCK, -1.0, 1.0) * 0.5 + 0.5) * (GSTEERS - 1.0);
	mat4 skin = waved(bones.x, pose_of(bones.x, at_wheel, much, blocks, at_floor, texel), wave, at_gesture, texel) * weights.x;
	float head = bones.x == HEAD ? weights.x : 0.0;
	if (weights.y > 0.01) {
		skin += waved(bones.y, pose_of(bones.y, at_wheel, much, blocks, at_floor, texel), wave, at_gesture, texel) * weights.y;
		head += bones.y == HEAD ? weights.y : 0.0;
	}
	if (weights.z > 0.01) {
		skin += waved(bones.z, pose_of(bones.z, at_wheel, much, blocks, at_floor, texel), wave, at_gesture, texel) * weights.z;
		head += bones.z == HEAD ? weights.z : 0.0;
	}
	if (weights.w > 0.01) {
		skin += waved(bones.w, pose_of(bones.w, at_wheel, much, blocks, at_floor, texel), wave, at_gesture, texel) * weights.w;
	}
	VERTEX = (skin * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(mat3(skin) * NORMAL);
	TANGENT = normalize(mat3(skin) * TANGENT);
	BINORMAL = normalize(mat3(skin) * BINORMAL);
	if (head > 0.01) {
		// Eyes on where the car is going, and a look about now and then: at a
		// mirror, at whoever is alongside. Each in their own time.
		float clock = dot(helmet, vec3(37.0, 11.0, 23.0)) + dot(suit, vec3(5.0, 19.0, 3.0));
		float yaw = clamp(steer * 0.2, -0.45, 0.45) + glance(TIME, clock, 0.0, 0.4);
		// And a look at whoever it's meant for.
		float look = gesture.y < 1.0 ? mix(-0.5, 0.35, gesture.y) : 0.35 + 0.45 * clamp(gesture.y - 1.0, 0.0, 2.0);
		yaw = mix(yaw, look, gesture.x) * head;
		mat2 turned = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
		VERTEX.xz = turned * (VERTEX.xz - pivot.xz) + pivot.xz;
		NORMAL.xz = turned * NORMAL.xz;
		TANGENT.xz = turned * TANGENT.xz;
		BINORMAL.xz = turned * BINORMAL.xz;
	}
}

void fragment() {
	vec4 colour = texture(albedo_tex, UV);
	vec4 detail = texture(detail_tex, UV);
	float what = floor(kind + 0.5);
	vec3 albedo = colour.rgb;
	float rough = detail.a;
	float shine = 0.35;
	float bumps = 0.8;
	if (what == HAIR) {
		if (colour.a < 0.35) {
			discard;
		}
		rough = 0.55;
		bumps = 0.0;
		BACKLIGHT = albedo * 0.2;
	} else {
		// What takes a colour is painted half grey.
		vec3 first = what == SHELL ? helmet : (what == WEBBING ? belts : suit);
		vec3 second = what == SHELL ? helmet_trim : (what == WEBBING ? helmet : suit_trim);
		albedo *= 1.0 + detail.b * (first * 2.0 - 1.0) + (1.0 - colour.a) * (second * 2.0 - 1.0);
	}
	if (what < 0.5) {
		// Skin: sweaty and grimy, and some light gets through it.
		float patchy = texture(macro_noise, UV * 9.0).r;
		albedo *= mix(vec3(0.82, 0.74, 0.7), vec3(1.05, 1.03, 1.0), smoothstep(0.25, 0.65, patchy));
		rough = clamp(rough - 0.16 + patchy * 0.22, 0.3, 0.8);
		BACKLIGHT = albedo * vec3(0.1, 0.05, 0.035);
	} else if (what == CLOTH) {
		float woven = texture(weave, UV * 44.0).g;
		albedo *= 0.72 + woven * 0.56;
		shine = 0.15;
		bumps = 1.4;
	} else if (what == EYES) {
		albedo *= 0.55;
		rough = 0.08;
		shine = 0.5;
	} else if (what == SHELL || what == LENS || what == GLASSES) {
		shine = 0.55;
	} else if (what == METAL) {
		METALLIC = 0.9;
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = shine * smoothstep(0.02, 0.3, light_in);
	AO = light_in;
	AO_LIGHT_AFFECT = 0.4;
	NORMAL_MAP = vec3(detail.rg, 1.0);
	NORMAL_MAP_DEPTH = bumps;
}
