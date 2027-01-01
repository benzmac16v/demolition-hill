// SPDX-License-Identifier: GPL-3.0-or-later
// Lamps of farms and lanes far off in the dark: points that face the camera and
// never get smaller than a pixel and a bit. The instance colour is its light.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

// How much of the light gets through the air, per metre.
uniform float haze = 0.001;

varying vec3 shine;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float dist = distance(CAMERA_POSITION_WORLD, root);
	// About three pixels across, whatever the screen.
	float size = max(0.35, dist * 6.5 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	vec4 middle = VIEW_MATRIX * vec4(root, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(middle.xyz + vec3(VERTEX.xy * size, 0.0), 1.0);
	shine = COLOR.rgb * exp(-haze * dist);
}

void fragment() {
	vec2 off = UV * 2.0 - 1.0;
	ALBEDO = shine * max(1.0 - dot(off, off), 0.0);
}
