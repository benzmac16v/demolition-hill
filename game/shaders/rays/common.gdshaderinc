// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the ray traced lighting passes. These are GLSL compute shaders,
// not Godot ones: ray_lighting.gd joins the files and compiles them on cards
// that can trace rays. (.gdshaderinc so that they're exported as text.)
#version 460
#extension GL_EXT_ray_query : enable
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

const float PI = 3.14159265;
const int MAX_LIGHTS = 32;

struct Light {
	vec4 place; // xyz where, w range
	vec4 beam;  // xyz direction, w cosine of the cone's edge
	vec4 color; // rgb brightness, w distance falloff
};

layout(set = 0, binding = 0, std430) restrict readonly buffer Frame {
	mat4 to_world; // from view space
	mat4 to_view;
	vec4 lens;     // projection: x scale, y scale, x shift, y shift
	vec4 depth;    // projection: z scale, z shift; frame number; light count
	vec4 sky;      // panorama brightness, ambient multiplier, fog density, how few rays to send (the steps below)
	vec4 sun;      // xyz towards the sun or moon, w how wide it is (tangent)
	vec4 sunlight; // rgb brightness
	vec4 ground;   // rgb light off the ground, w how much of it replaces the sky photo's
	Light lights[MAX_LIGHTS];
} frame;

// Metres in front of the camera (the depth buffer runs from 1 near to 0 far).
float distance_ahead(float raw) {
	return frame.depth.y / (raw + frame.depth.x);
}

// (The engine's projection already has the picture's top at uv.y = 0.)
vec3 view_position(vec2 uv, float ahead) {
	return vec3((uv * 2.0 - 1.0 + frame.lens.zw) / frame.lens.xy * ahead, -ahead);
}

vec3 unpack_normal(vec4 texel) {
	return normalize(texel.xyz * 2.0 - 1.0);
}

float unpack_roughness(vec4 texel) {
	float r = texel.w > 0.5 ? 1.0 - texel.w : texel.w; // moving things are flagged by the top half
	return clamp(r * (255.0 / 127.0), 0.0, 1.0);
}

float luminance(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// How strongly a surface this rough gets reflections of its own.
float mirror_share(float roughness) {
	return 1.0 - smoothstep(0.35, 0.6, roughness);
}

// Steps of sending fewer rays, each on top of the last (RayPace picks): none for
// High; Ultra's own; dull mirrors and what matt pixels are made of for one pixel
// in four; one smoothing run; bounced light for one pixel in eight.
const float FEWER = 0.5;
const float QUARTER = 1.5;
const float EIGHTH = 3.5;

// With fewer rays, mirrors duller than this get one for every other pixel.
const float SHARP_MIRROR = 0.12;

// The one of each two pixels side by side whose turn it is.
int turn_of_row(int y) {
	return (y + int(frame.depth.z)) & 1;
}

// The one of each 2x2 pixels whose turn it is.
ivec2 turn_of_four(int now) {
	const ivec2 TURNS[4] = ivec2[](ivec2(0, 0), ivec2(1, 1), ivec2(1, 0), ivec2(0, 1));
	return TURNS[now & 3];
}

// Whether the run for dull mirrors and matt pixels did this one.
bool had_turn(ivec2 pixel) {
	if (frame.sky.w > QUARTER) {
		return (pixel & 1) == turn_of_four(int(frame.depth.z));
	}
	return (pixel.x & 1) == turn_of_row(pixel.y);
}

// One bad value would spread with every pass and never leave the averages.
vec3 sound(vec3 c) {
	return any(isnan(c)) || any(isinf(c)) ? vec3(0.0) : c;
}
