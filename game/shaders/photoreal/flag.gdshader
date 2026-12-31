// SPDX-License-Identifier: GPL-3.0-or-later
// A pennant in a light wind (scripts/photoreal/build-fair-models.py).
// UV.x runs from the pole to the tip.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec3 near_color : source_color = vec3(0.35, 0.03, 0.025);
uniform vec3 far_color : source_color = vec3(0.6, 0.57, 0.5);

float wave(vec2 at, float t) {
	return (sin(at.x * 7.0 - t * 5.1 + at.y * 2.0) * 0.12 + sin(at.x * 13.0 - t * 8.3) * 0.035) * at.x;
}

void vertex() {
	float t = TIME + MODEL_MATRIX[3].x * 1.7;
	float here = wave(UV, t);
	float next = wave(UV + vec2(0.02, 0.0), t);
	VERTEX.z += here;
	VERTEX.y -= 0.22 * UV.x * UV.x * (1.0 + 0.4 * sin(t * 1.3));
	NORMAL = normalize(vec3(-(next - here) / (0.02 * 1.7), 0.0, 1.0));
}

void fragment() {
	vec3 cloth = mix(near_color, far_color, step(0.42, UV.x) * (1.0 - step(0.6, UV.x)));
	ALBEDO = cloth;
	// Sun shows through thin cloth.
	BACKLIGHT = cloth * 0.55;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
