// SPDX-License-Identifier: GPL-3.0-or-later
// The dark under a parked car, blackest where its tyres stand. Without it the
// car hovers: the sun's shadow alone leaves the sky's light underneath.
// UV: -1 to 1 over a square somewhat larger than the car.
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

varying flat float there;

void vertex() {
	float away = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
	there = 1.0 - smoothstep(45.0, 60.0, away);
	if (there <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 off = abs(UV);
	float under = (1.0 - smoothstep(0.35, 1.0, off.x)) * (1.0 - smoothstep(0.6, 1.0, off.y));
	// Roughly where anything of this kind has its wheels.
	float tyre = 1.0 - smoothstep(0.0, 1.0, length((off - vec2(0.62, 0.47)) / vec2(0.24, 0.15)));
	ALBEDO = vec3(0.0);
	ALPHA = clamp(under * 0.62 + tyre * 0.4, 0.0, 0.85) * there;
}
