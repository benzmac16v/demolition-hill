// SPDX-License-Identifier: GPL-3.0-or-later
// Adds the traced light to the picture.
layout(set = 0, binding = 1) uniform sampler2D mirror;
layout(set = 0, binding = 2) uniform sampler2D bounce;
layout(set = 0, binding = 3) uniform sampler2D surface;
layout(set = 0, binding = 4) uniform sampler2D screen_depth;
layout(set = 0, binding = 5) uniform sampler2D screen_normal;
layout(set = 0, binding = 6, rgba16f) uniform restrict image2D screen;
layout(push_constant) uniform Show { ivec4 show; }; // x: 0 all, or one part of it for debugging

// Share of the light a surface mirrors at this angle (Karis' fit).
vec3 mirrored(vec3 head_on, float roughness, float facing) {
	vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a = min(r.x * r.x, exp2(-9.28 * facing)) * r.x + r.y;
	vec2 fit = vec2(-1.04, 1.04) * a + r.zw;
	return head_on * fit.x + fit.y;
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(screen);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}
	float raw = texelFetch(screen_depth, pixel, 0).r;
	if (raw <= 0.0) {
		return;
	}
	vec4 packed = texelFetch(screen_normal, pixel, 0);
	float roughness = unpack_roughness(packed);
	vec3 at = view_position((vec2(pixel) + 0.5) / vec2(size), distance_ahead(raw));
	vec4 made_of = texelFetch(surface, pixel, 0);
	float facing = max(dot(unpack_normal(packed), -normalize(at)), 0.02);
	vec3 shine = mirrored(mix(vec3(0.04), made_of.rgb, made_of.a), roughness, facing) * mirror_share(roughness);
	vec3 light = texelFetch(mirror, pixel, 0).rgb * shine;
	light += texelFetch(bounce, pixel, 0).rgb * made_of.rgb * (1.0 - made_of.a);
	light *= exp(-length(at) * frame.sky.z);
	vec4 color = imageLoad(screen, pixel);
	if (show.x == 1) {
		color.rgb = max(texelFetch(mirror, pixel, 0).rgb, vec3(0.0));
	} else if (show.x == 2) {
		color.rgb = max(texelFetch(bounce, pixel, 0).rgb, vec3(0.0));
	} else if (show.x == 4) {
		return;
	} else if (show.x == 3) {
		color.rgb = made_of.rgb;
	} else {
		color.rgb = max(color.rgb + light, color.rgb * 0.15);
	}
	imageStore(screen, pixel, color);
}
