// SPDX-License-Identifier: GPL-3.0-or-later
// Evens out what noise is left, without crossing edges. Run a few times with
// the samples further apart each time.
layout(set = 0, binding = 1) uniform sampler2D mirror_in;
layout(set = 0, binding = 2) uniform sampler2D bounce_in;
layout(set = 0, binding = 3) uniform sampler2D screen_depth;
layout(set = 0, binding = 4) uniform sampler2D screen_normal;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image2D mirror_out;
layout(set = 0, binding = 6, rgba16f) uniform restrict writeonly image2D bounce_out;
layout(push_constant) uniform Step { ivec4 apart; };

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(mirror_out);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}
	vec4 mirror = texelFetch(mirror_in, pixel, 0);
	vec4 bounce = texelFetch(bounce_in, pixel, 0);
	float raw = texelFetch(screen_depth, pixel, 0).r;
	if (raw > 0.0) {
		float ahead = distance_ahead(raw);
		vec4 packed = texelFetch(screen_normal, pixel, 0);
		vec3 n = unpack_normal(packed);
		vec3 at = view_position((vec2(pixel) + 0.5) / vec2(size), ahead);
		float roughness = unpack_roughness(packed);
		float blur = smoothstep(0.02, 0.35, roughness) + (1.0 - min(mirror.a / 4.0, 1.0)) * 0.5;
		bool matt = frame.sky.w > FEWER && mirror_share(roughness) <= 0.0; // mirrors nothing
		vec4 mirror_sum = vec4(mirror.rgb, 1.0);
		vec4 bounce_sum = vec4(bounce.rgb, 1.0);
		float bright = luminance(max(bounce.rgb, vec3(0.0)));
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				if (x == 0 && y == 0) {
					continue;
				}
				ivec2 there = pixel + ivec2(x, y) * apart.x;
				if (any(lessThan(there, ivec2(0))) || any(greaterThanEqual(there, size))) {
					continue;
				}
				float other = texelFetch(screen_depth, there, 0).r;
				if (other <= 0.0) {
					continue;
				}
				vec4 their = texelFetch(screen_normal, there, 0);
				vec3 gap = view_position((vec2(there) + 0.5) / vec2(size), distance_ahead(other)) - at;
				// Off this pixel's plane is another surface.
				float w = exp(-abs(dot(gap, n)) / (0.02 + ahead * 0.002)) * (x == 0 || y == 0 ? 0.6 : 0.36);
				float agree = max(dot(n, unpack_normal(their)), 0.0);
				vec3 light = texelFetch(bounce_in, there, 0).rgb;
				float unlike = abs(luminance(max(light, vec3(0.0))) - bright) / (0.15 + bright * 1.5);
				bounce_sum += vec4(light, 1.0) * w * pow(agree, 8.0) * exp(-unlike);
				if (matt) {
					continue;
				}
				float same = exp(-abs(unpack_roughness(their) - roughness) * 12.0);
				mirror_sum += vec4(texelFetch(mirror_in, there, 0).rgb, 1.0) * w * pow(agree, 64.0) * same * min(blur, 1.0);
			}
		}
		mirror.rgb = mirror_sum.rgb / mirror_sum.a;
		bounce.rgb = bounce_sum.rgb / bounce_sum.a;
	}
	imageStore(mirror_out, pixel, mirror);
	imageStore(bounce_out, pixel, bounce);
}
