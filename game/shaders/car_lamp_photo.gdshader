// SPDX-License-Identifier: GPL-3.0-or-later
// Lamps of the photoreal trial's car: the same vertex colours and per-car values
// as car_lamp.gdshader, with a reflector seen in depth behind moulded glass.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"

uniform float energy = 3.0;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;

instance uniform vec2 body_twist = vec2(0.0);
instance uniform float headlight = 1.0;
instance uniform vec2 battered = vec2(0.0);

varying vec3 local_pos;
varying vec3 local_view;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5);
}

void vertex() {
	local_pos = VERTEX;
	local_view = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX;
	twist_body(VERTEX, NORMAL, body_twist);
}

void fragment() {
	vec3 look = normalize(local_view);
	float white = smoothstep(0.5, 0.9, COLOR.g);
	vec4 mark = texture(marks, local_pos.xy * 1.3 + local_pos.z);
	float dirt = 0.25 + 0.5 * mark.b + 0.25 * mark.a;
	vec2 bump = vec2(0.0);
	if (abs(UV.x) < 2.0) {
		// A sealed beam. The bowl lies about 6 cm behind the glass: shift what's
		// seen of it by the angle it's seen from.
		vec2 bowl_at = UV - look.xy / max(-look.z, 0.25) * vec2(0.55, 0.80) * 0.75;
		float r = length(bowl_at * vec2(0.92, 1.0));
		// Fluted blocks moulded into the glass.
		vec2 cell = UV * vec2(7.0, 3.5);
		float near = clamp(1.5 - fwidth(cell.x) * 2.2, 0.0, 1.0);
		float flute = sin(cell.x * TAU);
		float bar = smoothstep(0.42, 0.5, abs(fract(cell.y) - 0.5));
		bump.x = flute * 0.42 * near;
		bump.y = (fract(cell.y) - 0.5) * 0.5 * near;
		vec2 bent = bowl_at + vec2(flute, 0.0) * 0.10 * near;
		// Silver bowl: bright where it faces the sky, dark where it faces the road.
		float shade = 0.5 + 0.5 * bent.y;
		vec3 silver = mix(vec3(0.10, 0.10, 0.11), vec3(0.72, 0.74, 0.77), smoothstep(0.15, 0.95, shade + 0.25 * sin(bent.x * 5.0)));
		silver *= mix(1.0, 0.28, smoothstep(0.45, 1.25, r));
		float bulb = exp(-r * r * 22.0);
		silver = mix(silver, vec3(0.30, 0.28, 0.24), smoothstep(0.17, 0.12, r) * 0.8);
		silver *= 1.0 - 0.25 * bar * near;
		ALBEDO = mix(silver, vec3(0.30, 0.24, 0.18), dirt * 0.30);
		METALLIC = 0.35;
		EMISSION = COLOR.rgb * COLOR.a * energy * mix(1.0, headlight, white) * (0.16 + 1.5 * bulb + 0.55 * exp(-r * r * 4.0)) * (0.82 + 0.18 * flute * near) * (1.0 - 0.35 * dirt);
	} else {
		// Moulded plastic: pyramids inside the lens, a bulb somewhere behind.
		vec2 cell = local_pos.xy * 110.0;
		float near = clamp(1.4 - fwidth(cell.x) * 1.6, 0.0, 1.0);
		vec2 facet = fract(cell) - 0.5;
		vec2 slope = vec2(sign(facet.x) * step(abs(facet.y), abs(facet.x)), sign(facet.y) * step(abs(facet.x), abs(facet.y)));
		float glint = mix(0.6, 0.35 + 0.65 * max(0.0, dot(normalize(vec3(slope * 0.8, 1.0)), abs(look))), near);
		vec3 lens = COLOR.rgb;
		ALBEDO = lens * 0.5 * mix(vec3(0.42), vec3(1.0), glint * 0.6) * (1.0 - 0.35 * dirt);
		ALBEDO = mix(ALBEDO, vec3(0.22, 0.16, 0.11), dirt * 0.22);
		bump = slope * 0.10 * near;
		float bulb = 0.45 + 0.75 * exp(-pow((fract(abs(local_pos.x) / 0.165 + 0.18) - 0.5) * 3.4, 2.0));
		EMISSION = COLOR.rgb * COLOR.a * energy * 0.42 * bulb * mix(0.8, glint * 1.3, near) * mix(1.0, headlight, white);
	}
	ROUGHNESS = 0.07 + 0.25 * dirt * mark.a;
	SPECULAR = 0.55;
	CLEARCOAT = 0.8;
	CLEARCOAT_ROUGHNESS = 0.05 + 0.2 * mark.a;
	// Only bends light across the lens; there are no tangents to go by.
	vec3 across = (VIEW_MATRIX * MODEL_MATRIX * vec4(bump.x, bump.y, 0.0, 0.0)).xyz;
	NORMAL = normalize(NORMAL + across * 0.55);

	// Cracks, then shards left in the rim, as car_lamp.
	float wear = local_pos.z < 0.0 ? battered.x : battered.y;
	float breaks_at = local_pos.x < 0.0 ? 0.55 : 0.88;
	if (wear > breaks_at - 0.25) {
		vec2 at = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * local_pos.xy * vec2(24.0, 38.0);
		at.x += 0.6 * sin(at.y * 1.7);
		vec2 edge = min(fract(at), 1.0 - fract(at));
		float crack = 1.0 - smoothstep(0.02, 0.06, min(edge.x, edge.y));
		if (wear > breaks_at) {
			float left = step(0.78, hash(floor(at)));
			METALLIC = 0.0;
			ALBEDO = mix(vec3(0.012), COLOR.rgb * 0.3, left * (1.0 - crack));
			ROUGHNESS = mix(0.95, 0.1, left);
			CLEARCOAT = left;
			EMISSION = vec3(0.0);
		} else {
			ALBEDO = mix(ALBEDO, vec3(0.5), crack);
			EMISSION *= 1.0 - 0.7 * crack;
		}
	}
}
