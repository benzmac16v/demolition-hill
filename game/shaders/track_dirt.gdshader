// SPDX-License-Identifier: GPL-3.0-or-later
// Clay oval, watered before the show: a dark rutted groove where the cars
// run, printed with tyre treads, a loose drier cushion toward the walls, and
// tyre marks that build up through the round (wear_map, painted by
// TrackWear). Water stands in the low spots where the truck went heavy, and
// the start line is chalked straight onto the clay.
//
// UV.x is the lateral position across the track (0 inner wall, 1 outer),
// UV.y the distance along the lap as a fraction (0-1). COLOR.r and .g say
// whether there's a wall on the right and on the left.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/terrain.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/ruts.gdshaderinc"

uniform sampler2D groove_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D groove_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D groove_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Tread prints: normal x, normal y, height, running along V.
uniform sampler2D tread_prints : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: rubbered-in tyre tracks, G: freshly scuffed dirt.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

uniform float tile_size = 3.2;
uniform float mud_tile = 2.6;
uniform float tread_tile = 7.0;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform float wetness : hint_range(0.0, 1.0) = 0.62;
// Where in the noise the wet patches fade in (see SurfaceMaterials.soak).
uniform vec2 patches = vec2(0.56, 0.7);
uniform float raining = 0.0;
uniform vec3 clay_tint : source_color = vec3(0.8, 0.68, 0.58);
uniform vec3 mud_tint = vec3(1.25, 1.2, 1.25);
uniform float normal_strength = 1.3;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform bool start_line = true;
uniform float rut_strength : hint_range(0.0, 1.0) = 0.55;

// Shallow scratches from the grader's blade, wandering along the lap, 0..1.
// `across` and `along` are metres.
float scratches(float across, float along) {
	float wander = (textureLod(macro_noise, vec2(along * 0.004, 0.37), 0.0).r - 0.5) * 3.0;
	return textureLod(macro_noise, vec2((across + wander * 0.4) * 1.1, along * 0.0125 + 0.5), 0.0).r;
}

// The rutted clay, laid along the lap. Like sample_layer, but the second
// sample keeps its direction so every rut still follows the racing line.
Layer sample_ruts(vec2 metres, float tile, float mask, LayerGrads at) {
	float turns = round(lap_length / tile);
	vec2 uv = vec2(metres.x / tile, metres.y / lap_length * turns);
	vec2 uv2 = vec2(0.43 - metres.x / tile * 0.77, metres.y / lap_length * round(turns * 0.77) + 0.31);
	// As it is laid out, not as it wraps: the seam at the line stays sharp.
	vec2 per_metre = vec2(1.0 / tile, turns / lap_length);
	vec2 dx = at.dx * per_metre;
	vec2 dy = at.dy * per_metre;
	float w = smoothstep(0.4, 0.6, mask) * step(0.5, dh_terrain_detail);
	if (w < 0.01) {
		return _fetch(groove_albedo, groove_normal, groove_orh, uv, dx, dy);
	}
	const vec2 FLIP = vec2(-0.77, 0.77);
	Layer b = _fetch(groove_albedo, groove_normal, groove_orh, uv2, dx * FLIP, dy * FLIP);
	b.normal.x = 1.0 - b.normal.x;  // mirrored across the track
	if (w > 0.99) {
		return b;
	}
	Layer a = _fetch(groove_albedo, groove_normal, groove_orh, uv, dx, dy);
	a.albedo = mix(a.albedo, b.albedo, w);
	a.normal = mix(a.normal, b.normal, w);
	a.ao = mix(a.ao, b.ao, w);
	a.roughness = mix(a.roughness, b.roughness, w);
	a.height = mix(a.height, b.height, w);
	return a;
}

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wuv = world_pos.xz / tile_size;
	float macro = texture(macro_noise, world_pos.xz * 0.011).r;
	float detail = texture(macro_noise, world_pos.xz * 0.07 + vec2(0.3, 0.7)).r;

	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	float close = smoothstep(60.0, 25.0, length(VERTEX));
	vec2 track_size = vec2(track_width, lap_length);
	Ground ruts = Ground(0.0, vec2(0.0));
	if (close > 0.01) {
		vec2 right = normalize((INV_VIEW_MATRIX * vec4(TANGENT, 0.0)).xz);
		vec2 back = normalize((INV_VIEW_MATRIX * vec4(BINORMAL, 0.0)).xz);
		vec2 onward = vec2(right.y, -right.x);
		vec3 view = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
		if (ruts_from_above) {
			vec2 at = world_pos.xz;
			ruts = look_into_ruts(at, right, back, view, track_size, close);
			across += dot(at - world_pos.xz, right);
			along += dot(at - world_pos.xz, onward);
		} else {
			vec2 at = vec2(across, along);
			ruts = look_into_ruts(at, vec2(1.0, 0.0), vec2(0.0, sign(dot(back, onward))), view, track_size, close);
			across = at.x;
			along = at.y;
		}
	}
	vec2 wear = texture(wear_map, UV).rg;
	float off_groove = abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.7;
	float groove = clamp(1.0 - smoothstep(0.55, 1.05, off_groove) + wear.r * 0.9, 0.0, 1.0);
	// Loose dirt piles up against both walls (more on the outside).
	float cushion = smoothstep(0.82, 0.98, UV.x) * COLOR.r + smoothstep(0.06, 0.0, UV.x) * 0.6 * COLOR.g;
	groove *= 1.0 - cushion;
	// Most of the track is all one or all the other: read only what shows.
	Layer packed;
	Layer loose;
	vec2 loose_uv = wuv * 1.4 + vec2(0.17, 0.41);
	LayerGrads ruts_at = layer_grads(vec2(across, along));
	LayerGrads loose_at = layer_grads(loose_uv);
	if (groove > ONLY_A) {
		packed = sample_ruts(vec2(across, along), mud_tile, detail, ruts_at);
		packed.albedo = mix(vec3(dot(packed.albedo, vec3(0.3, 0.6, 0.1))), packed.albedo, 0.72) * mud_tint;
	}
	if (groove < ONLY_B) {
		loose = sample_layer_at(loose_albedo, loose_normal, loose_orh, loose_uv, detail, loose_at);
	}
	Layer l;
	if (groove <= ONLY_A) {
		l = loose;
	} else if (groove >= ONLY_B) {
		l = packed;
	} else {
		l = blend_layers(loose, packed, groove, 0.18);
	}

	// How high it lies, 0 the floor of the deepest rut and 1 the top of a heap;
	// the scratches only show where it's packed.
	float near = smoothstep(70.0, 25.0, length(VERTEX));
	float rut = 0.5;
	float slope = 0.0;
	if (near > 0.01) {
		float fine = scratches(across, along);
		slope = (scratches(across + 0.06, along) - fine) / 0.06 * groove * rut_strength;
		rut = clamp(0.62 - ruts.depth * 6.0 + (fine - 0.5) * 0.3 * groove, 0.0, 1.0);
	}

	// Packed clay holds moisture: darker and with a soft sheen. The water
	// truck leaves some stretches wetter, and it collects in the ruts.
	float damp = groove * wetness * mix(0.6, 1.0, macro);
	float patchy = texture(macro_noise, vec2(across * 0.035, along * 0.012) + 0.21).r;
	float wet = smoothstep(patches.x, patches.y, patchy + (0.5 - rut) * 0.22 * near) * (1.0 - cushion);
	damp = clamp(damp + wet * 0.55 + raining * 0.45, 0.0, 1.0);
	vec3 albedo = l.albedo * mix(clay_tint, vec3(1.0), groove) * mix(0.85, 1.12, macro);

	// Tyre treads pressed into the clay, clearest where it's wet and driven.
	vec3 prints = vec3(0.5);
	float printed = 0.0;
	float print_near = smoothstep(26.0, 9.0, length(VERTEX)) * groove;
	if (print_near > 0.01) {
		prints = texture(tread_prints, vec2(across / tread_tile, UV.y * round(lap_length / tread_tile))).rgb;
		printed = print_near * mix(0.35, 0.9, max(wet, wear.r)) * smoothstep(0.3, 0.62, detail + wear.r * 0.4);
		l.height = mix(l.height, prints.z, printed * 0.45);
	}

	albedo *= mix(1.0, 0.52, damp);
	float roughness = mix(l.roughness, 0.42, damp * 0.75);
	// Loose crumbs catch the light on the ridges; the bottoms stay dark.
	albedo *= mix(1.0, mix(0.64, 1.2, rut), near);
	// Standing water only in the low spots of the wet stretches.
	float level = wet * (0.62 + raining * 0.12) - (mix(0.5, rut, near) - 0.5) * 0.7;
	float pooled = wet * smoothstep(level + 0.06, level - 0.1, l.height);
	albedo *= mix(1.0, 0.55, pooled);
	roughness = mix(roughness, 0.07, pooled);
	// Rubber and compaction darken the racing lines; fresh scuffs are lighter.
	albedo *= 1.0 - wear.r * 0.32;
	albedo = mix(albedo, albedo * 1.25, wear.g * (1.0 - groove));
	roughness = mix(roughness, 0.5, wear.r * 0.4 * (1.0 - pooled));

	// Start line: two rows of chalk squares, scuffed away where cars run.
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		float white = mod(cell.x + cell.y, 2.0);
		float kept = smoothstep(0.42, 0.68, detail * 0.55 + l.height * 0.6 - wear.r * 0.25 - near * (0.5 - rut) * 0.3);
		float edge = smoothstep(1.0, 0.94, abs(from_line));
		vec3 chalk = mix(vec3(0.07, 0.06, 0.055), vec3(0.78, 0.76, 0.7), white);
		albedo = mix(albedo, chalk, kept * edge * 0.9);
		roughness = mix(roughness, 0.95, kept * edge);
	}

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.35;
	// Lean the normal away from the rut's slope (tangent x runs across).
	vec3 normal = l.normal;
	normal.xy += (prints.xy - 0.5) * printed * 1.1;
	normal.x -= slope * 0.033 * near;
	normal.xy -= ruts.slope * 0.55 * close;
	// Still water lies flat over whatever is under it.
	normal.xy = mix(normal.xy, vec2(0.5), pooled * 0.94);
	if (raining * pooled * print_near > 0.05) {
		normal.xy += rain_rings(world_pos.xz) * pooled * print_near;
	}
	NORMAL_MAP = clamp(normal, 0.0, 1.0);
	NORMAL_MAP_DEPTH = normal_strength;
	// Dry clay is all but matt: only the damp parts shine.
	SPECULAR = mix(0.16, 0.5, max(damp * 0.6, pooled));
}
