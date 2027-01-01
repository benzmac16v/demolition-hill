// SPDX-License-Identifier: GPL-3.0-or-later
// Worn mud tyre caked in clay on a stamped steel wheel. UV.x runs around and
// COLOR.g across (0-1); COLOR.r = 1 on the tread. COLOR.a = 1 is the wheel,
// where UV is the face seen from the side.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/caked_snow.gdshaderinc"

uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 rim_color : source_color = vec3(0.2);
// Mud and snow together, see caked_snow.gdshaderinc.
instance uniform float dirt_amount = 0.4;
// x: 0 vented steel, 1 full cover with fins, 2 rally wheel with five slots,
// 3 five-spoke alloy, 4 plastic cover with seven holes.
// y: 1 for a whitewall.
instance uniform vec2 wheel_look = vec2(0.0);

// Which set is on, as in Tires.Kind: 0 all-terrain, 1 dirt, 2 mud, 3 slicks,
// 4 rain, 5 studded snow.
instance uniform float tread_kind = 0.0;

const float VENTS = 10.0;

float ridge(float x, float gap, float soft) {
	return smoothstep(gap - soft, gap + soft, x) * smoothstep(gap - soft, gap + soft, 1.0 - x);
}

// Steel studs, two rows a side: 1 on a stud.
float stud(float around, float a) {
	vec2 at = vec2((fract(around * 22.0 + step(0.45, abs(a)) * 0.5) - 0.5) * 3.2, (abs(abs(a) - 0.45) - 0.24) * 3.6);
	return 1.0 - smoothstep(0.1, 0.16, length(at));
}

// Height of the tread. `a` is -1..1 across. The all-terrains have two staggered
// rows of angled blocks down the middle and big lugs over the shoulders.
float tread(float around, float a, float soft) {
	float side = step(0.0, a);
	float b = abs(a);
	if (tread_kind > 4.5) {
		// Small blocks, each cut across by fine sipes.
		float row = floor(b * 3.0);
		float block = ridge(fract(around * 44.0 + row * 0.5 + side * 0.25), 0.12, soft) * ridge(fract(b * 3.0), 0.07, soft);
		return block * (1.0 - 0.3 * smoothstep(0.7, 1.0, sin(around * TAU * 176.0)) * (1.0 - soft * 2.0));
	} else if (tread_kind > 3.5) {
		// Three deep channels all the way round, and curved ones feeding them.
		float channels = smoothstep(0.05, 0.09, b) * smoothstep(0.05, 0.09, abs(b - 0.45));
		return channels * mix(1.0, ridge(fract(around * 20.0 - b * b * 1.6), 0.1, soft), smoothstep(0.08, 0.2, b));
	} else if (tread_kind > 2.5) {
		return 1.0;
	} else if (tread_kind > 1.5) {
		// Chevrons of tall lugs with wide gaps.
		return ridge(fract(around * 17.0 + side * 0.5 - b * 0.7), 0.24, soft) * smoothstep(0.02, 0.08, b);
	} else if (tread_kind > 0.5) {
		// A grid of square blocks.
		return ridge(fract(around * 34.0), 0.13, soft) * ridge(fract(a * 2.5 + 0.5), 0.08, soft);
	}
	float blocks = ridge(fract(around * 30.0 + side * 0.5 + b * 1.1), 0.13, soft) * ridge(clamp(b / 0.52, 0.0, 1.0), 0.08, soft);
	float lugs = ridge(fract(around * 24.0 + side * 0.4 - b * 0.35), 0.17, soft) * smoothstep(0.56, 0.6 + soft, b);
	return max(blocks, lugs);
}

void fragment() {
	float mud_coat = mud_in(dirt_amount);
	float snow = snow_in(dirt_amount);
	vec4 grime = texture(macro_noise, UV * vec2(3.0, 0.7) + rim_color.rg);
	if (COLOR.a < 0.5) {
		float a = COLOR.g * 2.0 - 1.0;
		float soft = clamp(fwidth(UV.x) * 34.0, 0.04, 0.5);
		float shown = 1.0 - smoothstep(0.2, 0.5, soft);  // blur away far off
		float h = mix(0.6, tread(UV.x, a, soft), shown);
		float shoulder = smoothstep(0.7, 1.0, abs(a)) * (1.0 - COLOR.r);
		// Sidewall: moulded rings, and the lugs' roots at the shoulder.
		float rings = 0.5 + 0.5 * sin(abs(UV.y - 0.5) * 190.0);
		h = mix(mix(0.75 + rings * 0.12 * shown, h, 0.25 * shoulder), h, COLOR.r);
		float packed = clamp((1.15 - h) * COLOR.r + (0.3 + grime.r * 0.55) * (1.0 - COLOR.r), 0.0, 1.0);
		float caked = smoothstep(0.75, 0.3, packed + 0.5 - mud_coat * 1.05 + (grime.r - 0.5) * 0.5);
		caked = clamp((1.0 - caked) * mud_coat * 1.35 + packed * mud_coat * 0.35, 0.0, 0.96);
		vec3 mud = texture(mud_albedo, UV * vec2(5.0, 1.0)).rgb * 0.75;
		vec3 rubber = vec3(0.022) * mix(0.55, 1.25, h);
		// A band of white rubber, gone yellow.
		float band = 1.0 - smoothstep(0.012, 0.016, abs(abs(UV.y - 0.5) - 0.395));
		rubber = mix(rubber, vec3(0.5, 0.47, 0.38) * mix(0.6, 1.0, grime.r), band * wheel_look.y);
		ALBEDO = mix(rubber, mud, caked);
		ROUGHNESS = mix(0.78, 0.62, caked * mud_coat);
		SPECULAR = 0.3;
		if (shown > 0.0) {
			const float STEP = 0.0016;
			vec2 slope = vec2(tread(UV.x + STEP, a, soft) - tread(UV.x, a, soft), tread(UV.x, a + STEP * 9.0, soft) - tread(UV.x, a, soft));
			NORMAL_MAP = vec3(0.5 - slope.x * 0.42, 0.5 + slope.y * 0.42, 1.0);
			NORMAL_MAP_DEPTH = COLOR.r * shown * (1.0 - caked * 0.45);
			if (tread_kind > 4.5) {
				float steel = stud(UV.x, a) * COLOR.r * shown;
				ALBEDO = mix(ALBEDO, vec3(0.55), steel);
				METALLIC = steel;
				ROUGHNESS = mix(ROUGHNESS, 0.35, steel);
			}
		}
		// Snow stays in the grooves and dusts the sidewall.
		float snowy = snow * clamp((1.3 - h * 1.1) * COLOR.r + smoothstep(0.35, 0.7, texture(macro_noise, UV * vec2(9.0, 1.6)).r) * (0.25 + 0.4 * smoothstep(0.55, 1.0, abs(a))) * (1.0 - COLOR.r), 0.0, 1.0);
		ALBEDO = mix(ALBEDO, snow_color(0.5), snowy);
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowy);
		AO = mix(1.0, mix(0.45, 1.0, h), COLOR.r * shown);
		AO_LIGHT_AFFECT = 0.6;
	} else {
		// Painted steel with vent holes, chipped to rust round the edges.
		vec2 c = UV * 2.0 - 1.0;
		float r = length(c);
		float turn = fract(atan(c.y, c.x) / TAU * VENTS) - 0.5;
		vec2 vent = vec2(turn * TAU / VENTS * r / 0.105, (r - 0.7) / 0.075);
		float soft = clamp(fwidth(r) * 14.0, 0.05, 0.6);
		float d = length(vent);
		float hole = 1.0 - smoothstep(1.0 - soft, 1.0 + soft, d);
		float lip = smoothstep(1.55, 1.05, d) * (1.0 - hole);
		vec3 rust = texture(rust_albedo, UV * 1.3).rgb * 0.8;
		float worn = smoothstep(0.52, 0.66, texture(macro_noise, UV * 0.9 + rim_color.gb).r + lip * 0.12 + smoothstep(0.88, 0.97, r) * 0.12);
		vec3 steel = mix(rim_color * mix(1.0, 1.2, lip), rust, worn * 0.85);
		// Clay settles in the corner of the dish and round the nuts.
		float corner = smoothstep(0.72, 0.9, r) * smoothstep(0.99, 0.93, r) + smoothstep(0.5, 0.3, r) * 0.45;
		float caked = clamp(mud_coat * (0.22 + corner * 0.9 + (grime.r - 0.45) * 1.2), 0.0, 0.95) * (1.0 - hole);
		vec3 mud = texture(mud_albedo, UV * 1.5).rgb * 0.75;
		float shine = 0.5;
		float gloss = 0.42;
		if (wheel_look.x > 0.5) {
			float edge = clamp(fwidth(r) * 1.5, 0.004, 0.2);
			float ring = smoothstep(0.87 - edge, 0.87 + edge, r);
			worn *= 0.45;
			shine = 0.9;
			gloss = 0.28;
			if (wheel_look.x < 1.5) {
				// Pressed fins round a plain middle.
				float fin = 0.5 + 0.5 * cos(atan(c.y, c.x) * 32.0);
				fin = mix(0.55, fin, clamp(1.2 - fwidth(r) * 26.0, 0.0, 1.0));
				float finned = smoothstep(0.42, 0.46, r) * (1.0 - smoothstep(0.78, 0.82, r));
				hole = 0.0;
				steel = vec3(0.6) * mix(1.0, mix(0.22, 1.0, fin), finned) * (1.0 - 0.6 * (1.0 - smoothstep(0.0, 0.025, abs(r - 0.84))));
			} else if (wheel_look.x > 2.5) {
				// Cast alloy with the lacquer lifting, or a silver plastic cover.
				bool cast_alloy = wheel_look.x < 3.5;
				float spokes = cast_alloy ? 5.0 : 7.0;
				float off = abs(fract(atan(c.y, c.x) / TAU * spokes) - 0.5) * TAU / spokes * r;
				float half_gap = cast_alloy ? r * 0.36 - 0.03 : 0.1;
				vec2 q = vec2(off - half_gap, abs(r - (cast_alloy ? 0.59 : 0.66)) - (cast_alloy ? 0.23 : 0.1));
				float gap = length(max(q + 0.05, vec2(0.0))) + min(max(q.x, q.y) + 0.05, 0.0) - 0.05;
				hole = 1.0 - smoothstep(-edge, edge, gap);
				float bevel = 1.0 - smoothstep(0.0, 0.05, abs(gap - 0.03));
				steel = vec3(cast_alloy ? 0.52 : 0.4) * mix(0.8, 1.05, bevel) * mix(0.75, 1.1, grime.r);
				steel *= 1.0 - 0.6 * (1.0 - smoothstep(0.0, 0.02, abs(r - 0.18)));
				worn = 0.0;
				shine = cast_alloy ? 0.75 : 0.25;
				gloss = mix(0.35, 0.6, smoothstep(0.45, 0.6, grime.r));
			} else {
				float turn5 = (fract(atan(c.y, c.x) / TAU * 5.0) - 0.5) * TAU / 5.0 * r;
				vec2 q = abs(vec2(turn5, r - 0.64)) - vec2(0.075, 0.07);
				float slot = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - 0.06;
				hole = 1.0 - smoothstep(-edge, edge, slot);
				steel = mix(vec3(0.3, 0.3, 0.31), vec3(0.7), max(ring, 1.0 - smoothstep(0.24, 0.26, r)));
				shine = mix(0.6, 0.95, ring);
			}
			steel = mix(steel, rust, worn * 0.8);
		}
		ALBEDO = mix(mix(steel, vec3(0.004), hole), mud, caked);
		ROUGHNESS = mix(mix(gloss, 0.85, worn), 0.75, max(caked, hole));
		METALLIC = shine * (1.0 - worn) * (1.0 - caked) * (1.0 - hole);
		SPECULAR = mix(0.5, 0.05, hole);
		// It packs in the corner of the dish, where the spin holds it.
		float thick = caked_snow(snow, clamp(corner * 1.1 + 0.25, 0.0, 1.0), grime.r);
		float snowed = smoothstep(0.42, 0.5, thick) * step(0.01, snow) * (1.0 - hole);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowed);
		METALLIC *= 1.0 - snowed;
	}
}
