// SPDX-License-Identifier: GPL-3.0-or-later
// The fair's coloured bulbs in the photoreal trial: painted glass by day,
// with a hot middle at night. COLOR is the glass (black: the socket).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// As FairDressing's own bulbs: under 1 they're off.
uniform float brightness = 3.0;

void fragment() {
	float glass = step(0.01, max(COLOR.r, max(COLOR.g, COLOR.b)));
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(vec3(0.015), COLOR.rgb * 0.5, glass);
	ROUGHNESS = mix(0.6, 0.12, glass);
	SPECULAR = 0.6;
	float lit = step(1.0, brightness) * brightness;
	EMISSION = COLOR.rgb * mix(COLOR.rgb, vec3(1.0), 0.25 * facing * facing) * lit * mix(0.45, 1.3, facing * facing);
}
