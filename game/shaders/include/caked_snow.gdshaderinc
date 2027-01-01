// SPDX-License-Identifier: GPL-3.0-or-later
// Snow packed onto a car on the snow track.

// Cars have no room for another value of their own, so `dirt_amount` holds
// both: the mud (0-1) behind the point, the snow in 64ths before it. See
// Car.coat().
float mud_in(float coat) {
	return fract(coat);
}

float snow_in(float coat) {
	return floor(coat) / 64.0;
}

// How much of this spot is covered. `place` is how much lands there, 0-1,
// and `lumps` a noise round 0.5: it starts as crumbs and grows together.
float caked_snow(float snow, float place, float lumps) {
	return snow * place * 1.25 + (lumps - 0.5) * 1.5;
}

vec3 snow_color(float thick) {
	return mix(vec3(0.5, 0.55, 0.62), vec3(0.74, 0.78, 0.84), smoothstep(0.35, 0.7, thick));
}

// Leans the normal the way a layer `height` metres thick swells.
vec3 swell(vec3 normal, vec3 at, float height) {
	vec3 dx = dFdx(at);
	vec3 dy = dFdy(at);
	vec3 a = cross(dy, normal);
	vec3 b = cross(normal, dx);
	float area = dot(dx, a);
	return normalize(abs(area) * normal - sign(area) * (dFdx(height) * a + dFdy(height) * b) + normal * 1e-9);
}
