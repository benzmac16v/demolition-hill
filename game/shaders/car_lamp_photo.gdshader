// SPDX-License-Identifier: GPL-3.0-or-later
// Lamps of the photoreal trial's car: the same vertex colours and per-car values
// as car_lamp.gdshader, with a reflector seen in depth behind moulded glass.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"

uniform float energy = 3.0;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;

// Mud and snow together, see caked_snow.gdshaderinc.
instance uniform float dirt_amount = 0.3;
instance uniform vec2 body_twist = vec2(0.0);
instance uniform float headlight = 1.0;
// How much brighter than usual the red lamps burn (see CarLights).
instance uniform float tail = 1.0;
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
	float dirt = clamp((0.25 + 0.5 * mark.b + 0.25 * mark.a) * mix(0.75, 1.55, mud_in(dirt_amount)), 0.0, 1.3);
	vec2 bump = vec2(0.0);
	// How the light of a burning lamp lies across its lens, about 1 on average,
	// and where the bulb shows through it.
	float spread = 1.0;
	float core = 0.0;
	// Round lamps have 4.5 added to their UV (muscle_mesh.py).
	float ring = step(2.0, UV.x) * step(UV.x, 7.0);
	vec2 glass = UV - vec2(4.5 * ring, 0.0);
	if (abs(glass.x) < 2.0) {
		// A sealed beam. The bowl lies about 6 cm behind the glass: shift what's
		// seen of it by the angle it's seen from.
		vec2 bowl_at = glass - look.xy / max(-look.z, 0.25) * vec2(0.55, 0.80) * 0.75;
		float r = length(bowl_at * vec2(0.92, 1.0));
		// Fluted blocks moulded into the glass.
		vec2 cell = glass * vec2(7.0, 3.5);
		float near = clamp(1.5 - fwidth(cell.x) * 2.2, 0.0, 1.0);
		float flute = sin(cell.x * TAU);
		float bar = smoothstep(0.42, 0.5, abs(fract(cell.y) - 0.5));
		bump.x = flute * 0.42 * near;
		bump.y = (fract(cell.y) - 0.5) * 0.5 * near;
		vec2 bent = bowl_at + vec2(flute, 0.0) * 0.10 * near;
		// The bowl is a mirror: sky off its lower half, road off the upper, both
		// upside down and squeezed towards the bulb. Flat shelves cut off its top
		// and bottom, as the lamp is wider than it is high.
		float shelf = smoothstep(0.80, 0.88, abs(bent.y)) * (1.0 - ring);
		vec3 bowl = normalize(vec3(-bent * vec2(0.85, shelf > 0.5 ? 0.1 : 0.70), -1.0));
		vec3 seen = reflect(-look, bowl);
		float sky = smoothstep(-0.16, 0.10, seen.y + 0.05 * sin(seen.x * 9.0));
		vec3 silver = mix(vec3(0.075, 0.060, 0.045), mix(vec3(0.80, 0.82, 0.85), vec3(0.40, 0.45, 0.52), smoothstep(0.05, 0.75, seen.y)), sky);
		silver *= mix(1.0, 0.30, shelf) * mix(1.0, 0.45, smoothstep(0.75, 1.15, abs(bent.x)));
		// The bulb's hood, and the dark hole round it.
		silver = mix(silver, vec3(0.020), smoothstep(0.26, 0.20, r) * 0.85);
		silver = mix(silver, vec3(0.42, 0.40, 0.36), smoothstep(0.13, 0.10, r));
		silver *= 1.0 - 0.45 * bar * near;
		silver *= 0.80 + 0.20 * flute * near;
		// The rim of the glass, where it is thick and seals to the metal.
		float rim = smoothstep(0.86, 0.96, mix(max(abs(glass.x), abs(glass.y)), length(glass), ring));
		silver = mix(silver, vec3(0.16, 0.17, 0.17), rim * 0.8);
		ALBEDO = mix(silver, vec3(0.26, 0.20, 0.14), clamp(dirt * 0.45 + 0.25 * rim + 0.25 * smoothstep(0.0, -0.9, glass.y) * dirt, 0.0, 0.8));
		METALLIC = 0.25;
		// Lit, every flute shows its own thin picture of the filament.
		float lines = mix(1.0, 0.30 + 2.1 * pow(0.5 + 0.5 * flute, 5.0), near);
		float glow = 0.07 + 0.55 * lines * exp(-r * r * 3.2) + 1.9 * exp(-r * r * 30.0);
		spread = (0.55 + 0.75 * exp(-r * r * 2.0)) * mix(1.0, 0.75 + 0.25 * lines, near);
		core = exp(-r * r * 22.0);
		EMISSION = COLOR.rgb * COLOR.a * energy * mix(1.0, headlight, white) * glow * (1.0 - 0.5 * bar * near) * (1.0 - 0.45 * dirt) * (1.0 - 0.8 * rim);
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
		float off_bulb = (fract(abs(local_pos.x) / 0.165 + 0.18) - 0.5) * 3.4;
		float bulb = 0.45 + 0.75 * exp(-off_bulb * off_bulb);
		spread = (0.45 + 0.65 * bulb) * mix(0.85, glint * 1.3, near);
		core = exp(-off_bulb * off_bulb * 7.0);
		EMISSION = COLOR.rgb * COLOR.a * energy * 0.42 * bulb * mix(0.8, glint * 1.3, near) * mix(1.0, headlight, white);
	}
	ROUGHNESS = 0.07 + 0.25 * dirt * mark.a;
	SPECULAR = 0.55;
	CLEARCOAT = 0.8;
	CLEARCOAT_ROUGHNESS = 0.05 + 0.2 * mark.a;
	float red_lens = step(0.6, COLOR.r) * step(COLOR.g, 0.2);
	if (red_lens > 0.5 && tail > 1.0) {
		// Ultra's burning tail lamps. The tone mapper bleaches a bright red to
		// salmon pink, so the light is pure red and held low enough to stay one:
		// deep when running, brighter under braking with a small hot middle.
		float level = tail * (0.15 * spread + 0.035 * tail * core);
		EMISSION = vec3(level * COLOR.a / 0.4 * energy / 3.0 * (1.0 - 0.45 * dirt), 0.0, 0.0);
		// And the floodlights' white gleam would wash it pink again.
		ALBEDO *= vec3(0.6, 0.15, 0.15);
		METALLIC = 0.0;
		SPECULAR = 0.2;
		CLEARCOAT = 0.15;
	} else {
		EMISSION *= mix(1.0, tail, red_lens);
	}
	// Snow cakes what hangs low, the tail worst; headlamps melt their middles.
	float snow = snow_in(dirt_amount);
	float snowed = 0.0;
	if (snow > 0.0) {
		float lumps = texture(marks, local_pos.xy * 0.43 + 0.3).a * 0.65 + mark.a * 0.35;
		float place = (local_pos.z > 0.0 ? 0.68 : 0.50) * (1.0 - smoothstep(-0.30, 0.34, local_pos.y + (lumps - 0.5) * 0.25));
		float thick = caked_snow(snow, place, lumps) - 0.18 * headlight * step(abs(glass.x), 2.0) * (1.0 - dot(glass, glass) * 0.5);
		snowed = smoothstep(0.34, 0.44, thick);
		float powder = snow * 0.35 * smoothstep(0.35, 0.7, mark.a);
		ALBEDO = mix(ALBEDO, snow_color(thick), max(snowed, powder * 0.6));
		EMISSION *= 1.0 - 0.75 * snowed;
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowed);
		METALLIC *= 1.0 - snowed;
		CLEARCOAT *= 1.0 - snowed;
		bump *= 1.0 - snowed;
	}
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
