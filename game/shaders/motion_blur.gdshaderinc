// SPDX-License-Identifier: GPL-3.0-or-later
// Motion blur, as a GLSL compute shader (see motion_blur.gd; .gdshaderinc so
// that it's exported as text). Each pixel is averaged along its own movement
// across the screen. Things that keep still on screen, like the car being
// followed, stay sharp and don't smear over what moves behind them.
#version 460
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D picture;
layout(set = 0, binding = 1) uniform sampler2D movement; // to last frame, in screen widths/heights
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D result;

layout(push_constant, std430) uniform Settings {
	float shutter; // frames' worth of movement in the blur
	float longest; // of the screen's height
	float copy;    // 1: only copy picture to result
	float unused;
} settings;

const int SAMPLES = 8;
const float STILL = 0.75; // pixels

// This pixel's blur, in pixels.
vec2 streak(vec2 uv, vec2 size) {
	vec2 moved = textureLod(movement, uv, 0.0).xy;
	// Most of the screen in one frame is a cut to another view, or no data.
	if (any(greaterThan(abs(moved), vec2(0.5))) || any(isnan(moved))) {
		return vec2(0.0);
	}
	vec2 pixels = moved * size * settings.shutter;
	float far = length(pixels);
	return pixels * min(1.0, settings.longest * size.y / max(far, 0.001));
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	ivec2 whole = imageSize(result);
	if (any(greaterThanEqual(at, whole))) {
		return;
	}
	vec4 here = texelFetch(picture, at, 0);
	vec2 size = vec2(whole);
	vec2 uv = (vec2(at) + 0.5) / size;
	vec2 mine = settings.copy > 0.5 ? vec2(0.0) : streak(uv, size);
	float far = length(mine);
	if (far < STILL) {
		imageStore(result, at, here);
		return;
	}
	// A different start for each pixel turns steps into fine noise.
	float start = fract(52.9829189 * fract(dot(vec2(at), vec2(0.06711056, 0.00583715))));
	vec3 sum = here.rgb;
	float total = 1.0;
	for (int i = 0; i < SAMPLES; i++) {
		vec2 there = uv + mine * ((float(i) + start) / float(SAMPLES) - 0.5) / size;
		if (any(lessThan(there, vec2(0.0))) || any(greaterThan(there, vec2(1.0)))) {
			continue;
		}
		// Only what moves about as much belongs in this streak.
		float weight = clamp(length(streak(there, size)) / far * 2.0 - 0.5, 0.0, 1.0);
		sum += textureLod(picture, there, 0.0).rgb * weight;
		total += weight;
	}
	imageStore(result, at, vec4(sum / total, here.a));
}
