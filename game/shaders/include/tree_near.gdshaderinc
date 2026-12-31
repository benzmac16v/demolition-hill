// SPDX-License-Identifier: GPL-3.0-or-later
// Where the meshes of the nearest trees give way to pictures of them: both work
// it out alike, so each dot on the screen belongs to one of the two.

const float NEAR_TO = 85.0; // metres from the camera
const float NEAR_FADE = 18.0;

// How much snow lies on a leaf or twig: `up` is how far it faces upward, `noise`
// 0-1 has it lie in lumps, `deep` how far in it is, 1 on the outside.
float snow_on(float fallen, float up, float noise, float deep, bool needles) {
	// Every bough of a fir carries its own, whichever way the crown faces there.
	up = needles ? mix(up, 0.35, 0.4) : up;
	float lies = up * 0.9 + (noise - 0.5) * 1.1 + (needles ? 0.28 : -0.12) - (1.0 - fallen) * 0.9;
	return smoothstep(0.18, 0.62, lies) * mix(0.35, 1.0, deep) * (needles ? 0.95 : 0.8);
}

const vec3 TREE_SNOW = vec3(0.60, 0.64, 0.70);

float near_tree_gone(vec3 root, vec3 camera) {
	return smoothstep(NEAR_TO, NEAR_TO + NEAR_FADE, distance(root, camera));
}

// A different value from 0 to 1 for each dot; temporal anti-aliasing blends them.
float near_tree_dots(vec2 dot_at) {
	return fract(52.9829189 * fract(dot(floor(dot_at), vec2(0.06711056, 0.00583715))));
}
