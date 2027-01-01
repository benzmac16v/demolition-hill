// SPDX-License-Identifier: GPL-3.0-or-later
// The track in December, in the photoreal trial (see track_snow.gdshader, whose
// groove, ruts and ice these are: the tyres feel them there, so the numbers
// must stay the same). Three scans: snow nobody has touched, snow trampled into
// the frozen mud, and the mud itself, which turns it to brown slush.
//
// UV and COLOR are the same as in track_dirt.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/scanned_ground.gdshaderinc"
#include "res://shaders/include/ruts.gdshaderinc"
#include "res://shaders/include/tyre_lines.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D loose_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trampled_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D trampled_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 loose_tint = vec3(1.0);
uniform vec3 trampled_tint = vec3(1.0);
uniform vec3 mud_tint = vec3(1.0);
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: driven over, G: freshly scuffed.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

// Metres a scan covers: loose, trampled, mud.
uniform vec3 tiles = vec3(2.6, 2.4, 2.4);
uniform float tread_tile = 7.0;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform bool start_line = true;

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

void fragment() {
	float dist = length(VERTEX);
	float macro = noise_at(world_pos.xz * 0.011);
	float detail = noise_at(world_pos.xz * 0.07 + vec2(0.3, 0.7));
	float small = noise_at(world_pos.xz * 0.21 + vec2(0.1, 0.4));
	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	vec2 track_size = vec2(track_width, lap_length);
	vec3 up = normalize(world_normal);
	vec2 right = normalize(world_right.xz);
	vec2 onward = vec2(right.y, -right.x);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec2 dx = dFdx(world_pos.xz);
	vec2 dy = dFdy(world_pos.xz);

	// Down into the ruts first.
	float close = smoothstep(60.0, 25.0, dist);
	Ground ruts = Ground(0.0, vec2(0.0));
	vec2 shift = vec2(0.0);
	if (close > 0.01) {
		vec3 seen = vec3(dot(view.xz, right), dot(view.xz, onward), max(dot(view, up), 0.0));
		vec2 from = ruts_from_above ? world_pos.xz : vec2(across, along);
		vec2 to = from;
		if (ruts_from_above) {
			ruts = look_into_ruts(to, right, onward, seen, track_size, close);
			shift = to - from;
		} else {
			ruts = look_into_ruts(to, vec2(1.0, 0.0), vec2(0.0, 1.0), seen, track_size, close);
			shift = right * (to.x - from.x) + onward * (to.y - from.y);
		}
	}
	vec2 at = world_pos.xz + shift;
	across += dot(shift, right);
	along += dot(shift, onward);
	vec2 wear = texture(wear_map, UV).rg;

	float off_groove = abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.7;
	float groove = clamp(1.0 - smoothstep(0.55, 1.05, off_groove) + wear.r * 0.9, 0.0, 1.0);
	float cushion = smoothstep(0.82, 0.98, UV.x) * COLOR.r + smoothstep(0.06, 0.0, UV.x) * 0.6 * COLOR.g;
	groove *= 1.0 - cushion;
	// Wheel tracks run the length of the lap; the deepest are down to slush.
	float wander = (textureLod(macro_noise, vec2(along * 0.004, 0.37), 0.0).r - 0.5) * 3.0;
	float fine = noise_at(vec2((across + wander * 0.4) * 1.1, along * 0.0125 + 0.5));
	float lane = noise_at(vec2((across + wander) * 0.17, along * 0.003 + 0.2)) * 0.6 + noise_at(vec2((across + wander * 0.7) * 0.5, along * 0.006 + 0.6)) * 0.45;
	lane = smoothstep(0.38, 0.66, lane);
	float rut = clamp(ruts.depth / 0.035, 0.0, 1.0) * 0.7 + fine * 0.3;
	float slush = groove * clamp(smoothstep(0.45, 0.85, rut) * 0.45 + wear.r * 0.55 + (detail - 0.5) * 0.35 + lane * 0.6 + (small - 0.5) * 0.4 - 0.05, 0.0, 1.0);

	Patch place = patch_of(detail, length(VERTEX));
	// Beside the groove only a boot or a stray car has been.
	float trodden = clamp(groove * mix(0.5, 1.2, lane) + wear.r * 0.5 + smoothstep(0.5, 0.75, small * 0.5 + macro * 0.5) * 0.5 * (1.0 - cushion), 0.0, 1.0);
	// Under what everybody drives over there's nothing loose left to look up.
	bool all_trodden = trodden > 0.97;
	Soil soil;
	if (!all_trodden) {
		soil = soil_at(loose_surface, loose_detail, at, tiles.x, place, dx, dy);
		soil.albedo = mix(vec3(dot(soil.albedo, vec3(0.3, 0.6, 0.1))), soil.albedo, 0.5) * loose_tint;
		soil.height = soil.height * 0.5 + 0.35;
	}
	if (trodden > 0.02) {
		Soil trampled = soil_at(trampled_surface, trampled_detail, at, tiles.y, place, dx, dy);
		// How much of the mud under it shows: hardly any where few have driven.
		vec3 pale = vec3(dot(trampled.albedo, vec3(0.3, 0.6, 0.1))) * vec3(0.95, 0.99, 1.06) * 0.75 + 0.1;
		trampled.albedo = mix(pale, trampled.albedo, clamp(groove * 0.3 + slush * 0.9, 0.0, 1.0)) * trampled_tint;
		if (all_trodden) {
			soil = trampled;
		} else {
			lay_over(soil, trampled, trodden, 0.35);
		}
	}
	float roughness = mix(0.9, 0.68, groove);
	if (slush > 0.03) {
		Soil mud = soil_at(mud_surface, mud_detail, at, tiles.z, place, dx, dy);
		// Half of it is melting snow, grey-brown and full of water.
		mud.albedo = mix(mud.albedo * mud_tint, vec3(0.21, 0.18, 0.155), 0.15 + 0.35 * small);
		mud.height *= 0.8;
		mud.roughness = 0.45;
		lay_over(soil, mud, slush * 0.92, 0.4);
		// Water stands in the bottom of it.
		float water = smoothstep(0.42, 0.12, soil.height) * smoothstep(0.3, 0.7, slush);
		// Below 0.6 a pixel costs a mirror ray: only for what does mirror.
		roughness = mix(roughness, mix(0.64, 0.14, water), slush);
		soil.slope *= 1.0 - water * 0.8;
		soil.albedo *= 1.0 - water * 0.35;
	}
	vec3 albedo = soil.albedo * mix(0.84, 1.08, macro) * mix(0.93, 1.05, small);
	vec2 slope = soil.slope * mix(1.0, 0.75, wear.r);
	// Down in a rut less of the sky shows.
	albedo *= mix(1.0, 0.7, clamp(ruts.depth / DEEPEST, 0.0, 1.0));

	// The lines tyres have left: packed, blue-grey snow with crumbs beside it.
	vec3 line = lines_in(vec2(across, along), vec2(dot(dx, right), dot(dx, onward)), vec2(dot(dy, right), dot(dy, onward)), track_size);
	float pressed = min(line.r * 2.4, 0.92);
	slope *= 1.0 - pressed * 0.85;
	// Squeezed to a grey glaze that lets the mud through where it's thinnest.
	vec3 glaze = mix(vec3(0.43, 0.47, 0.52), vec3(0.24, 0.21, 0.185), clamp(slush * 0.9 + groove * 0.15, 0.0, 1.0));
	albedo = mix(albedo, glaze * mix(0.8, 1.15, soil.height), pressed * 0.9);
	albedo = mix(albedo, vec3(0.6, 0.64, 0.69), line.g * 0.75);
	roughness = mix(roughness, 0.55, line.r * (0.3 + line.b * 0.5));
	float near = smoothstep(45.0, 20.0, dist);
	if (near > 0.01) {
		vec2 edge = line_slope(vec2(across, along), track_size);
		slope += (right * edge.x + onward * edge.y) * 0.9 * near;
	}

	// Ice: dark, glassy, with snow blown over its edges.
	float patchy = noise_at(vec2(across * 0.035, along * 0.012) + 0.21);
	float ice = smoothstep(0.56, 0.7, patchy) * (1.0 - cushion);
	float dusting = smoothstep(0.5, 0.75, detail * 0.45 + small * 0.2 + soil.height * 0.4 - ice * 0.12);
	ice = smoothstep(0.25, 0.75, ice) * (1.0 - dusting * 0.7);
	float vein_field = abs(noise_at(at * 0.09) - 0.5);
	float veins = 1.0 - smoothstep(0.0, 0.012 + fwidth(vein_field), vein_field);
	albedo = mix(albedo, mix(vec3(0.075, 0.095, 0.11), vec3(0.3, 0.35, 0.38), veins * 0.4 + small * 0.25), ice * 0.85);
	roughness = mix(roughness, mix(0.07, 0.25, small), ice);
	slope *= 1.0 - ice * 0.92;

	// Snow thrown up by spinning wheels.
	albedo = mix(albedo, vec3(0.68, 0.72, 0.77), wear.g * 0.35 * (1.0 - ice));

	// Start line: sprayed on in red and green.
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		vec3 paint = mix(vec3(0.36, 0.03, 0.03), vec3(0.03, 0.19, 0.06), mod(cell.x + cell.y, 2.0));
		float kept = smoothstep(0.25, 0.75, detail * 0.45 + small * 0.25 + soil.height * 0.5 - wear.r * 0.4 - slush * 0.25);
		albedo = mix(albedo, paint * mix(0.6, 1.2, soil.height), kept * 0.8 * smoothstep(1.0, 0.92, abs(from_line) + (small - 0.5) * 0.1));
	}

	slope += (right * ruts.slope.x + onward * ruts.slope.y) * 1.25 * close;
	vec3 normal = normalize(up - vec3(slope.x, 0.0, slope.y));
	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.05, 1.0);
	SPECULAR = mix(0.3, 0.6, max(ice, slush * 0.4));
	AO = mix(0.75, 1.0, smoothstep(0.05, 0.5, soil.height));
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	IRRADIANCE = ground_light(world_pos, normal);
}
