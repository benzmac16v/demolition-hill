// SPDX-License-Identifier: GPL-3.0-or-later
// The clay oval of the photoreal trial (see track_dirt.gdshader, whose groove,
// damp patches, wear and ruts these are: the tyres feel them there, so the
// numbers must stay the same). Four scans: packed dry clay, damp clay in the
// groove, churned mud in the ruts and wet patches, and loose clods by the walls.
//
// UV.x is the lateral position across the track (0 inner wall, 1 outer),
// UV.y the distance along the lap (0-1). COLOR.r and .g say whether there's a
// wall on the right and on the left.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/scanned_ground.gdshaderinc"
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/ruts.gdshaderinc"
#include "res://shaders/include/tyre_lines.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D packed_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D packed_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D damp_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D damp_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: rubbered-in tyre tracks, G: freshly scuffed dirt.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

// Metres a scan covers: packed, damp, mud, loose.
uniform vec4 tiles = vec4(3.0, 2.6, 2.4, 2.2);
// Brings the four scans, from four places, to one clay.
uniform vec3 packed_tint = vec3(1.0);
uniform vec3 damp_tint = vec3(1.0);
uniform vec3 mud_tint = vec3(1.0);
uniform vec3 loose_tint = vec3(1.0);
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform float wetness : hint_range(0.0, 1.0) = 0.62;
// Where in the noise the wet patches fade in (see SurfaceMaterials.soak).
uniform vec2 patches = vec2(0.56, 0.7);
uniform float raining = 0.0;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform bool start_line = true;

const float RELIEF = 0.045; // m from the lowest to the highest of a scan
const float TEXELS = 4096.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 world_right;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
	world_right = mat3(MODEL_MATRIX) * TANGENT;
}

float noise_at(vec2 at) {
	return texture(macro_noise, at).r;
}

// Streaks the grader's blade and the traffic leave along the lap, 0..1.
float streaks(float across, float along) {
	float wander = (textureLod(macro_noise, vec2(along * 0.004, 0.37), 0.0).r - 0.5) * 1.2;
	float broad = texture(macro_noise, vec2((across + wander) * 0.13, along * 0.004 + 0.5)).r;
	float fine = texture(macro_noise, vec2((across + wander * 0.6) * 0.47, along * 0.009 + 0.1)).r;
	return clamp(broad * 0.55 + fine * 0.65 - 0.1, 0.0, 1.0);
}

// The relief of what shows here. `lap_at`: metres across and along the lap.
float relief(vec2 at, vec2 lap_at, float in_groove, Patch p, float lod) {
	float h = in_groove > 0.5 ? soil_height(damp_surface, at, tiles.y, p, lod) : soil_height(packed_surface, at, tiles.x, p, lod);
	// A tyre flattens it, and leaves its own shape.
	vec2 line = textureLod(tyre_lines, lap_at / vec2(track_width, lap_length), 0.0).rg;
	return mix(h, 0.45, min(line.r * 1.3, 0.9)) + (line.g * line_heap - line.r * line_depth) / RELIEF;
}

// Water between the grains makes earth darker and its colour deeper.
vec3 soaked(vec3 dry, float damp) {
	float grey = dot(dry, vec3(0.3, 0.6, 0.1));
	return max(mix(vec3(grey), dry, 1.0 + damp * 0.12), vec3(0.0)) * mix(1.0, 0.45, damp);
}

void fragment() {
	float dist = length(VERTEX);
	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	vec2 track_size = vec2(track_width, lap_length);
	vec2 dx = dFdx(world_pos.xz);
	vec2 dy = dFdy(world_pos.xz);
	float macro = noise_at(world_pos.xz * 0.011);
	float middling = noise_at(world_pos.xz * 0.037 + vec2(0.3, 0.7));
	float small = noise_at(world_pos.xz * 0.16 + vec2(0.1, 0.4));

	// The lap's own directions on the ground.
	vec3 up = normalize(world_normal);
	vec2 right = normalize(world_right.xz);
	vec2 onward = vec2(right.y, -right.x);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_pos);

	// Down into the ruts first.
	float close = smoothstep(60.0, 25.0, dist);
	Ground ruts = Ground(0.0, vec2(0.0));
	vec2 shift = vec2(0.0);
	if (close > 0.01) {
		vec3 seen = vec3(dot(view.xz, right), dot(view.xz, onward), max(dot(view, up), 0.0));
		vec2 at = ruts_from_above ? world_pos.xz : vec2(across, along);
		vec2 from = at;
		if (ruts_from_above) {
			ruts = look_into_ruts(at, right, onward, seen, track_size, close);
			shift = at - from;
		} else {
			ruts = look_into_ruts(at, vec2(1.0, 0.0), vec2(0.0, 1.0), seen, track_size, close);
			shift = right * (at.x - from.x) + onward * (at.y - from.y);
		}
	}

	vec2 wear = texture(wear_map, UV).rg;
	float off_groove = abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.7 + (small - 0.5) * 0.22;
	float groove = clamp(1.0 - smoothstep(0.55, 1.05, off_groove) + wear.r * 0.9, 0.0, 1.0);
	// Loose dirt piles up against both walls (more on the outside).
	float cushion = smoothstep(0.82, 0.98, UV.x) * COLOR.r + smoothstep(0.06, 0.0, UV.x) * 0.6 * COLOR.g;
	groove *= 1.0 - cushion;

	// Then into the scan's own relief, close by.
	Patch place = patch_of(middling, length(VERTEX));
	Patch other = patch_of(fract(middling + 0.37), length(VERTEX));
	float near = smoothstep(26.0, 10.0, dist) * step(0.5, dh_terrain_detail);
	float per_pixel = max(length(dx), length(dy));
	float self_shade = 0.0;
	if (near > 0.01) {
		vec2 lean = view.xz / max(view.y, 0.3) * RELIEF * near;
		float lod = soil_lod(per_pixel * 0.5, tiles.y, TEXELS);
		const int STEPS = 10;
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		float deep = 0.0;
		float over = 0.0;
		vec2 lap_at = vec2(across, along) + vec2(dot(shift, right), dot(shift, onward));
		vec2 lap_lean = vec2(dot(lean, right), dot(lean, onward));
		float last_deep = 0.0;
		for (int i = 0; i <= STEPS; i++) {
			deep = clamp((float(i) + jitter * 0.5) / float(STEPS), 0.0, 1.0);
			float gap = (1.0 - relief(world_pos.xz + shift - lean * deep, lap_at - lap_lean * deep, groove, place, lod)) - deep;
			if (gap <= 0.0) {
				deep = mix(deep, last_deep, gap / min(gap - over, -1e-4));
				break;
			}
			over = gap;
			last_deep = deep;
		}
		shift -= lean * deep;
		if (sun_share > 0.0 && sun_direction.y > 0.02) {
			// A lump between here and the sun throws a shadow.
			vec2 to_sun = sun_direction.xz / max(sun_direction.y, 0.2) * RELIEF;
			float mine = 1.0 - deep;
			lap_at -= lap_lean * deep;
			vec2 lap_sun = vec2(dot(to_sun, right), dot(to_sun, onward));
			float covered = 0.0;
			for (int i = 1; i <= 4; i++) {
				float up_there = float(i) * 0.14;
				covered = max(covered, relief(world_pos.xz + shift + to_sun * up_there, lap_at + lap_sun * up_there, groove, place, lod) - mine - up_there);
			}
			self_shade = smoothstep(0.02, 0.2, covered) * near * sun_share;
		}
	}
	vec2 at = world_pos.xz + shift;
	across += dot(shift, right);
	along += dot(shift, onward);

	vec3 line = lines_in(vec2(across, along), vec2(dot(dx, right), dot(dx, onward)), vec2(dot(dy, right), dot(dy, onward)), track_size);

	// Damp patches, just where the tyres find them (TrackGround.damp_map).
	float patchy = texture(macro_noise, vec2(across * 0.035, along * 0.012) + 0.21).r;
	float rut = close * clamp(ruts.depth * 9.0, -0.6, 1.0);
	float wet = smoothstep(patches.x, patches.y, patchy + rut * 0.1 + (small - 0.5) * 0.05) * (1.0 - cushion);
	float streak = streaks(across, along);

	// What lies here, by share.
	float muddy = clamp(smoothstep(0.25, 0.9, wet) * 0.8 + max(rut, 0.0) * 0.75 + wear.g * 0.5 + smoothstep(0.62, 0.8, small) * 0.35 * groove, 0.0, 1.0);
	muddy *= smoothstep(0.1, 0.5, groove + wet);
	float clods = clamp(cushion * 1.1 + smoothstep(0.52, 0.75, middling) * (1.0 - groove) * 0.75
		+ smoothstep(0.55, 0.8, 1.0 - streak) * 0.45 * (1.0 - groove * 0.6) + max(-rut, 0.0) * 0.8 + line.g * 0.6 - line.r * 0.9, 0.0, 1.0);

	Soil soil;
	if (groove < 0.9) {
		soil = soil_at(packed_surface, packed_detail, at, tiles.x, place, dx, dy);
		soil.albedo *= packed_tint;
	}
	if (groove > 0.1) {
		Soil damp_clay = soil_at(damp_surface, damp_detail, at, tiles.y, place, dx, dy);
		damp_clay.albedo *= damp_tint;
		damp_clay.roughness = mix(0.62, 0.95, damp_clay.roughness);
		if (groove < 0.9) {
			lay_over(soil, damp_clay, (groove - 0.1) / 0.8, 0.3);
		} else {
			soil = damp_clay;
		}
	}
	if (clods > 0.04) {
		Soil loose = soil_at(loose_surface, loose_detail, at, tiles.w, other, dx, dy);
		loose.albedo *= loose_tint * mix(1.0, 0.7, groove);
		loose.roughness = mix(0.8, 1.0, loose.roughness);
		lay_over(soil, loose, clods, 0.25);
	}
	if (muddy > 0.04) {
		Soil mud = soil_at(mud_surface, mud_detail, at, tiles.z, other, dx, dy);
		mud.albedo *= mud_tint;
		mud.roughness = mix(0.55, 0.95, mud.roughness);
		lay_over(soil, mud, muddy, 0.3);
	}

	vec3 albedo = soil.albedo;
	float height = soil.height;
	vec2 slope = soil.slope;

	// Clay packed by traffic is smoother than what nobody has driven on.
	slope *= mix(1.0, 0.7, wear.r * (1.0 - muddy));

	// The lines tyres have left: flattened grain, the print of the tread, and
	// crumbs along both sides.
	float print_near = smoothstep(40.0, 14.0, dist) * groove;
	float packed = min(line.r * 1.5, 0.92) * (1.0 - muddy * 0.35);
	slope *= 1.0 - packed * 0.85;
	albedo = mix(albedo, textureLod(damp_surface, at / tiles.y, 7.0).rgb * damp_tint * mix(0.85, 1.1, height), packed * 0.75);
	height = mix(height, 0.4, packed) + line.g * 0.25;
	float lines_near = smoothstep(45.0, 20.0, dist);
	if (lines_near > 0.01) {
		vec2 edge = line_slope(vec2(across, along), track_size);
		slope += (right * edge.x + onward * edge.y) * 0.9 * lines_near;
	}

	// Broad patches and long streaks: what stops it looking like one material
	// from the stand.
	albedo *= mix(0.78, 1.2, macro) * mix(0.9, 1.1, small) * mix(1.0, mix(0.62, 1.22, smoothstep(0.3, 0.7, streak)), mix(0.35, 1.0, groove));
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.3, 0.6, 0.1))) * vec3(1.08, 1.0, 0.9), smoothstep(0.45, 0.8, middling) * 0.25);

	// Moisture darkens it and gives it a sheen.
	float damp = clamp(groove * wetness * mix(0.55, 1.15, macro) * mix(1.2, 0.8, height) * mix(1.25, 0.8, streak) + wet * 0.6 + raining * 0.5 + max(rut, 0.0) * 0.25, 0.0, 1.0);
	albedo = soaked(albedo, damp);
	float roughness = mix(soil.roughness, soil.roughness * 0.62, damp);

	// Pressed clay is darker and, with water in it, polished; crumbs are pale.
	albedo *= mix(1.0, 0.6, line.r) * (1.0 + line.g * 0.3 * (1.0 - damp));
	roughness = mix(roughness, 0.42, clamp(line.r * (0.35 + line.b * 0.4) * (0.3 + damp), 0.0, 0.8));

	// Rubber and compaction darken the racing lines; fresh scuffs are lighter.
	albedo *= 1.0 - wear.r * 0.3;
	albedo *= 1.0 + wear.g * 0.3 * (1.0 - damp);
	roughness = mix(roughness, 0.55, wear.r * 0.35);

	// Ruts are dark at the bottom, their thrown-up edges dry and pale.
	albedo *= mix(1.0, mix(1.0, 0.72, max(rut, 0.0)) * mix(1.0, 1.15, max(-rut, 0.0)), close);

	// Water stands in the lowest spots of the wet stretches.
	float lie = height * 0.62 + small * 0.55 + middling * 0.25 - max(rut, 0.0) * 0.35 + max(-rut, 0.0) * 0.4;
	float level = wet * mix(0.62, 0.76, raining) * mix(0.8, 1.0, raining) + raining * 0.12;
	float pooled = smoothstep(level + 0.03, level - 0.05, lie) * smoothstep(0.15, 0.5, wet + raining * 0.3);
	float shore = smoothstep(level + 0.2, level, lie) * wet;
	albedo = soaked(albedo, shore * 0.55);
	roughness = mix(roughness, min(roughness, 0.45), shore);
	// Puddles on clay are full of it: brown from above, sky only at a slant.
	// Fresh rain on top clears it: darker, and more of what's above shows in it.
	albedo = mix(albedo, albedo * mix(0.35, 0.2, raining) + mud_tint * mix(vec3(0.034, 0.0225, 0.010), vec3(0.012, 0.0088, 0.005), raining), pooled);
	roughness = mix(roughness, mix(0.16, 0.05, raining), pooled);

	// Start line: two rows of chalk squares, scuffed away where cars run.
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		float white = mod(cell.x + cell.y, 2.0);
		// Limed by hand on the clay: it lies on the lumps, thins out where it's
		// been driven over and takes up the wet. The dark squares are just raked.
		float kept = smoothstep(0.5, 0.95, middling * 0.35 + small * 0.25 + height * 0.75 - wear.r * 0.35 - max(rut, 0.0) * 0.5 - muddy * 0.2);
		float edge = smoothstep(1.0, 0.9, abs(from_line) + (small - 0.5) * 0.12);
		vec3 chalk = mix(albedo * 0.8, mix(vec3(0.5, 0.47, 0.41), vec3(0.3, 0.27, 0.22), damp) * mix(0.75, 1.1, height), white);
		kept *= mix(0.6, 0.85, white) * (1.0 - pooled);
		albedo = mix(albedo, chalk, kept * edge);
		roughness = mix(roughness, 0.95, kept * edge * white);
	}

	// The way each of them leans adds up; still water lies flat.
	slope += (right * ruts.slope.x + onward * ruts.slope.y) * 1.25 * close;
	slope *= 1.0 - pooled * 0.97;
	if (raining * pooled * print_near > 0.05) {
		slope -= rain_rings(world_pos.xz) * pooled * print_near * 2.0;
	}
	vec3 normal = normalize(up - vec3(slope.x, 0.0, slope.y));

	ALBEDO = albedo * (1.0 - self_shade * 0.62 * (1.0 - pooled));
	ROUGHNESS = clamp(roughness, 0.03, 1.0);
	SPECULAR = mix(0.2, mix(0.34, 0.5, raining), max(damp * 0.4, pooled));
	AO = mix(mix(0.55, 1.0, smoothstep(0.05, 0.55, height)), 1.0, pooled);
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	IRRADIANCE = ground_light(world_pos, normal);
}
