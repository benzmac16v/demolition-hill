// SPDX-License-Identifier: GPL-3.0-or-later
// Averages this frame's rays with earlier ones that saw the same spot.
layout(set = 0, binding = 1) uniform sampler2D mirror_now;
layout(set = 0, binding = 2) uniform sampler2D bounce_now;
layout(set = 0, binding = 3) uniform sampler2D mirror_before;
layout(set = 0, binding = 4) uniform sampler2D bounce_before;
layout(set = 0, binding = 5) uniform sampler2D depth_before;
layout(set = 0, binding = 6) uniform sampler2D screen_depth;
layout(set = 0, binding = 7) uniform sampler2D screen_normal;
layout(set = 0, binding = 8) uniform sampler2D motion;
layout(set = 0, binding = 9, rgba16f) uniform restrict writeonly image2D mirror_out;
layout(set = 0, binding = 10, rgba16f) uniform restrict writeonly image2D bounce_out;
layout(set = 0, binding = 11, r32f) uniform restrict writeonly image2D depth_out;

const float LONGEST = 24.0; // frames

// Pulls old light back to what its surroundings look like now.
vec3 keep_near(sampler2D now, ivec2 pixel, ivec2 size, vec3 old, float loose) {
	vec3 sum = vec3(0.0);
	vec3 squares = vec3(0.0);
	float count = 0.0;
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			vec4 c = texelFetch(now, clamp(pixel + ivec2(x, y), ivec2(0), size - 1), 0);
			sum += c.rgb * c.a;
			squares += c.rgb * c.rgb * c.a;
			count += c.a;
		}
	}
	if (count < 1.0) {
		return old;
	}
	vec3 mean = sum / count;
	vec3 spread = sqrt(max(squares / count - mean * mean, vec3(0.0))) * loose + 0.002;
	return clamp(old, mean - spread, mean + spread);
}

// For a pixel whose turn it wasn't: what the ones beside it on the same thing
// got. Alpha is 0 if none of them had a turn either.
vec4 borrow(sampler2D now, ivec2 pixel, ivec2 size, float ahead, int beside) {
	const ivec2 BESIDE[8] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1),
			ivec2(1, 1), ivec2(-1, 1), ivec2(1, -1), ivec2(-1, -1));
	vec4 sum = vec4(0.0);
	for (int i = 0; i < beside; i++) {
		ivec2 there = clamp(pixel + BESIDE[i], ivec2(0), size - 1);
		vec4 c = texelFetch(now, there, 0);
		float raw = texelFetch(screen_depth, there, 0).r;
		if (raw > 0.0 && abs(distance_ahead(raw) - ahead) < 0.05 + ahead * 0.03) {
			sum += vec4(c.rgb, 1.0) * c.a;
		}
	}
	return vec4(sum.rgb / max(sum.a, 1.0), min(sum.a, 1.0));
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(mirror_out);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}
	float raw = texelFetch(screen_depth, pixel, 0).r;
	float ahead = raw > 0.0 ? distance_ahead(raw) : 0.0;
	bool thrifty = frame.sky.w > FEWER;
	float roughness = unpack_roughness(texelFetch(screen_normal, pixel, 0));
	// Matt things mirror nothing, and there's no need to average nothing.
	bool matt = thrifty && mirror_share(roughness) <= 0.0;
	vec4 mirror = matt ? vec4(0.0, 0.0, 0.0, LONGEST) : texelFetch(mirror_now, pixel, 0);
	float mirror_worth = 1.0;
	if (thrifty && raw > 0.0 && mirror.a < 0.5) {
		vec4 beside = borrow(mirror_now, pixel, size, ahead, frame.sky.w > QUARTER ? 8 : 4);
		mirror.rgb = beside.rgb;
		mirror_worth = frame.sky.w > QUARTER ? 0.5 * beside.a : 0.5;
	}
	mirror.a = matt ? LONGEST : 1.0;
	vec4 bounce = texelFetch(bounce_now, pixel, 0);
	bool traced = bounce.a > 0.5;
	float bounce_worth = 1.0;
	if (!traced && raw > 0.0) {
		bounce = borrow(bounce_now, pixel, size, ahead, thrifty ? 8 : 4);
		// Borrowed light has been counted beside this pixel: it weighs less.
		bounce_worth = frame.sky.w > EIGHTH ? 0.5 * bounce.a : 0.5;
	}
	bounce.a = 1.0;
	vec2 uv = (vec2(pixel) + 0.5) / vec2(size) + texelFetch(motion, pixel, 0).xy;
	if (raw > 0.0 && all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
		float was = textureLod(depth_before, uv, 0.0).r;
		if (abs(was - ahead) < 0.1 + ahead * 0.06) {
			if (!matt) {
				vec4 old = textureLod(mirror_before, uv, 0.0);
				// Sharp reflections slide over the surface: trust them for less long.
				float frames = min(old.a + mirror_worth, mix(6.0, LONGEST, smoothstep(0.05, 0.4, roughness)));
				mirror = vec4(mix(keep_near(mirror_now, pixel, size, old.rgb, 1.5), mirror.rgb, mirror_worth / frames), frames);
			}
			vec4 old = textureLod(bounce_before, uv, 0.0);
			float frames = min(old.a + bounce_worth, LONGEST);
			bounce = vec4(mix(keep_near(bounce_now, pixel, size, old.rgb, 2.5), bounce.rgb, bounce_worth / frames), frames);
		}
	}
	imageStore(mirror_out, pixel, vec4(sound(mirror.rgb), mirror.a));
	imageStore(bounce_out, pixel, vec4(sound(bounce.rgb), bounce.a));
	imageStore(depth_out, pixel, vec4(ahead));
}
