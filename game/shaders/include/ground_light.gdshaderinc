// SPDX-License-Identifier: GPL-3.0-or-later
// Light that the ground throws back up, and the sky that cars standing on it
// keep off; on the Ultra preset (GroundLight). Everything comes out of one
// photo of the track from above, taken as the round loads, so it costs a few
// texture reads, never lags behind and never flickers.

// x how much of it, 0 on the other presets; y metres to a pixel of the photo;
// z the sky's mean brightness; w how many cars there are.
global uniform vec4 dh_ground_light;
// The photo's corner (x, z) and 1 / its size.
global uniform vec4 dh_ground_area;
// rgb the light off the ground that the sky's picture has in it already.
global uniform vec4 dh_ground_even;
// Towards what lights the ground.
global uniform vec4 dh_ground_sun;
global uniform sampler2D dh_ground_photo : filter_linear_mipmap, repeat_disable;
global uniform sampler2D dh_ground_heights : filter_linear, repeat_disable;
// A column for each car: its middle and reach, two rows of where its sides
// point (x and z; they're level enough for that), half its size.
global uniform sampler2D dh_ground_cars : filter_nearest, repeat_disable;

const float GROUND_CAR_REACH = 6.5; // metres from its middle
// Under a car some light still comes off its floor and what's round it.
const float SKY_KEPT_OFF = 0.75;
const float GROUND_KEPT_OFF = 0.9;

// One edge's part in how much of the view over a surface facing `n` a flat
// shape fills (Lambert's formula; what the corners are seen from is at 0).
float ground_edge(vec3 a, vec3 b, vec3 n) {
	vec3 across = cross(a, b);
	return acos(clamp(dot(a, b), -1.0, 1.0)) * dot(across, n) / max(length(across), 1e-5);
}

float ground_face(vec3 middle, vec3 u, vec3 v, vec3 n) {
	vec3 a = normalize(middle - u - v);
	vec3 b = normalize(middle + u - v);
	vec3 c = normalize(middle + u + v);
	vec3 d = normalize(middle - u + v);
	return abs(ground_edge(a, b, n) + ground_edge(b, c, n) + ground_edge(c, d, n) + ground_edge(d, a, n)) / TAU;
}

// Share of the view from `p`, over a surface facing `n`, that a box of half
// size `b` round the origin fills.
float ground_box(vec3 p, vec3 n, vec3 b) {
	vec3 side = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(p, vec3(0.0)));
	float filled = 0.0;
	// Only the faces turned this way show.
	if (abs(p.x) > b.x) {
		filled += ground_face(vec3(side.x * b.x, 0.0, 0.0) - p, vec3(0.0, b.y, 0.0), vec3(0.0, 0.0, b.z), n);
	}
	if (abs(p.y) > b.y) {
		filled += ground_face(vec3(0.0, side.y * b.y, 0.0) - p, vec3(b.x, 0.0, 0.0), vec3(0.0, 0.0, b.z), n);
	}
	if (abs(p.z) > b.z) {
		filled += ground_face(vec3(0.0, 0.0, side.z * b.z) - p, vec3(b.x, 0.0, 0.0), vec3(0.0, b.y, 0.0), n);
	}
	return min(filled, 1.0);
}

// For IRRADIANCE: the light to put in place of the sky's, and how much of the
// sky's that replaces. `place` and `n` are in the world.
vec4 ground_light(vec3 place, vec3 n) {
	if (dh_ground_light.x <= 0.0) {
		return vec4(0.0);
	}
	vec2 on_photo = (place.xz - dh_ground_area.xy) * dh_ground_area.zw;
	vec2 inside = min(on_photo, 1.0 - on_photo);
	float covered = smoothstep(0.0, 0.05, min(inside.x, inside.y)) * dh_ground_light.x;
	if (covered <= 0.0) {
		return vec4(0.0);
	}
	float open = 1.0;
	// The two nearest cars' shadows matter to what the ground gives back.
	ivec2 near = ivec2(-1);
	vec2 near_by = vec2(GROUND_CAR_REACH * GROUND_CAR_REACH);
	int cars = int(dh_ground_light.w);
	for (int i = 0; i < cars; i++) {
		vec3 away = place - texelFetch(dh_ground_cars, ivec2(i, 0), 0).xyz;
		float off = dot(away, away);
		if (off > GROUND_CAR_REACH * GROUND_CAR_REACH) {
			continue;
		}
		if (off < near_by.x) {
			near = ivec2(i, near.x);
			near_by = vec2(off, near_by.x);
		} else if (off < near_by.y) {
			near.y = i;
			near_by.y = off;
		}
		vec3 right = texelFetch(dh_ground_cars, ivec2(i, 1), 0).xyz;
		vec3 back = texelFetch(dh_ground_cars, ivec2(i, 2), 0).xyz;
		mat3 turn = mat3(right, cross(back, right), back);
		vec3 b = texelFetch(dh_ground_cars, ivec2(i, 3), 0).xyz;
		vec3 p = away * turn;
		// A car doesn't stand in its own way.
		float apart = smoothstep(0.05, 0.2, length(max(abs(p) - b, 0.0)));
		apart *= smoothstep(GROUND_CAR_REACH * GROUND_CAR_REACH, GROUND_CAR_REACH * GROUND_CAR_REACH * 0.4, off);
		if (apart > 0.0) {
			open *= 1.0 - ground_box(p, n * turn, b) * apart * SKY_KEPT_OFF;
		}
	}

	float down = 0.5 - 0.5 * n.y; // the ground's share of the view
	vec3 light = vec3(0.0);
	if (down > 0.02) {
		float high = clamp(place.y - textureLod(dh_ground_heights, on_photo, 0.0).r, 0.08, 60.0);
		vec2 forward = length(n.xz) < 0.02 ? vec2(1.0, 0.0) : normalize(n.xz);
		vec2 aside = vec2(-forward.y, forward.x);
		// Cones down to the ground: close by, further and far off, each to
		// three sides and behind. How steeply out, and how much view each has.
		const vec2 RINGS[3] = {vec2(0.45, 0.25), vec2(1.3, 0.35), vec2(4.0, 0.4)};
		const vec2 SIDES[4] = {vec2(1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0), vec2(-1.0, 0.0)};
		float total = 0.0;
		for (int ring = 0; ring < 3; ring++) {
			float out_by = RINGS[ring].x;
			for (int k = 0; k < 4; k++) {
				vec2 way = forward * SIDES[k].x + aside * SIDES[k].y;
				float weight = dot(normalize(vec3(way.x * out_by, -1.0, way.y * out_by)), n) * RINGS[ring].y;
				if (weight <= 0.0) {
					continue;
				}
				vec2 spot = place.xz + way * out_by * high;
				float wide = high * (0.5 + out_by) * 0.9;
				vec3 seen = textureLod(dh_ground_photo, (spot - dh_ground_area.xy) * dh_ground_area.zw, max(log2(wide / dh_ground_light.y), 0.0)).rgb;
				// There were no cars in the photo: in their shade it's darker.
				for (int c = 0; c < 2 && ring < 2; c++) {
					if (near[c] < 0) {
						break;
					}
					vec2 right = normalize(texelFetch(dh_ground_cars, ivec2(near[c], 1), 0).xz);
					vec2 b = texelFetch(dh_ground_cars, ivec2(near[c], 3), 0).xz;
					vec2 off = spot + dh_ground_sun.xz * (0.7 / max(dh_ground_sun.y, 0.25)) - texelFetch(dh_ground_cars, ivec2(near[c], 0), 0).xz;
					vec2 beyond = abs(vec2(dot(off, right), dot(off, vec2(-right.y, right.x)))) - b;
					seen *= 1.0 - GROUND_KEPT_OFF * (1.0 - smoothstep(-0.2, 0.4 + wide * 0.5, length(max(beyond, 0.0))));
				}
				light += seen * weight;
				total += weight;
			}
		}
		light *= down / max(total, 1e-4);
	}
	// The sky's picture has one even ground in it for everywhere: that goes,
	// and what's really round here takes its place.
	float even = dot(dh_ground_even.rgb, vec3(0.2126, 0.7152, 0.0722)) * down;
	float sky = dh_ground_light.z * (1.0 - down);
	float gone = clamp(1.0 - mix(1.0, sky / max(sky + even, 1e-5) * open, covered), 0.01, 1.0);
	return vec4(light * covered * dh_ground_even.w / gone, gone);
}
