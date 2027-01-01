// SPDX-License-Identifier: GPL-3.0-or-later
// The shade between people and what they sit and stand on. UV: -1 to 1.
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

#include "res://shaders/photoreal/crowd_common.gdshaderinc"

uniform float strength : hint_range(0.0, 1.0) = 0.75;

varying flat float there;

void vertex() {
	bool seat = VERTEX.y > -0.2;
	bool stands = pick(fract(INSTANCE_CUSTOM.a), 30.0) < 0.13;
	// Nobody's on that seat if they're standing.
	there = seat && stands ? 0.0 : 1.0;
	float away = distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD);
	there *= 1.0 - smoothstep(18.0, 30.0, away);
	if (there <= 0.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	float middle = clamp(1.0 - length(UV), 0.0, 1.0);
	ALBEDO = vec3(0.0);
	ALPHA = smoothstep(0.0, 0.75, middle) * strength * there;
}
