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
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			vec3 c = texelFetch(now, clamp(pixel + ivec2(x, y), ivec2(0), size - 1), 0).rgb;
			sum += c;
			squares += c * c;
		}
	}
	vec3 mean = sum / 25.0;
	vec3 spread = sqrt(max(squares / 25.0 - mean * mean, vec3(0.0))) * loose + 0.002;
	return clamp(old, mean - spread, mean + spread);
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(mirror_out);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}
	float raw = texelFetch(screen_depth, pixel, 0).r;
	float ahead = raw > 0.0 ? distance_ahead(raw) : 0.0;
	vec4 mirror = vec4(texelFetch(mirror_now, pixel, 0).rgb, 1.0);
	vec4 bounce = vec4(texelFetch(bounce_now, pixel, 0).rgb, 1.0);
	vec2 uv = (vec2(pixel) + 0.5) / vec2(size) + texelFetch(motion, pixel, 0).xy;
	if (raw > 0.0 && all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
		float was = textureLod(depth_before, uv, 0.0).r;
		if (abs(was - ahead) < 0.1 + ahead * 0.06) {
			float roughness = unpack_roughness(texelFetch(screen_normal, pixel, 0));
			vec4 old = textureLod(mirror_before, uv, 0.0);
			// Sharp reflections slide over the surface: trust them for less long.
			float frames = min(old.a + 1.0, mix(6.0, LONGEST, smoothstep(0.05, 0.4, roughness)));
			mirror = vec4(mix(keep_near(mirror_now, pixel, size, old.rgb, 1.5), mirror.rgb, 1.0 / frames), frames);
			old = textureLod(bounce_before, uv, 0.0);
			frames = min(old.a + 1.0, LONGEST);
			bounce = vec4(mix(keep_near(bounce_now, pixel, size, old.rgb, 2.5), bounce.rgb, 1.0 / frames), frames);
		}
	}
	imageStore(mirror_out, pixel, vec4(sound(mirror.rgb), mirror.a));
	imageStore(bounce_out, pixel, vec4(sound(bounce.rgb), bounce.a));
	imageStore(depth_out, pixel, vec4(ahead));
}
