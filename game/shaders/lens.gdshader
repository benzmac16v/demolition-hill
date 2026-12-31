// SPDX-License-Identifier: GPL-3.0-or-later
// Darker corners and fine grain, laid over the picture without reading it
// back, so it costs next to nothing.
shader_type canvas_item;
render_mode unshaded;

uniform float vignette = 0.32;
uniform float grain = 0.035;
// Whether it's blended in linear light, as it is for an HDR picture. The same
// amounts would be far stronger there in the dark.
uniform bool linear_light = false;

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
	float lift = max(speck, 0.0);
	float keep = (1.0 - abs(speck)) * (1.0 - dark);
	if (linear_light) {
		lift /= 12.92;  // sRGB's slope near black
		keep = (1.0 - lift) * pow((1.0 - max(-speck, 0.0)) * (1.0 - dark), 2.2);
	}
	COLOR.a = 1.0 - keep;
	COLOR.rgb = vec3(lift * (1.0 - dark) / max(COLOR.a, 0.0001));
}
