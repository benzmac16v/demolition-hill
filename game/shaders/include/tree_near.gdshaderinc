// SPDX-License-Identifier: GPL-3.0-or-later
// Where the meshes of the nearest trees give way to pictures of them: both work
// it out alike, so each dot on the screen belongs to one of the two.

const float NEAR_TO = 85.0; // metres from the camera
const float NEAR_FADE = 18.0;

float near_tree_gone(vec3 root, vec3 camera) {
	return smoothstep(NEAR_TO, NEAR_TO + NEAR_FADE, distance(root, camera));
}

// A different value from 0 to 1 for each dot; temporal anti-aliasing blends them.
float near_tree_dots(vec2 dot_at) {
	return fract(52.9829189 * fract(dot(floor(dot_at), vec2(0.06711056, 0.00583715))));
}
