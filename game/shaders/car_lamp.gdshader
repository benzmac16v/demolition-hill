// SPDX-License-Identifier: GPL-3.0-or-later
// Lamp lenses for CarParts: vertex colour is the lens colour, vertex alpha
// how brightly it glows (headlights high, tail lamps low, reflectors 0).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform float energy = 3.0;
// Headlights only: 0 once the nose is smashed in (see CarLights).
instance uniform float headlight = 1.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	ALBEDO = COLOR.rgb * 0.35;
	ROUGHNESS = 0.1;
	SPECULAR = 0.7;
	// Moulded ribs in the lens, and a bulb somewhere behind it: brighter in
	// some parts than others instead of a flat glowing block.
	float ribs = 0.5 + 0.5 * sin(local_pos.x * 420.0);
	ribs = mix(0.6, ribs, clamp(0.006 / max(fwidth(local_pos.x), 1e-5), 0.0, 1.0));
	float bulb = 0.5 + 0.5 * cos(local_pos.x * 22.0);
	float white = smoothstep(0.5, 0.9, COLOR.g);
	EMISSION = COLOR.rgb * COLOR.a * energy * mix(mix(0.25, 1.1, ribs) * mix(0.45, 1.25, bulb), headlight, white);
}
