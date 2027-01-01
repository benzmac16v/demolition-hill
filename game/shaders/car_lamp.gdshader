// SPDX-License-Identifier: GPL-3.0-or-later
// Lamp lenses for CarParts: vertex colour is the lens colour, vertex alpha
// how brightly it glows (headlights high, tail lamps low, reflectors 0).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);

uniform float energy = 3.0;
// Headlights only: 0 once the nose is smashed in (see CarLights).
instance uniform float headlight = 1.0;
// How much brighter than usual the red lamps burn (see CarLights).
instance uniform float tail = 1.0;

// How battered the nose (x) and the tail (y) are, 0-1. The left lamp cracks
// and breaks first, then the right (see CarLights.strength).
instance uniform vec2 battered = vec2(0.0);

varying vec3 local_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5);
}

void vertex() {
	local_pos = VERTEX;
	twist_body(VERTEX, NORMAL, body_twist);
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

	if (abs(UV.x) < 2.0) {
		// A sealed beam: a bright bulb in a silvered bowl behind fluted glass.
		float r = length(UV);
		float fine = clamp(1.4 - fwidth(UV.x) * 11.0, 0.0, 1.0);
		float flutes = mix(0.85, 0.7 + 0.3 * abs(sin(UV.x * 17.0)), fine);
		flutes *= 1.0 - 0.3 * fine * (1.0 - smoothstep(0.02, 0.05, abs(abs(UV.y) - 0.33)));
		float bowl = mix(1.0, 0.45, smoothstep(0.3, 0.95, r));
		ALBEDO = mix(vec3(0.62), COLOR.rgb, 0.4) * flutes * bowl;
		METALLIC = 0.75;
		ROUGHNESS = 0.16;
		SPECULAR = 0.8;
		EMISSION = COLOR.rgb * COLOR.a * energy * flutes * (0.1 + 1.25 * exp(-r * r * 6.0)) * mix(1.0, headlight, white);
	}

	EMISSION *= mix(1.0, tail, step(0.6, COLOR.r) * step(COLOR.g, 0.2));

	float wear = local_pos.z < 0.0 ? battered.x : battered.y;
	float breaks_at = local_pos.x < 0.0 ? 0.55 : 0.88;
	if (wear > breaks_at - 0.25) {
		// Splinters: slanted cells whose edges are the cracks.
		vec2 at = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * local_pos.xy * vec2(24.0, 38.0);
		at.x += 0.6 * sin(at.y * 1.7);
		vec2 edge = min(fract(at), 1.0 - fract(at));
		float crack = 1.0 - smoothstep(0.03, 0.09, min(edge.x, edge.y));
		if (wear > breaks_at) {
			// Most of the glass is gone; a few pieces hang on in the rim.
			float left = step(0.78, hash(floor(at)));
			METALLIC = 0.0;
			ALBEDO = mix(vec3(0.012), COLOR.rgb * 0.3, left * (1.0 - crack));
			ROUGHNESS = mix(0.95, 0.1, left);
			EMISSION = vec3(0.0);
		} else {
			ALBEDO = mix(ALBEDO, vec3(0.5), crack);
			EMISSION *= 1.0 - 0.7 * crack;
		}
	}
}
