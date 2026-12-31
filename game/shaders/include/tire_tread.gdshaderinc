// SPDX-License-Identifier: GPL-3.0-or-later
// The tread patterns of car_tire and car_tire_photo.

// Which set is on, as in Tires.Kind: 0 all-terrain, 1 dirt, 2 mud, 3 slicks,
// 4 rain, 5 studded snow.
instance uniform float tread_kind = 0.0;

float ridge(float x, float gap, float soft) {
	return smoothstep(gap - soft, gap + soft, x) * smoothstep(gap - soft, gap + soft, 1.0 - x);
}

// Steel studs, two rows a side: 1 on a stud.
float stud(float around, float a) {
	vec2 at = vec2((fract(around * 22.0 + step(0.45, abs(a)) * 0.5) - 0.5) * 3.2, (abs(abs(a) - 0.45) - 0.24) * 3.6);
	return 1.0 - smoothstep(0.1, 0.16, length(at));
}

// Height of the tread. `a` is -1..1 across. The all-terrains have two staggered
// rows of angled blocks down the middle and big lugs over the shoulders.
float tread(float around, float a, float soft) {
	float side = step(0.0, a);
	float b = abs(a);
	if (tread_kind > 4.5) {
		// Small blocks, each cut across by fine sipes.
		float row = floor(b * 3.0);
		float block = ridge(fract(around * 44.0 + row * 0.5 + side * 0.25), 0.12, soft) * ridge(fract(b * 3.0), 0.07, soft);
		return block * (1.0 - 0.3 * smoothstep(0.7, 1.0, sin(around * TAU * 176.0)) * (1.0 - soft * 2.0));
	} else if (tread_kind > 3.5) {
		// Three deep channels all the way round, and curved ones feeding them.
		float channels = smoothstep(0.05, 0.09, b) * smoothstep(0.05, 0.09, abs(b - 0.45));
		return channels * mix(1.0, ridge(fract(around * 20.0 - b * b * 1.6), 0.1, soft), smoothstep(0.08, 0.2, b));
	} else if (tread_kind > 2.5) {
		return 1.0;
	} else if (tread_kind > 1.5) {
		// Chevrons of tall lugs with wide gaps.
		return ridge(fract(around * 17.0 + side * 0.5 - b * 0.7), 0.24, soft) * smoothstep(0.02, 0.08, b);
	} else if (tread_kind > 0.5) {
		// A grid of square blocks.
		return ridge(fract(around * 34.0), 0.13, soft) * ridge(fract(a * 2.5 + 0.5), 0.08, soft);
	}
	float blocks = ridge(fract(around * 30.0 + side * 0.5 + b * 1.1), 0.13, soft) * ridge(clamp(b / 0.52, 0.0, 1.0), 0.08, soft);
	float lugs = ridge(fract(around * 24.0 + side * 0.4 - b * 0.35), 0.17, soft) * smoothstep(0.56, 0.6 + soft, b);
	return max(blocks, lugs);
}
