// SPDX-License-Identifier: GPL-3.0-or-later
// Darker corners and fine grain, laid over the picture without reading it
// back, so it costs next to nothing.
shader_type canvas_item;
render_mode unshaded;

uniform float vignette = 0.32;
uniform float grain = 0.035;

float noise(vec2 at) {
	vec3 p = fract(vec3(at.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec2 out_from = (UV - 0.5) * 2.0;
	float dark = vignette * smoothstep(0.5, 2.0, dot(out_from, out_from));
	// New grain 24 times a second, like film.
	float frame = mod(floor(TIME * 24.0), 97.0);
	float speck = (noise(floor(FRAGCOORD.xy) + frame * 17.0) - 0.5) * 2.0 * grain;
	// Dark specks darken, light ones lift a little; then the corners.
	COLOR = vec4(vec3(step(0.0, speck)) * (1.0 - dark), 1.0 - (1.0 - abs(speck)) * (1.0 - dark));
	COLOR.rgb *= abs(speck) / max(COLOR.a, 0.0001);
}
