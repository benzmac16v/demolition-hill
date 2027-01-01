// SPDX-License-Identifier: GPL-3.0-or-later
// Ultra's air between the eye and the land beyond the fairground: the farther
// a ridge the more of the sky's colour is on it, valleys hold more than tops,
// and toward a low sun it shines. Set by PhotoSky.air().

uniform vec3 aerial_near = vec3(0.24, 0.33, 0.48);
uniform vec3 aerial_far = vec3(0.36, 0.48, 0.7);
uniform vec3 aerial_sunward = vec3(0.0);
uniform vec3 aerial_sun = vec3(0.0, 1.0, 0.0);
uniform float aerial_density = 0.0015;

// rgb: the air's colour; a: how much of what's behind it it takes. `base` and
// `base_color` are the haze this land has on High, which is never lessened.
vec4 aerial(vec3 out_there, vec3 eye, float base, vec3 base_color) {
	vec3 gone = out_there - eye;
	float dist = length(gone);
	float deep = 1.0 - exp(-aerial_density * max(dist - 110.0, 0.0) * mix(1.3, 0.75, smoothstep(5.0, 80.0, out_there.y)));
	vec3 colour = mix(aerial_near, aerial_far, smoothstep(250.0, 1000.0, dist));
	colour += aerial_sunward * pow(max(dot(gone / max(dist, 1.0), aerial_sun), 0.0), 3.0);
	float amount = max(deep, base);
	return vec4(mix(base_color, colour, deep / max(amount, 1e-4)), amount);
}
