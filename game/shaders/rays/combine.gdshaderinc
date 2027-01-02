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

// What a matt pixel whose turn it wasn't is made of: as those beside it on the
// same thing that had theirs.
vec4 borrowed_surface(ivec2 pixel, ivec2 size, float ahead, vec3 n) {
	const ivec2 BESIDE[8] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1),
			ivec2(1, 1), ivec2(-1, 1), ivec2(1, -1), ivec2(-1, -1));
	vec4 sum = vec4(0.0);
	float weight = 0.0;
	bool quarter = frame.sky.w > QUARTER;
	for (int i = 0; i < (quarter ? 8 : 4); i++) {
		ivec2 there = pixel + BESIDE[i];
		if (quarter && !had_turn(there)) {
			continue;
		}
		if (any(lessThan(there, ivec2(0))) || any(greaterThanEqual(there, size))) {
			continue;
		}
		float other = texelFetch(screen_depth, there, 0).r;
		if (other <= 0.0) {
			continue;
		}
		vec4 their = texelFetch(screen_normal, there, 0);
		float w = exp(-abs(distance_ahead(other) - ahead) / (0.02 + ahead * 0.02)) * max(dot(unpack_normal(their), n), 0.0);
		w = w * (mirror_share(unpack_roughness(their)) > 0.0 ? 0.1 : 1.0) + 1e-4;
		sum += texelFetch(surface, there, 0) * w;
		weight += w;
	}
	return weight > 0.0 ? sum / weight : vec4(0.3, 0.3, 0.3, 0.0);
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
	bool borrows = frame.sky.w > FEWER && mirror_share(roughness) <= 0.0 && !had_turn(pixel);
	vec4 made_of = borrows ? borrowed_surface(pixel, size, -at.z, unpack_normal(packed)) : texelFetch(surface, pixel, 0);
	float facing = max(dot(unpack_normal(packed), -normalize(at)), 0.02);
	vec3 shine = mirrored(mix(vec3(0.04), made_of.rgb, made_of.a), roughness, facing) * mirror_share(roughness);
	vec3 light = texelFetch(mirror, pixel, 0).rgb * shine;
	vec4 color = imageLoad(screen, pixel);
	vec3 thrown = texelFetch(bounce, pixel, 0).rgb * (1.0 - made_of.a);
	light += max(thrown, vec3(0.0)) * made_of.rgb;
	// Sky that doesn't get here goes in the colour the pixel shows, not the
	// thing's average: grey primer on a red car would lose its red and turn green.
	// What it shows has the sky's own hue in it already.
	light += luminance(min(thrown, vec3(0.0))) * color.rgb * (luminance(made_of.rgb) / max(luminance(color.rgb), 1e-4));
	light *= exp(-length(at) * frame.sky.z);
	if (show.x == 1) {
		color.rgb = max(texelFetch(mirror, pixel, 0).rgb, vec3(0.0));
	} else if (show.x == 2) {
		color.rgb = max(texelFetch(bounce, pixel, 0).rgb, vec3(0.0));
	} else if (show.x == 4) {
		return;
	} else if (show.x == 3) {
		color.rgb = made_of.rgb;
	} else {
		// Never quite black, and all channels alike, so it keeps its hue.
		vec3 part = max(-light, vec3(0.0)) / max(color.rgb, vec3(1e-4));
		float most = max(part.r, max(part.g, part.b));
		color.rgb += light * min(0.85 / max(most, 1e-4), 1.0);
	}
	imageStore(screen, pixel, color);
}
