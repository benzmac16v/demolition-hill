// SPDX-License-Identifier: GPL-3.0-or-later
// Lamp lenses for CarParts: vertex colour is the lens colour, vertex alpha
// how brightly it glows (headlights high, tail lamps low, reflectors 0).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float energy = 3.0;

void fragment() {
	ALBEDO = COLOR.rgb * 0.35;
	ROUGHNESS = 0.1;
	SPECULAR = 0.7;
	EMISSION = COLOR.rgb * COLOR.a * energy;
}
