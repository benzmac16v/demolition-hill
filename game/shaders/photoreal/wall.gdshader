// SPDX-License-Identifier: GPL-3.0-or-later
// The concrete barrier for the photoreal trial: precast panels knocked about,
// whitewashed or lettered by hand long ago, stained, scuffed and caked in clay.
// PhotorealWalls strings them together; their relief comes from
// scripts/photoreal/build-wall-panels.py, the rest from wall_common.
//
// UV: in the sheets of all panels. UV2: metres along the lap and up from the
// track. COLOR.r: steel, .g: the dark between two panels.
// CUSTOM0: cosine and sine of the panel's turn, its own number (0-1, negative
// if the track is on its -X side), and whether its Z runs with the lap.
// CUSTOM1: two sponsors' signs, each as row + age and where its middle is
// along the lap; row 0: none.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/photoreal/wall_common.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

// The surface's normal in the panel's axes.
uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_disable;
// r: broken open, g: light in its hollows, b: mended with cement.
uniform sampler2D damage : filter_linear_mipmap_anisotropic, repeat_disable;
// Stones, for what shows where it's broken.
uniform sampler2D stones : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float rows = 8.0;
uniform float top = 1.1;
uniform float sign_middle = 0.594;
uniform vec2 sign_size = vec2(6.4, 0.86);

varying flat vec4 panel;
varying flat vec4 lettering;
varying vec3 world_pos;

void vertex() {
	panel = CUSTOM0;
	lettering = CUSTOM1;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 turned(vec3 v) {
	return vec3(panel.x * v.x + panel.y * v.z, v.y, -panel.y * v.x + panel.x * v.z);
}

void fragment() {
	float shade = abs(panel.z);
	vec3 local = texture(relief, UV).rgb * 2.0 - 1.0;
	vec3 harm = texture(damage, UV).rgb;
	float level = smoothstep(0.5, 0.8, local.y);
	// The track's side of it.
	float raced = step(0.0, local.x * sign(panel.z)) * (1.0 - level);
	vec2 at = UV2;
	if (level > 0.5) {
		at.y = top + dot(world_pos.xz, turned(vec3(1.0, 0.0, 0.0)).xz);
	}
	Wall w = bare_wall(at, shade);
	// No two castings came out the same, nor in the same year.
	float year = fract(shade * 17.3);
	w.albedo *= mix(0.72, 1.18, fract(shade * 7.7)) * mix(vec3(1.05, 0.99, 0.9), vec3(0.95, 1.0, 1.04), year);
	w.albedo *= mix(0.85, 1.1, wall_noise(at * vec2(0.13, 0.21) + 0.77));

	// Mended: smooth grey cement, newer than the rest.
	w.albedo = mix(w.albedo, mix(vec3(0.3, 0.295, 0.28), vec3(0.19, 0.185, 0.175), year) * mix(0.85, 1.1, wall_noise(at * 1.3)), harm.b * 0.85);
	w.bump *= 1.0 - harm.b * 0.7;

	float fine = wall_noise(at * 3.4);
	float loss = harm.r * 0.9 + (w.height - 0.45) * 0.5 + fine * 0.3 - harm.g * 0.25 + 0.25;
	// Long stretches were whitewashed once, the turns with a red edge on top.
	float stretch = wall_noise(vec2(at.x * 0.011 + 0.31, 0.63));
	float whitened = smoothstep(0.5, 0.53, stretch + (shade - 0.5) * 0.05) * max(raced, level) * step(0.06, at.y);
	float flaked = smoothstep(0.66, 0.78, loss + wall_noise(at * vec2(0.5, 0.62) + shade) * 0.62 + smoothstep(0.35, 0.05, at.y) * 0.35);
	float coat = whitened * (1.0 - flaked);
	float rim = step(top - 0.17 + (fine - 0.5) * 0.012, at.y) * step(0.56, stretch);
	w.albedo = mix(w.albedo, mix(vec3(0.56, 0.55, 0.51), vec3(0.33, 0.06, 0.045), rim) * mix(0.8, 1.05, fine), coat * 0.9);
	w.roughness = mix(w.roughness, 0.7, coat);
	w.bump *= 1.0 - coat * 0.35;

	// Lettered by hand: thin on the high spots, gone where the concrete is.
	for (int i = 0; i < 2; i++) {
		vec2 one = i == 0 ? lettering.xy : lettering.zw;
		vec2 on = vec2(0.5 - (at.x - one.y) * sign(panel.z) * panel.w / sign_size.x, 0.5 - (at.y - sign_middle) / sign_size.y);
		vec2 dx = dFdx(on);
		vec2 dy = dFdy(on);
		if (one.x < 1.0 || raced < 0.5 || any(lessThan(on, vec2(0.0))) || any(greaterThan(on, vec2(1.0)))) {
			continue;
		}
		float old = fract(one.x);
		vec2 uv = vec2(on.x, (floor(one.x) + mix(0.005, 0.995, on.y)) / rows);
		vec3 paint = textureGrad(signs, uv, dx, dy / vec2(1.0, rows)).rgb;
		float gone = smoothstep(0.86, 0.97, loss * 0.85 + wall_noise(at * vec2(0.55, 0.7) + old) * 0.5 + old * 0.33);
		vec2 in_from = (0.5 - abs(on - 0.5)) * sign_size;
		gone = max(gone, smoothstep(0.014, 0.0, min(in_from.x, in_from.y) + (fine - 0.5) * 0.02));
		float faded = wall_noise(at * vec2(0.3, 0.9) + old);
		paint = mix(paint, vec3(dot(paint, vec3(0.33))) + 0.03, 0.14 + old * 0.3) * mix(0.66, 1.0, faded);
		w.albedo = mix(w.albedo, paint, (1.0 - gone) * mix(0.97, 0.8, smoothstep(0.55, 0.8, w.height)));
		w.roughness = mix(0.6, w.roughness, gone);
	}

	// Broken open: sand and river stones, paler where it's fresh.
	vec3 pebbles = texture(stones, at / 0.9).rgb;
	float stone = dot(pebbles, vec3(0.3, 0.6, 0.1));
	float fresh = smoothstep(0.45, 0.65, wall_noise(at * vec2(0.4, 0.5) + shade * 5.0));
	vec3 inside = mix(vec3(stone), pebbles, 0.55) * mix(1.05, 1.75, fresh) * mix(0.75, 1.05, smoothstep(0.1, 0.35, stone));
	w.albedo = mix(w.albedo, inside, harm.r);
	w.roughness = mix(w.roughness, 0.97, harm.r);
	w.bump *= 1.0 - harm.r * 0.6;
	w.albedo *= mix(0.42, 1.0, harm.g);
	w.ao *= mix(0.45, 1.0, harm.g);

	if (level > 0.5) {
		// Dust settles there, and lichen.
		float lie = wall_noise(at * 0.35);
		w.albedo = mix(w.albedo, mix(vec3(0.27, 0.19, 0.125), vec3(0.6), winter), (0.25 + 0.5 * smoothstep(0.35, 0.65, lie)) * clay_thrown);
		float lichen = smoothstep(0.66, 0.72, wall_noise(at * 1.9) * 0.7 + fine * 0.3);
		w.albedo = mix(w.albedo, vec3(0.34, 0.32, 0.2), lichen * 0.5);
		w.albedo *= mix(1.0, 0.5, dh_wet);
		w.roughness = mix(0.94, 0.4, dh_wet);
	} else {
		dirty_wall(w, at, shade, top, raced);
	}
	vec3 along = turned(vec3(0.0, 0.0, panel.w));
	vec3 normal = turned(normalize(local)) + along * w.bump.x + (level > 0.5 ? turned(vec3(1.0, 0.0, 0.0)) : vec3(0.0, 1.0, 0.0)) * w.bump.y;
	if (COLOR.r > 0.5) {
		// Reinforcing bar.
		normal = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
		w.albedo = mix(vec3(0.1, 0.045, 0.025), vec3(0.24, 0.1, 0.045), fine);
		w.roughness = 0.9;
		w.ao = 0.9;
	} else if (COLOR.g > 0.5) {
		w.albedo = vec3(0.035, 0.028, 0.022);
		w.ao = 0.3;
	}
	ALBEDO = w.albedo;
	ROUGHNESS = w.roughness;
	SPECULAR = w.specular;
	AO = w.ao;
	AO_LIGHT_AFFECT = 0.3;
	normal = normalize(normal);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	IRRADIANCE = ground_light(world_pos, normal);
}
