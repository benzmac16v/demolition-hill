// SPDX-License-Identifier: GPL-3.0-or-later
// Glare round a lit headlamp: a card at each lamp that turns to the camera,
// strongest looking down the beam and gone from behind (see CarLights).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.86, 0.66);
// How much rain or fog there is to light up, 0-1.
uniform float haze = 0.0;
// Which lamps still burn: left, right.
instance uniform vec2 burning = vec2(1.0);

varying float strength;

void vertex() {
	// VERTEX is the lamp itself; UV says which corner of its card this is.
	vec3 lamp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 beam = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
	float away = length(lamp);
	float facing = max(dot(beam, -lamp / max(away, 0.01)), 0.0);
	strength = (0.12 + 0.88 * pow(facing, 5.0)) * smoothstep(0.0, 0.25, facing);
	strength *= VERTEX.x < 0.0 ? burning.x : burning.y;
	// A point of light keeps some size on the screen however far off it is.
	float size = (0.4 + 0.012 * away) * mix(1.0, 1.9, haze) * (0.6 + 0.4 * facing);
	vec3 at = lamp * (1.0 - min(0.25 / max(away, 0.3), 0.5));  // clear of the lens
	at.xy += (UV * 2.0 - 1.0) * size * step(0.001, strength);
	POSITION = PROJECTION_MATRIX * vec4(at, 1.0);
}

void fragment() {
	vec2 from = UV * 2.0 - 1.0;
	float r = length(from);
	float edge = smoothstep(1.0, 0.55, r);
	float core = exp(-r * r * 90.0) * 1.6;
	float halo = exp(-r * 6.5) * mix(0.22, 0.6, haze);
	// Dirt on the lens drags the light out sideways a little.
	float streak = exp(-abs(from.y) * 34.0 - abs(from.x) * 4.0) * 0.14;
	ALBEDO = color * (core + halo + streak) * edge * strength;
}
